// 应用状态中枢：对应旧版 ToolboxViewModel。所有业务变更都经由 CommuteEngine 的纯函数完成，
// 本类只负责持有状态、原子化落盘（tmp + rename）与通知界面刷新。

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import '../data/auto_record/transit_notification_parser.dart';
import '../data/engine/amie_engine.dart';
import '../data/engine/amie_hybrid_ranker.dart';
import '../data/engine/commute_engine.dart';
import '../data/engine/commute_mental_model.dart';
import '../data/engine/local_destination_ranker.dart';
import '../data/engine/neural_telemetry.dart';
import '../data/engine/session_navigation.dart';
import '../data/engine/interaction_session.dart';
import '../data/engine/trip_transformer_v3.dart';
import '../data/engine/trip_transformer_v3_ranker.dart';
import '../data/fleet/fleet_database.dart';
import '../data/models/models.dart';
import '../data/network/city_station_atlas.dart';
import '../data/network/metro_network.dart';
import '../services/auto_record_bridge.dart';
import '../services/composite_location_service.dart';
import '../widgets/core.dart' show Haptic;

class AutoRecordSyncResult {
  const AutoRecordSyncResult({
    this.autoLogged = const [],
    this.undoLogged,
    this.addedPending = 0,
    this.busTransferLinked = 0,
    this.entryDetected = false,
    this.locationInferredCount = 0,
  });

  final List<PassRideRecord> autoLogged;
  final VoidCallback? undoLogged;
  final int addedPending;
  final int busTransferLinked;
  final bool entryDetected;
  final int locationInferredCount;

  bool get hasVisibleChange => autoLogged.isNotEmpty || addedPending > 0 || busTransferLinked > 0;
}

class NationalFootprintSummary {
  const NationalFootprintSummary({required this.visitedCityIds, required this.nonShanghaiRideCount, required this.rideCountByCity});

  final List<String> visitedCityIds;
  final int nonShanghaiRideCount;
  final Map<String, int> rideCountByCity;
}

class ToolboxController extends ChangeNotifier {
  ToolboxController._(this.network, this.fullMap, this.cityAtlas, this._file)
    : _localAtlas = cityAtlas.shanghaiOnly(),
      engine = CommuteEngine(network, fullMap),
      transitParser = TransitNotificationParser(fullMap, cityAtlas);

  final MetroCompactNetwork network;
  final MetroFullMapNetwork fullMap;
  CityStationAtlas cityAtlas;
  final CityStationAtlas _localAtlas;
  bool _switchingCities = false;
  bool get multiCity => _state.preferences.multiCity && cityAtlas.cities.length > 1;
  List<PassRideRecord> get visibleRides => multiCity ? _state.rideLogs : _state.rideLogs.where((r) => r.cityId == 'SH').toList();

  Future<bool> setMultiCity(bool enabled) async {
    if (_switchingCities || _disposed) return false;
    _switchingCities = true;
    try {
      if (enabled == multiCity && enabled == _state.preferences.multiCity) return true;
      final local = _localAtlas;
      final next = enabled
          ? CityStationAtlas.fromJsonString(await rootBundle.loadString('assets/data/china_metro_stations.json', cache: false))
          : local;
      if (_disposed || (enabled && next.cities.length < 2)) return false;
      final parser = TransitNotificationParser(fullMap, next);
      cityAtlas = next;
      transitParser = parser;
      liveLocation = null;
      clearSession();
      _commit(
        (d) => d.copyWith(
          preferences: d.preferences.copyWith(multiCity: enabled),
          autoCaptureContext: enabled ? d.autoCaptureContext : const AutoCaptureContext(),
        ),
      );
      return true;
    } catch (_) {
      return false;
    } finally {
      _switchingCities = false;
    }
  }

  final CommuteEngine engine;
  TransitNotificationParser transitParser;
  final File? _file;

  MetroPersistedData _state = MetroPersistedData();
  MetroPersistedData get state => _state;
  // 切换区间、记账等操作无需重新生成两套主题。
  late final appearance = ValueNotifier((_state.preferences.colorScheme, _state.preferences.relayPalette, _state.preferences.reduceMotion));

  @override
  void notifyListeners() {
    Haptic.enabled = _state.preferences.hapticEnabled;
    appearance.value = (_state.preferences.colorScheme, _state.preferences.relayPalette, _state.preferences.reduceMotion);
    super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    telemetry.stopCapture();
    telemetry.clear();
    _ranker = _seed = null;
    _v3Ranker = _v3Seed = null;
    _amieRanker = _amieSeed = null;
    clearSession();
    appearance.dispose();
    super.dispose();
  }

  int? storageFileSizeBytes;
  String? loadError;
  bool saveFailed = false;
  void retrySave() => _commitDirect(_state);

  CompositeLocationResult? liveLocation;
  bool _locating = false;
  bool _disposed = false;
  bool get isLocating => _locating;

  bool _recent(int? time) => time != null && nowMillis() - time >= 0 && nowMillis() - time <= 15 * 60000;
  String get detectedCityId => !multiCity
      ? "SH"
      : liveLocation?.city.id ?? (_recent(_state.autoCaptureContext.lastLocAt) ? _state.autoCaptureContext.lastLocCityId : null) ?? 'SH';

  String? get nearestShanghaiStation {
    final loc = liveLocation;
    if (loc == null || loc.city.id != 'SH' || !_recent(loc.timestamp)) return null;
    final name = loc.nearestStation?.name;
    return name != null && network.stationID(name) != null ? name : null;
  }

  /// 只更新候选，不改写用户所选路线。
  Future<CompositeLocationResult?> refreshCompositeLocation({bool requestPermissionIfNeeded = false}) async {
    if (_locating || _disposed) return null;
    _locating = true;
    notifyListeners();
    try {
      final atlas = cityAtlas;
      final result = await CompositeLocationService.resolve(atlas, requestPermissionIfNeeded: requestPermissionIfNeeded);
      if (!identical(atlas, cityAtlas) || _disposed) return null;
      liveLocation = result;
      return liveLocation;
    } finally {
      _locating = false;
      if (!_disposed) notifyListeners();
    }
  }

  final navigation = SessionNavigation();
  final session = InteractionSession();

  void observe(Interaction action) {
    if (!learningEnabled || _disposed) return;
    session.observe(action);
  }

  String get currentActivity {
    if (!learningEnabled || session.activity != '查询路线') return session.activity;
    final now = nowMillis();
    final time = shanghaiClock(now);
    final recent = trainingTrips
        .where((t) {
          final then = shanghaiClock(t.time);
          return t.from == _state.calcOriginName && workingDay(then) == workingDay(time) && (then.hour - time.hour).abs() <= 1;
        })
        .take(6)
        .toList();
    if (recent.length >= 3 && recent.where((t) => t.to == _state.calcDestName).length * 4 >= recent.length * 3) return '疑似通勤查询';
    return session.activity;
  }

  bool hidden(String from, String to) => _hiddenRoutes.contains((from, to));
  int suggestionRevision = 0;
  List<PassRideRecord> eligibleRides(int time) => CommuteMentalModel.eligibleRides(_state, network, 'SH', time);
  String? routeHint(MetroRouteResult shortest, MetroRouteResult fewer) =>
      CommuteMentalModel.routeHint(_state, network, shortest, fewer, nowMillis());
  final _hiddenRoutes = <(String, String)>{};
  String? fleetLine;
  String? fleetCity;

  void clearSession() {
    session.clear();
    suggestionRevision++;
    navigation.clear();
    _hiddenRoutes.clear();
    fleetCity = fleetLine = null;
  }

  void hideSuggestion(String from, String to, bool hide) {
    suggestionRevision++;
    if (hide) {
      _hiddenRoutes.add((from, to));
      if (_hiddenRoutes.length > 32) _hiddenRoutes.remove(_hiddenRoutes.first);
    } else {
      _hiddenRoutes.remove((from, to));
    }
    notifyListeners();
  }

  LocalDestinationRanker? _ranker, _seed;
  TripTransformerV3Weights? _v3Weights;
  TripTransformerV3Ranker? _v3Ranker, _v3Seed;
  AmieFoundationWeights? _amieWeights;
  AmieHybridRanker? _amieRanker, _amieSeed;
  final NeuralTelemetryBus telemetry = NeuralTelemetryBus();
  bool _learningPaused = false;
  bool get learningPaused => _learningPaused;
  TripTransformerV3Weights? get v3Weights => _v3Weights;
  TripTransformerV3Ranker? get v3Ranker => _v3Ranker;
  AmieFoundationWeights? get amieWeights => _amieWeights;
  AmieHybridRanker? get amieRanker => _amieRanker;

  late final _lineMasks = {for (final s in network.stations) s.name: s.lineIDs.fold<int>(0, (m, id) => m | (1 << id))};
  late final List<String> _shStationNames = [for (final s in network.stations) s.name];
  late final Int64List _shLineMaskList = Int64List.fromList([for (final s in network.stations) _lineMasks[s.name] ?? 0]);

  LocalDestinationRanker? get learningReport => _ranker;
  int _revision = 0;
  bool _training = false;
  bool get training => _training;
  bool trainingFailed = false;
  bool get learningEnabled => _state.preferences.personalized && _state.preferences.neuralRanking;
  bool get rankerReady => (_amieRanker?.ready ?? false) || (_v3Ranker?.ready ?? false) || (_ranker?.ready ?? false);
  Future<void>? _worker;
  Future<void> get learningSettled => _worker ?? Future.value();
  List<Trip> get trainingTrips => CommuteMentalModel.history(_state, network, 'SH', nowMillis());

  EngineLifecycleState get engineLifecycleState {
    if (!_state.preferences.personalized) return EngineLifecycleState.offline;
    if (!learningEnabled) return EngineLifecycleState.rulesOnly;
    if (trainingFailed) return EngineLifecycleState.fallback;
    if (_learningPaused) return EngineLifecycleState.paused;
    if (_training) return trainingTrips.length <= 20 ? EngineLifecycleState.adapting : EngineLifecycleState.training;
    if (_amieRanker != null || _v3Ranker != null) {
      if (trainingTrips.isEmpty) return EngineLifecycleState.idle;
      return trainingTrips.length <= 20 ? EngineLifecycleState.adapting : EngineLifecycleState.active;
    }
    if (_ranker?.ready ?? false) return EngineLifecycleState.active;
    if (trainingTrips.length >= 8) return EngineLifecycleState.shadow;
    return EngineLifecycleState.idle;
  }

  void attachAmieWeights(Uint8List bytes) {
    try {
      final w = AmieFoundationWeights.fromBytes(bytes);
      _amieWeights = w;
      _amieRanker = AmieHybridRanker.create(
        weights: w,
        stationNames: _shStationNames,
        lineMasks: _shLineMaskList,
        lineMaskMap: _lineMasks,
        newestFirst: const [],
        adaptPersonal: false,
      );
      telemetry.log(
        NeuralEventKind.load,
        'AMIE 基座已离线加载 (${w.modelName})',
        '${w.totalParams} 参数 · ${(w.weightBytes / 1024).toStringAsFixed(1)} KiB · ${w.dtype.toUpperCase()} · 无梯度 ANP+JEPA · SHA ${w.blobSha256.substring(0, w.blobSha256.length < 8 ? w.blobSha256.length : 8)}',
      );
      if (learningEnabled && !_learningPaused && trainingTrips.isNotEmpty) {
        _invalidateLearning();
      }
    } catch (e) {
      _amieWeights = null;
      _amieRanker = null;
      telemetry.log(NeuralEventKind.fallback, 'AMIE 权重加载失败，回退规则/V2', '$e');
    }
  }

  void attachV3Weights(Uint8List bytes) {
    try {
      final w = TripTransformerV3Weights.fromBytes(bytes);
      _v3Weights = w;
      _v3Ranker = TripTransformerV3Ranker.create(
        weights: w,
        stationNames: _shStationNames,
        lineMasks: _shLineMaskList,
        lineMaskMap: _lineMasks,
        newestFirst: const [],
        trainPersonal: false,
      );
      telemetry.log(
        NeuralEventKind.load,
        'V3 基座已离线加载 (${w.modelName})',
        '${w.totalParams} 参数 · ${(w.weightBytes / 1024).toStringAsFixed(1)} KiB · ${w.dtype.toUpperCase()} · T=${w.nLoops} · SHA ${w.blobSha256.substring(0, w.blobSha256.length < 8 ? w.blobSha256.length : 8)}',
      );
      if (learningEnabled && !_learningPaused && trainingTrips.isNotEmpty) {
        _invalidateLearning();
      }
    } catch (e) {
      _v3Weights = null;
      _v3Ranker = null;
      telemetry.log(NeuralEventKind.fallback, 'V3 权重加载失败，回退规则/V2', '$e');
    }
  }

  void _invalidateLearning({bool append = false, bool correction = false}) {
    _seed = append && learningEnabled && (_ranker?.historySize ?? 96) < 96 ? _ranker : null;
    _v3Seed = append && learningEnabled && (_v3Ranker?.historySize ?? 96) < 96 ? _v3Ranker : null;
    final tripsNow = trainingTrips;
    final reuse = correction && learningEnabled && !_learningPaused && (_amieRanker?.canCorrectLatest(tripsNow) ?? false);
    _amieSeed = reuse || (append && learningEnabled && (_amieRanker?.historySize ?? 96) < 96) ? _amieRanker : null;
    _revision++;
    _ranker = null;
    if (_amieWeights != null && !_learningPaused && (!learningEnabled || tripsNow.isEmpty || !append)) {
      _amieRanker = AmieHybridRanker.create(
        weights: _amieWeights!,
        stationNames: _shStationNames,
        lineMasks: _shLineMaskList,
        lineMaskMap: _lineMasks,
        newestFirst: const [],
        adaptPersonal: false,
      );
    }
    if (_v3Weights != null && !_learningPaused && (!learningEnabled || tripsNow.isEmpty || !append)) {
      _v3Ranker = TripTransformerV3Ranker.create(
        weights: _v3Weights!,
        stationNames: _shStationNames,
        lineMasks: _shLineMaskList,
        lineMaskMap: _lineMasks,
        newestFirst: const [],
        trainPersonal: false,
      );
    }
    trainingFailed = false;
    final needAmie = learningEnabled && !_learningPaused && _amieWeights != null && tripsNow.isNotEmpty;
    final needV3 = learningEnabled && !_learningPaused && _amieWeights == null && _v3Weights != null && tripsNow.isNotEmpty;
    // Skip redundant V2 backprop Isolate when AMIE or V3 is active (V2 stays available as fallback).
    final needV2 = learningEnabled && !_learningPaused && _amieWeights == null && _v3Weights == null && _state.rideLogs.length >= 8;
    _training = needV2 || needAmie || needV3;
    if (_training) _worker ??= Future.delayed(reuse ? Duration.zero : const Duration(milliseconds: 24), _learn);
  }

  static Future<LocalDestinationRanker> _fit(List<Trip> trips, Map<String, int> mask, LocalDestinationRanker? seed) =>
      Isolate.run(() => seed?.advance(trips) ?? LocalDestinationRanker.train(trips, mask));

  static Future<AmieHybridRanker> _fitAmie(
    AmieFoundationWeights weights,
    List<String> stationNames,
    Int64List lineMasks,
    Map<String, int> maskMap,
    List<Trip> trips,
    AmieHybridRanker? seed,
  ) => Isolate.run(
    () => seed != null
        ? seed.advance(trips, adaptPersonal: true)
        : AmieHybridRanker.create(
            weights: weights,
            stationNames: stationNames,
            lineMasks: lineMasks,
            lineMaskMap: maskMap,
            newestFirst: trips,
            adaptPersonal: true,
          ),
  );

  static Future<TripTransformerV3Ranker> _fitV3(
    TripTransformerV3Weights weights,
    List<String> stationNames,
    Int64List lineMasks,
    Map<String, int> maskMap,
    List<Trip> trips,
    TripTransformerV3Ranker? seed,
  ) => Isolate.run(
    () => seed != null
        ? seed.advance(trips, trainPersonal: true)
        : TripTransformerV3Ranker.create(
            weights: weights,
            stationNames: stationNames,
            lineMasks: lineMasks,
            lineMaskMap: maskMap,
            newestFirst: trips,
            trainPersonal: true,
          ),
  );

  Future<void> _learn() async {
    while (!_disposed && _training) {
      final stamp = _revision;
      final trips = trainingTrips;
      final seed = _seed;
      final v3Seed = _v3Seed;
      final amieSeed = _amieSeed;
      _seed = null;
      _v3Seed = null;
      _amieSeed = null;
      final w = _v3Weights;
      final aw = _amieWeights;
      if (trips.isEmpty || _learningPaused) break;
      try {
        final prevDrifts = _amieRanker?.bayes.driftEvents ?? _v3Ranker?.adapter.driftEvents ?? 0;
        LocalDestinationRanker? nextV2;
        if (aw == null && w == null && trips.length >= 8) {
          nextV2 = await _fit(trips, _lineMasks, seed);
        }
        AmieHybridRanker? nextAmie;
        if (aw != null && trips.isNotEmpty) {
          nextAmie = await _fitAmie(aw, _shStationNames, _shLineMaskList, _lineMasks, trips, amieSeed);
        }
        TripTransformerV3Ranker? nextV3;
        if (aw == null && w != null && trips.isNotEmpty) {
          nextV3 = await _fitV3(w, _shStationNames, _shLineMaskList, _lineMasks, trips, v3Seed);
        }
        if (stamp != _revision) continue;
        if (!_disposed && learningEnabled && !_learningPaused) {
          _ranker = nextV2;
          if (nextAmie != null) {
            _amieRanker = nextAmie;
            telemetry.lastTrainMicros = nextAmie.lastAdaptMicros;
            telemetry.log(
              NeuralEventKind.adapt,
              'AMIE 无梯度贝叶斯与潜状态适应完成',
              '样本=${nextAmie.historySize} · 贝叶斯更新=${nextAmie.bayes.bayesUpdates} · L2(z)=${nextAmie.lastZUserNorm.toStringAsFixed(2)} · ${(nextAmie.lastAdaptMicros / 1000.0).toStringAsFixed(1)}ms',
            );
            if (nextAmie.bayes.driftEvents > prevDrifts) {
              telemetry.log(NeuralEventKind.drift, 'AMIE 检测到行为漂移信号', '累计漂移=${nextAmie.bayes.driftEvents} · 已加速衰减旧后验计数并暂停早退 8 笔');
            }
          }
          if (nextV3 != null) {
            _v3Ranker = nextV3;
          }
        }
      } catch (e) {
        if (stamp != _revision) continue;
        trainingFailed = true;
        telemetry.log(NeuralEventKind.fallback, '后台适应异常 · 已回退规则', '$e');
      }
      break;
    }
    _seed = null;
    _v3Seed = null;
    _amieSeed = null;
    _worker = null;
    _training = false;
    if (!_disposed) notifyListeners();
  }

  void toggleLearningPaused() {
    _learningPaused = !_learningPaused;
    telemetry.log(
      NeuralEventKind.control,
      _learningPaused ? '已暂停端侧适应' : '已恢复端侧适应',
      _learningPaused ? '保持当前基座与个人后验，停止后台增量更新' : '恢复后台 Isolate 无梯度适应',
    );
    if (!_learningPaused && learningEnabled) {
      _invalidateLearning();
    }
    notifyListeners();
  }

  void resetPersonalV3Weights() {
    _revision++; // Invalidate any in-flight background worker so it cannot overwrite reset state.
    _ranker = null;
    _seed = null;
    _amieSeed = null;
    _v3Seed = null;
    telemetry.clear();
    if (_amieWeights != null) {
      _amieRanker = AmieHybridRanker.create(
        weights: _amieWeights!,
        stationNames: _shStationNames,
        lineMasks: _shLineMaskList,
        lineMaskMap: _lineMasks,
        newestFirst: const [],
        adaptPersonal: false,
      );
    }
    if (_v3Weights != null) {
      _v3Ranker = TripTransformerV3Ranker.create(
        weights: _v3Weights!,
        stationNames: _shStationNames,
        lineMasks: _shLineMaskList,
        lineMaskMap: _lineMasks,
        newestFirst: const [],
        trainPersonal: false,
      );
    }
    // Advance learnAfter so previous rides are not silently replayed on the next ride.
    _commit((d) => d.copyWith(preferences: d.preferences.copyWith(learnAfter: nowMillis())));
    telemetry.log(NeuralEventKind.control, '已重置个人后验、情景记忆与潜状态', '冻结 AMIE 基座与乘车账本均保持不变');
    notifyListeners();
  }

  PredictionObservation? runTestInference({String? originName, bool isOriginTask = false}) {
    final now = nowMillis();
    final recent = CommuteMentalModel.history(_state, network, 'SH', now);
    final orig = isOriginTask ? null : (originName ?? _state.calcOriginName);
    if (_amieRanker != null) {
      final out = _amieRanker!.predictWithObservation(
        recent,
        orig,
        now,
        neuralEnabled: learningEnabled,
        captureTrace: telemetry.collecting,
      );
      telemetry.recordInference(out.observation);
      notifyListeners();
      return out.observation;
    }
    final v3 = _v3Ranker;
    if (v3 == null) {
      telemetry.log(NeuralEventKind.fallback, '测试推理回退规则', 'AMIE/V3 基座尚未加载，使用规则排序');
      notifyListeners();
      return null;
    }
    final out = v3.predictWithObservation(recent, orig, now, neuralEnabled: learningEnabled);
    telemetry.recordInference(out.observation);
    notifyListeners();
    return out.observation;
  }

  String exportNeuralDiagnosticsJson() {
    if (_amieRanker != null) {
      return telemetry.encodeDiagnosticsJson(
        state: engineLifecycleState,
        modelInfo: _amieRanker!.modelInfoMap(),
        curve: _amieRanker!.curve,
        layers: _amieRanker!.allLayerSpecs(),
      );
    }
    final v3 = _v3Ranker;
    final info =
        v3?.modelInfoMap() ??
        {
          'modelName': 'TripTransformer-V2-Fallback',
          'version': 'V2',
          'totalParams': _ranker != null ? _ranker!.bytes ~/ 4 : 2048,
          'trainableParams': _ranker != null ? _ranker!.bytes ~/ 4 : 2048,
          'weightBytes': _ranker?.bytes ?? 8192,
          'dtype': 'FP32',
          'backend': 'Pure Dart AOT · Isolate',
        };
    return telemetry.encodeDiagnosticsJson(
      state: engineLifecycleState,
      modelInfo: info,
      curve: v3?.adapter.curve ?? const [],
      layers: v3?.allLayerSpecs() ?? const [],
    );
  }

  void deleteLearningData() {
    clearSession();
    telemetry.clear();
    _learningPaused = false;
    _commit(
      (d) => d.copyWith(
        recentQueries: const [],
        longTermMemory: const LongTermMobilityMemory(),
        preferences: d.preferences.copyWith(personalized: false, neuralRanking: false, learnAfter: nowMillis()),
      ),
    );
  }

  void restartLearning() {
    resetPersonalV3Weights();
    _commit(
      (d) => d.copyWith(
        longTermMemory: const LongTermMobilityMemory(),
        preferences: d.preferences.copyWith(learnAfter: nowMillis()),
      ),
    );
  }

  // MARK: - 常去地点（家 / 公司 / 学校 / 自定义）

  SavedStationPlace? savedPlaceByKind(SavedPlaceKind kind) => _state.savedPlaces.where((p) => p.kind == kind).firstOrNull;

  void setSavedPlace({required SavedPlaceKind kind, required String stationName, String? label, String? id}) {
    final clean = stationName.trim();
    if (clean.isEmpty || fullMap.stationID(clean) == null) return;
    _commit((d) {
      final next = [...d.savedPlaces];
      if (kind != SavedPlaceKind.custom) {
        next.removeWhere((p) => p.kind == kind);
        next.insert(0, SavedStationPlace(kind: kind, label: label ?? kind.defaultLabel, stationName: clean));
      } else if (id != null) {
        final idx = next.indexWhere((p) => p.id == id);
        if (idx >= 0) {
          next[idx] = next[idx].copyWith(label: label, stationName: clean);
        } else {
          next.add(SavedStationPlace(kind: kind, label: label, stationName: clean));
        }
      } else {
        next.add(SavedStationPlace(kind: kind, label: label, stationName: clean));
      }
      // 保持顺序：家 -> 公司 -> 学校 -> 自定义
      next.sort((a, b) => a.kind.index.compareTo(b.kind.index));
      return d.copyWith(savedPlaces: next);
    });
  }

  void removeSavedPlace(String id) => _commit((d) => d.copyWith(savedPlaces: d.savedPlaces.where((p) => p.id != id).toList()));

  Map<String, String> predictOrigins({DateTime? travelTime}) {
    final time = travelTime?.millisecondsSinceEpoch ?? nowMillis();
    final history = CommuteMentalModel.history(_state, network, 'SH', time);
    Map<String, String> outMap;
    if (travelTime == null && _state.preferences.personalized && _amieRanker != null) {
      final out = _amieRanker!.predictWithObservation(
        history,
        null,
        time,
        neuralEnabled: learningEnabled,
        captureTrace: telemetry.collecting,
        longTermKindAffinity: _state.longTermMemory.normalizedSemanticAffinity,
      );
      telemetry.recordInference(out.observation);
      outMap = {for (final s in stationOrder(out.scores).take(4)) s: out.scores[s]!.reason};
    } else if (travelTime == null && learningEnabled && _v3Ranker != null) {
      final out = _v3Ranker!.predictWithObservation(history, null, time, neuralEnabled: true);
      telemetry.recordInference(out.observation);
      outMap = {for (final s in stationOrder(out.scores).take(4)) s: out.scores[s]!.reason};
    } else {
      final scores = travelTime == null && _ranker != null ? _ranker!.rank(history, null, time) : historyPolicy(history, null, time);
      outMap = {for (final s in stationOrder(scores).take(4)) s: scores[s]!.reason};
    }
    // 融入用户设定的家 / 公司 / 学校（工作日早高峰优先家出发，晚高峰优先公司/学校出发）
    if (_state.preferences.personalized && _state.savedPlaces.isNotEmpty) {
      final dt = shanghaiClock(time);
      final work = workingDay(dt);
      final morning = work && dt.hour >= 6 && dt.hour <= 10;
      final evening = work && dt.hour >= 16 && dt.hour <= 23;
      final ordered = <SavedStationPlace>[
        if (morning) ..._state.savedPlaces.where((p) => p.kind == SavedPlaceKind.home),
        if (evening) ..._state.savedPlaces.where((p) => p.kind == SavedPlaceKind.work || p.kind == SavedPlaceKind.school),
        ..._state.savedPlaces,
      ];
      final merged = <String, String>{};
      if (history.length < 8) {
        for (final p in ordered) {
          merged.putIfAbsent(p.stationName, () => p.label);
        }
      }
      for (final e in outMap.entries) {
        merged.putIfAbsent(e.key, () => e.value);
      }
      for (final p in ordered) {
        merged.putIfAbsent(p.stationName, () => p.label);
      }
      return {for (final e in merged.entries.take(5)) e.key: e.value};
    }
    return outMap;
  }

  void setRecommendations({bool? personalized, bool? neural}) {
    _commit(
      (d) => d.copyWith(
        preferences: d.preferences.copyWith(personalized: personalized, neuralRanking: neural),
      ),
    );
  }

  /// 出行心智模型预测此刻最可能的目的地（融合 AMIE 层次贝叶斯+情景记忆+无梯度ANP探索头 + 时段节律 + 枢纽）。
  List<SmartDestination> predictDestinations({String? cityId, String? origin, DateTime? now, int limit = 6, bool includeQueries = true}) {
    final cid = cityId ?? 'SH';
    if (cid != 'SH' && !multiCity) return const [];
    final orig = origin ?? (cid == 'SH' ? _state.calcOriginName : (liveLocation?.nearestStation?.name ?? ''));
    final useModel = _state.preferences.personalized && cid == 'SH' && now == null;
    final hidden = cid == 'SH' && now == null ? _hiddenRoutes.where((e) => e.$1 == orig).map((e) => e.$2).toSet() : <String>{};
    return CommuteMentalModel.predictDestinations(
      ranker: (useModel && _state.preferences.neuralRanking) ? _ranker : null,
      v3Ranker: (useModel && _state.preferences.neuralRanking) ? _v3Ranker : null,
      captureTrace: telemetry.collecting,
      amieRanker: useModel ? _amieRanker : null,
      onV3Observation: useModel && telemetry.collecting ? telemetry.recordInference : null,
      includeQueries: includeQueries,
      data: _state,
      network: network,
      fullMap: fullMap,
      atlas: cityAtlas,
      cityId: cid,
      currentOrigin: orig,
      now: now,
      limit: limit + hidden.length,
    ).where((s) => !hidden.contains(s.stationName)).take(limit).toList();
  }

  Future<void> _writeChain = Future.value();

  static Future<ToolboxController> load() async {
    final compact = await rootBundle.loadString('assets/data/shmetro_compact.json');
    final full = await rootBundle.loadString('assets/data/shmetro_full_map.json');
    CityStationAtlas atlas;
    try {
      final rawAtlas = await rootBundle.loadString('assets/data/sh_stations.json');
      atlas = CityStationAtlas.fromJsonString(rawAtlas);
    } catch (_) {
      atlas = CityStationAtlas.empty();
    }
    MetroFleetDatabase.ensureIndexed();
    File? file;
    try {
      final dir = Directory('${(await getApplicationSupportDirectory()).path}/ShanghaiMetroFare');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      file = File('${dir.path}/commute_data.json');
    } catch (_) {
      file = null;
    }
    final c = ToolboxController._(MetroCompactNetwork(compact), MetroFullMapNetwork(full), atlas, file);
    c.reloadFromDisk();
    if (c.state.preferences.multiCity) {
      try {
        final fullAtlas = CityStationAtlas.fromJsonString(
          await rootBundle.loadString('assets/data/china_metro_stations.json', cache: false),
        );
        final parser = TransitNotificationParser(c.fullMap, fullAtlas);
        c.cityAtlas = fullAtlas;
        c.transitParser = parser;
      } catch (_) {
        c.telemetry.log(NeuralEventKind.fallback, '多城市数据不可用', '仅加载上海站点');
      }
    }
    try {
      final bd = await rootBundle.load('assets/models/amie_foundation.bin');
      c.attachAmieWeights(bd.buffer.asUint8List());
    } catch (_) {
      try {
        final bd = await rootBundle.load('assets/models/trip_transformer_v3.bin');
        c.attachV3Weights(bd.buffer.asUint8List());
      } catch (_) {
        c.telemetry.log(NeuralEventKind.fallback, '未检测到离线基座资产', '继续使用端侧规则与统计策略');
      }
    }
    if (file == null) c.loadError = "本机存储目录暂时不可用，本次操作仅在内存中保留，请及时导出备份。";
    c._syncNativeAutoRecordConfig();
    return c;
  }

  /// 测试 / 预览用：不落盘。
  factory ToolboxController.inMemory(
    String compactJson,
    String fullJson, {
    String? atlasJson,
    bool multiCity = false,
    Uint8List? amieWeightsBytes,
    Uint8List? v3WeightsBytes,
  }) {
    MetroFleetDatabase.ensureIndexed();
    final atlas = atlasJson != null ? CityStationAtlas.fromJsonString(atlasJson) : CityStationAtlas.empty();
    final c = ToolboxController._(
      MetroCompactNetwork(compactJson),
      MetroFullMapNetwork(fullJson),
      multiCity ? atlas : atlas.shanghaiOnly(),
      null,
    );
    if (amieWeightsBytes != null) c.attachAmieWeights(amieWeightsBytes);
    if (multiCity && atlas.cities.length > 1) c._state = c._state.copyWith(preferences: c._state.preferences.copyWith(multiCity: true));
    if (v3WeightsBytes != null) c.attachV3Weights(v3WeightsBytes);
    return c;
  }

  // MARK: - 派生计算

  MetroRouteResult? calcRoute() => engine.calcRoute(_state);
  int calcEffectiveFare() => engine.calcEffectiveFare(_state);
  MetroRouteResult? passRoute() => engine.passRoute(_state);
  double passEffectiveFare() => engine.passEffectiveFare(_state);
  CommuteEvaluationSummary evaluate({int? rides, double? fare}) => engine.evaluate(_state, rides: rides, fare: fare);
  PriceHikeComparison? priceHikeComparison() => engine.priceHikeComparison(_state);
  PurchasedPassUsageSummary purchasedPassSummary() => engine.purchasedPassSummary(_state);
  RideMilestoneSummary rideMilestoneSummary() => engine.rideMilestoneSummary(multiCity ? _state : _state.copyWith(rideLogs: visibleRides));
  MetroFootprintSummary footprintSummary() =>
      engine.footprintSummary(_state.checkedInSegments.toSet(), checkedStations: _state.checkedInStations.toSet());
  (List<String>, List<String>) currentPassFootprint() =>
      engine.footprintFromRides(_state.rideLogs.where((r) => engine.belongsToPass(r, _state.purchasedPass)).toList());

  // MARK: - 偏好

  void setColorScheme(AppColorSchemeMode m) => _commit((d) => d.copyWith(preferences: d.preferences.copyWith(colorScheme: m)));
  void setPalette(RelayAccentPalette p) => _commit((d) => d.copyWith(preferences: d.preferences.copyWith(relayPalette: p)));
  void setTrainLivery(TrainLiveryPreference l) => _commit((d) => d.copyWith(preferences: d.preferences.copyWith(trainLivery: l)));
  void setShowHomeTrivia(bool v) => _commit((d) => d.copyWith(preferences: d.preferences.copyWith(showHomeTrivia: v)));
  void setReduceMotion(bool v) => _commit((d) => d.copyWith(preferences: d.preferences.copyWith(reduceMotion: v)));
  void setHapticEnabled(bool v) => _commit((d) => d.copyWith(preferences: d.preferences.copyWith(hapticEnabled: v)));
  void setAutoPopAfterRideLog(bool v) => _commit((d) => d.copyWith(preferences: d.preferences.copyWith(autoPopAfterRideLog: v)));

  void dismissOnboardingHint() {
    if (_state.preferences.onboardingHintDismissed) return;
    _commit((d) => d.copyWith(preferences: d.preferences.copyWith(onboardingHintDismissed: true)));
  }

  void _syncNativeAutoRecordConfig() {
    final p = _state.preferences;
    unawaited(
      AutoRecordBridge.setNativeConfig(
        enabled: p.autoRecordEnabled,
        locationAssist: p.autoLocationAssist,
        passiveLocation: p.passiveLocationSensing,
      ),
    );
  }

  void setAutoRecordEnabled(bool v) {
    _commit(
      (d) => d.copyWith(
        preferences: d.preferences.copyWith(autoRecordEnabled: v),
        autoCaptureContext: v ? d.autoCaptureContext : const AutoCaptureContext(),
      ),
    );
    _syncNativeAutoRecordConfig();
  }

  void setAutoRecordMode(AutoRecordMode m) => _commit((d) => d.copyWith(preferences: d.preferences.copyWith(autoRecordMode: m)));
  void setAutoRecordBusTransfer(bool v) => _commit((d) => d.copyWith(preferences: d.preferences.copyWith(autoRecordBusTransfer: v)));

  void setAutoLocationAssist(bool v) {
    _commit((d) => d.copyWith(preferences: d.preferences.copyWith(autoLocationAssist: v)));
    _syncNativeAutoRecordConfig();
  }

  void setPassiveLocationSensing(bool v) {
    _commit((d) => d.copyWith(preferences: d.preferences.copyWith(passiveLocationSensing: v)));
    _syncNativeAutoRecordConfig();
  }

  /// 前台一键查找离当前位置最近的全国 26 城轨交车站。
  Future<NearestStationMatch?> locateNearestStation({double maxDistanceMeters = 3000.0}) async {
    final ok = await AutoRecordBridge.requestForegroundLocation();
    if (!ok) return null;
    final fix = await AutoRecordBridge.getCurrentLocation();
    if (fix == null) return null;
    return cityAtlas.nearestStation(fix.lat, fix.lon, maxDistanceMeters: maxDistanceMeters);
  }

  NationalFootprintSummary nationalFootprintSummary() {
    final counts = <String, int>{};
    var nonSh = 0;
    for (final r in _state.rideLogs) {
      counts[r.cityId] = (counts[r.cityId] ?? 0) + 1;
      if (r.cityId != 'SH') nonSh++;
    }
    if (_state.checkedInSegments.isNotEmpty) {
      counts.putIfAbsent('SH', () => 0);
    }
    final ordered = counts.keys.toList()
      ..sort((a, b) {
        if (a == 'SH') return -1;
        if (b == 'SH') return 1;
        return (counts[b] ?? 0).compareTo(counts[a] ?? 0);
      });
    return NationalFootprintSummary(visitedCityIds: ordered, nonShanghaiRideCount: nonSh, rideCountByCity: counts);
  }

  // MARK: - 自动记录引擎（支持全国 26 城、NFC/焦点通知、微信支付宝乘车码与隧道低功耗定位）

  bool _syncing = false;
  // This is a file-local receipt, deliberately excluded from portable backups.
  String? _lastBatch;
  Future<AutoRecordSyncResult> syncNativeAutoCaptures() async {
    const empty = AutoRecordSyncResult();
    if (!_state.preferences.autoRecordEnabled || _syncing || _file == null || loadError != null || saveFailed) return empty;
    _syncing = true;
    try {
      // A previously saved but unacknowledged batch can precede new notifications.
      for (var i = 0; i < 2; i++) {
        final batch = await AutoRecordBridge.readCaptureBatch();
        if (batch == null || !_state.preferences.autoRecordEnabled || _disposed || loadError != null || saveFailed) return empty;
        if (batch.$1 == _lastBatch) {
          if (!await AutoRecordBridge.ackCaptureBatch(batch.$1)) return empty;
          continue;
        }
        final result = ingestAutoCaptureEvents(batch.$2, batchId: batch.$1);
        await _writeChain;
        if (saveFailed || _disposed || loadError != null) return empty;
        await AutoRecordBridge.ackCaptureBatch(batch.$1);
        return result;
      }
      return empty;
    } finally {
      _syncing = false;
    }
  }

  AutoRecordSyncResult ingestAutoCaptureEvents(List<AutoCaptureRawEvent> events, {bool preview = false, String? batchId}) {
    if (events.isEmpty && batchId == null) return const AutoRecordSyncResult();
    final before = _state;
    final ordered = [...events]..sort((a, b) => a.timestamp.compareTo(b.timestamp));

    var working = _state;
    var ctx = working.autoCaptureContext;
    final busEnabled = working.preferences.autoRecordBusTransfer;
    final autoMode = working.preferences.autoRecordMode == AutoRecordMode.auto;

    final autoLogged = <PassRideRecord>[];
    // Count only surviving additions after richer wallet updates replace
    // partial or location-only candidates in the same delivery.
    final priorPending = before.pendingAutoRides.map((p) => p.id).toSet();
    var busTransferLinked = 0;
    var entryDetected = false;

    var dirty = false;

    const busWindowMs = 120 * 60 * 1000;
    const entryWindowMs = 4 * 60 * 60 * 1000;
    const dedupeWindowMs = 3 * 60 * 1000;
    const minTunnelTravelMs = 4 * 60 * 1000;
    const maxTunnelTravelMs = 95 * 60 * 1000;

    for (final raw in ordered) {
      final ev = transitParser.parse(raw);
      final external = raw.packageName == 'ios.shortcut.url' || raw.packageName == 'shmetro.deeplink';
      if (external && ev.kind != ParsedTransitKind.metroExit) continue;
      if (ev.cityId != "SH" && !multiCity) continue;
      switch (ev.kind) {
        case ParsedTransitKind.ignored:
          continue;

        case ParsedTransitKind.locationPing:
          final station = ev.originName;
          if (station == null) continue;
          // 隧道失星复星启发式：上一站 4~95 分钟前且同城不同站、直线距离 >= 0.8 km、合理速度 10~115 km/h → 仅入待确认（标注「定位推测」）
          if (ctx.lastLocStation != null && ctx.lastLocAt != null && ctx.lastLocCityId == ev.cityId && ctx.lastLocStation != station) {
            final dtMs = ev.timestamp - ctx.lastLocAt!;
            if (dtMs >= minTunnelTravelMs && dtMs <= maxTunnelTravelMs) {
              final distKm = cityAtlas.estimateDistanceKm(ev.cityId, ctx.lastLocStation!, station) ?? 0.0;
              final hours = dtMs / 3600000.0;
              final speedKmh = hours > 0 ? distKm / hours : 0.0;
              if (distKm >= 0.9 && speedKmh >= 10.0 && speedKmh <= 115.0) {
                final dup =
                    working.rideLogs.any(
                      (r) =>
                          r.cityId == ev.cityId &&
                          r.originName == ctx.lastLocStation &&
                          r.destName == station &&
                          (r.date - ev.timestamp).abs() <= 15 * 60 * 1000,
                    ) ||
                    working.pendingAutoRides.any(
                      (p) =>
                          p.cityId == ev.cityId &&
                          p.originName == ctx.lastLocStation &&
                          p.destName == station &&
                          (p.timestamp - ev.timestamp).abs() <= 15 * 60 * 1000,
                    );
                if (!dup) {
                  final pending = PendingAutoRide(
                    timestamp: ev.timestamp,
                    cityId: ev.cityId,
                    originName: ctx.lastLocStation,
                    destName: station,
                    sourcePackage: ev.sourcePackage,
                    rawSummary: '定位推测：${ctx.lastLocStation} → $station（间隔 ${(dtMs / 60000).round()} 分钟）',
                    isLocationInferred: true,
                  );
                  working = working.copyWith(pendingAutoRides: [pending, ...working.pendingAutoRides].take(20).toList());
                }
              }
            }
          }
          ctx = AutoCaptureContext(
            inferredEntry: ctx.inferredEntry,
            activeEntryCityId: ctx.activeEntryCityId,
            activeEntryStation: ctx.activeEntryStation,
            activeEntryAt: ctx.activeEntryAt,
            busCityId: ctx.busCityId,
            lastBusTapAt: ctx.lastBusTapAt,
            lastBusFare: ctx.lastBusFare,
            lastLocCityId: ev.cityId,
            lastLocStation: station,
            lastLocAt: ev.timestamp,
          );
          dirty = true;

        case ParsedTransitKind.busRide:
          if (!busEnabled) continue;
          final busFare = (ev.deductedAmount ?? working.busFare).clamp(1.0, 4.0);
          var linkedPost = false;

          if (working.rideLogs.isNotEmpty) {
            final idx = working.rideLogs.indexWhere(
              (r) => r.cityId == ev.cityId && !r.hasBusAfter && ev.timestamp >= r.date && (ev.timestamp - r.date) <= busWindowMs,
            );
            if (idx >= 0) {
              final target = working.rideLogs[idx];
              working = engine.updateRideRecord(working, target.copyWith(hasBusAfter: true, busFare: busFare));
              busTransferLinked++;
              linkedPost = true;
              dirty = true;
            }
          }
          if (!linkedPost && working.pendingAutoRides.isNotEmpty) {
            final idx = working.pendingAutoRides.indexWhere(
              (p) => p.cityId == ev.cityId && !p.hasBusAfter && ev.timestamp >= p.timestamp && (ev.timestamp - p.timestamp) <= busWindowMs,
            );
            if (idx >= 0) {
              final nextPending = [...working.pendingAutoRides];
              nextPending[idx] = nextPending[idx].copyWith(hasBusAfter: true, busFare: busFare);
              working = working.copyWith(pendingAutoRides: nextPending);
              linkedPost = true;
              busTransferLinked++;
              dirty = true;
            }
          }
          ctx = AutoCaptureContext(
            inferredEntry: ctx.inferredEntry,
            activeEntryCityId: ctx.activeEntryCityId,
            activeEntryStation: ctx.activeEntryStation,
            activeEntryAt: ctx.activeEntryAt,
            busCityId: linkedPost ? null : ev.cityId,
            lastBusTapAt: linkedPost ? null : ev.timestamp,
            lastBusFare: linkedPost ? null : busFare,
            lastLocCityId: ctx.lastLocCityId,
            lastLocStation: ctx.lastLocStation,
            lastLocAt: ctx.lastLocAt,
          );
          dirty = true;

        case ParsedTransitKind.metroEntry:
          if (ctx.activeEntryAt != null && ev.timestamp < ctx.activeEntryAt!) continue;
          if (ctx.activeEntryStation != null &&
              ctx.activeEntryCityId == ev.cityId &&
              ctx.activeEntryAt != null &&
              ev.timestamp - ctx.activeEntryAt! <= entryWindowMs &&
              (ev.originName == null || (ev.fromLocation && !ctx.inferredEntry)))
            continue;
          ctx = AutoCaptureContext(
            inferredEntry: ev.fromLocation,
            activeEntryCityId: ev.cityId,
            activeEntryStation: ev.originName,
            activeEntryAt: ev.timestamp,
            busCityId: ctx.busCityId,
            lastBusTapAt: ctx.lastBusTapAt,
            lastBusFare: ctx.lastBusFare,
            lastLocCityId: ev.originName != null ? ev.cityId : ctx.lastLocCityId,
            lastLocStation: ev.originName ?? ctx.lastLocStation,
            lastLocAt: ev.originName != null ? ev.timestamp : ctx.lastLocAt,
          );
          entryDetected = true;
          dirty = true;

        case ParsedTransitKind.metroExit:
          final cityId = ev.cityId;
          // An amount-only update often follows a complete journey. Check
          // it before consuming the next entry or bus-transfer window.
          final alreadyLogged = working.rideLogs.any(
            (r) =>
                r.cityId == cityId &&
                (r.date - ev.timestamp).abs() <= dedupeWindowMs &&
                (ev.originName == null || ev.originName == r.originName) &&
                (ev.destName == null || ev.destName == r.destName) &&
                (ev.originName != null ||
                    ev.destName != null ||
                    (ev.deductedAmount != null && (ev.deductedAmount! - r.singleFare).abs() <= 1.05)),
          );
          if (alreadyLogged) continue;
          var origin = ev.originName;
          var usedPassiveOrigin = ev.fromLocation;
          final dest = ev.destName;
          if (!external &&
              origin == null &&
              ctx.activeEntryStation != null &&
              ctx.activeEntryAt != null &&
              (ctx.activeEntryCityId == null || ctx.activeEntryCityId == cityId) &&
              ev.timestamp >= ctx.activeEntryAt! &&
              (ev.timestamp - ctx.activeEntryAt!) <= entryWindowMs &&
              ctx.activeEntryStation != dest) {
            origin = ctx.activeEntryStation;
            usedPassiveOrigin = usedPassiveOrigin || ctx.inferredEntry;
          }
          // 若进站通知没带站名但被动定位曾记录过上车前所在地铁站（95 分钟内），也可补出出发站（此时走待确认防误判）

          if (!external &&
              origin == null &&
              dest != null &&
              ctx.lastLocStation != null &&
              ctx.lastLocAt != null &&
              ctx.lastLocCityId == cityId &&
              ctx.lastLocStation != dest &&
              ev.timestamp >= ctx.lastLocAt! &&
              (ev.timestamp - ctx.lastLocAt!) <= maxTunnelTravelMs) {
            origin = ctx.lastLocStation;
            usedPassiveOrigin = true;
          }

          final isComplete = origin != null && dest != null && origin != dest;
          final canLog = !external && autoMode && isComplete && !usedPassiveOrigin && canPriceRide(cityId, origin, dest, ev.deductedAmount);
          final matches = working.pendingAutoRides.where((p) {
            if (p.cityId != cityId || (p.timestamp - ev.timestamp).abs() > dedupeWindowMs) return false;
            if (p.originName != null && origin != null && p.originName != origin) return false;
            if (p.destName != null && dest != null && p.destName != dest) return false;
            if (p.isComplete && isComplete) return true;
            if (p.originName == origin && p.destName == dest && p.deductedAmount == ev.deductedAmount) return true;
            if (p.deductedAmount != null && ev.deductedAmount != null) return p.deductedAmount == ev.deductedAmount;
            return (origin != null && p.originName == origin) || (dest != null && p.destName == dest);
          }).toList();
          final previous = matches.length == 1 ? matches.single : null;
          if (previous != null) {
            final richer =
                (isComplete && (!previous.isComplete || (previous.isLocationInferred && !usedPassiveOrigin))) ||
                (!previous.isComplete &&
                    (previous.originName == null && origin != null || previous.destName == null && dest != null) &&
                    (previous.originName == null || origin != null) &&
                    (previous.destName == null || dest != null));
            if (external || !richer) continue;
            working = working.copyWith(pendingAutoRides: working.pendingAutoRides.where((p) => p.id != previous.id).toList());
          }
          var hasBusBefore = previous?.hasBusBefore ?? false;
          var busFare = previous?.busFare ?? working.busFare;
          int? nextBusTapAt = ctx.lastBusTapAt;
          double? nextBusFare = ctx.lastBusFare;
          if (!external && busEnabled && ctx.lastBusTapAt != null && ctx.busCityId == cityId) {
            final refStart =
                (ctx.activeEntryAt != null && ev.timestamp >= ctx.activeEntryAt! && (ev.timestamp - ctx.activeEntryAt!) <= entryWindowMs)
                ? ctx.activeEntryAt!
                : ev.timestamp;
            if (refStart >= ctx.lastBusTapAt! && (refStart - ctx.lastBusTapAt!) <= busWindowMs) {
              hasBusBefore = true;
              busFare = (ctx.lastBusFare ?? working.busFare).clamp(1.0, 4.0);
              nextBusTapAt = null;
              nextBusFare = null;
              busTransferLinked++;
            }
          }

          if (!external &&
              dest != null &&
              (ctx.activeEntryAt == null || (ctx.activeEntryCityId == cityId && ctx.activeEntryAt! <= ev.timestamp))) {
            ctx = AutoCaptureContext(
              activeEntryCityId: null,
              activeEntryStation: null,
              activeEntryAt: null,
              busCityId: nextBusTapAt == null ? null : ctx.busCityId,
              lastBusTapAt: nextBusTapAt,
              lastBusFare: nextBusFare,
              lastLocCityId: dest != null ? cityId : ctx.lastLocCityId,
              lastLocStation: dest ?? ctx.lastLocStation,
              lastLocAt: dest != null ? ev.timestamp : ctx.lastLocAt,
            );
          }

          if (canLog) {
            final baseFare = _canonicalMetroFare(cityId, origin, dest, ev.deductedAmount);
            final recordId = newId();
            working = engine.addRideRecord(
              working,
              recordId: recordId,
              cityId: cityId,
              originName: origin,
              destName: dest,
              singleFare: baseFare,
              hasBusBefore: hasBusBefore,
              hasBusAfter: previous?.hasBusAfter ?? false,
              busFare: busFare,
              dateMillis: ev.timestamp,
            );
            autoLogged.add(working.rideLogs.firstWhere((r) => r.id == recordId));
            dirty = true;
          } else {
            final pending = PendingAutoRide(
              timestamp: ev.timestamp,
              cityId: cityId,
              originName: origin,
              destName: dest,
              deductedAmount: ev.deductedAmount ?? previous?.deductedAmount,
              hasBusBefore: hasBusBefore,
              hasBusAfter: previous?.hasBusAfter ?? false,
              busFare: busFare,
              sourcePackage: ev.sourcePackage,
              rawSummary: ev.rawSummary,
              isLocationInferred: usedPassiveOrigin,
            );
            working = working.copyWith(pendingAutoRides: [pending, ...working.pendingAutoRides].take(20).toList());

            dirty = true;
          }
      }
    }

    if ((dirty || batchId != null) && !preview) {
      if (batchId != null) _lastBatch = batchId;
      working = working.copyWith(autoCaptureContext: ctx);
      _commitDirect(autoLogged.isEmpty ? working : _withLongTermMemory(working));
    }
    final additions = working.pendingAutoRides.where((p) => !priorPending.contains(p.id));
    return AutoRecordSyncResult(
      autoLogged: autoLogged,
      undoLogged: autoLogged.isEmpty || preview ? null : undoRegistration(before),
      addedPending: additions.length,
      busTransferLinked: busTransferLinked,
      entryDetected: entryDetected,
      locationInferredCount: additions.where((p) => p.isLocationInferred).length,
    );
  }

  bool canPriceRide(String city, String origin, String dest, double? paid) {
    if (city != 'SH') return paid != null && paid >= 2 && paid <= 40 && paid == paid.roundToDouble();
    final a = network.stationID(origin), b = network.stationID(dest);
    return a != null && b != null && a != b && network.shortestRoute(a, b) != null;
  }

  int _canonicalMetroFare(String cityId, String origin, String dest, double? deductedAmount) {
    if (cityId == 'SH') {
      final o = network.stationID(origin);
      final t = network.stationID(dest);
      if (o != null && t != null) {
        final route = network.shortestRoute(o, t);
        if (route != null) return route.fare2026;
      }
    }
    return (deductedAmount?.round() ?? 4).clamp(2, 40);
  }

  (String, String)? suggestRouteForPending(PendingAutoRide pending) {
    if (pending.isComplete) return (pending.originName!, pending.destName!);
    if (!_state.preferences.personalized) return null;
    final amt = pending.deductedAmount;
    final candidates = <(String, String)>[
      for (final r in CommuteMentalModel.eligibleRides(_state, network, pending.cityId, pending.timestamp)) (r.originName, r.destName),
      if (pending.cityId == 'SH') ...[
        for (final p in _state.savedProfiles)
          if (p.updatedAt < pending.timestamp && p.passInputMode == PassInputMode.station) (p.passOriginName, p.passDestName),
      ],
    ];
    candidates.removeWhere(
      (p) =>
          p.$1 == p.$2 ||
          (pending.originName != null && p.$1 != pending.originName) ||
          (pending.destName != null && p.$2 != pending.destName),
    );
    if (amt != null && pending.cityId == 'SH') {
      for (final (o, d) in candidates) {
        if (!canPriceRide('SH', o, d, null)) continue;
        final fare = _canonicalMetroFare(pending.cityId, o, d, null);
        if ((fare - amt).abs() <= 0.05 || (fare - 1.0 - amt).abs() <= 0.05 || (fare * 0.9 - amt).abs() <= 0.15) {
          return (o, d);
        }
      }
    }
    return candidates.isNotEmpty ? candidates.first : null;
  }

  PassRideRecord? confirmPendingAutoRide(String id, {String? originOverride, String? destOverride, PassRideRecord? edited}) {
    final target = _state.pendingAutoRides.where((p) => p.id == id).firstOrNull;
    if (target == null) return null;
    final origin = edited?.originName ?? originOverride ?? target.originName;
    final dest = edited?.destName ?? destOverride ?? target.destName;
    if (origin == null || dest == null || origin.isEmpty || dest.isEmpty || origin == dest) return null;

    if (edited == null && !canPriceRide(target.cityId, origin, dest, target.deductedAmount)) return null;
    final recordId = newId();
    final baseFare = edited?.singleFare ?? _canonicalMetroFare(target.cityId, origin, dest, target.deductedAmount);
    var next = _state.copyWith(pendingAutoRides: _state.pendingAutoRides.where((p) => p.id != id).toList());
    next = engine.addRideRecord(
      next,
      recordId: recordId,
      cityId: target.cityId,
      originName: origin,
      destName: dest,
      singleFare: baseFare,
      hasBusBefore: edited?.hasBusBefore ?? target.hasBusBefore,
      hasBusAfter: edited?.hasBusAfter ?? target.hasBusAfter,
      busFare: target.busFare,
      dateMillis: edited?.date ?? target.timestamp,
      actualLineNames: edited?.actualLineNames ?? const [],
      viaStationNames: edited?.viaStationNames ?? const [],
    );
    _commitDirect(_withLongTermMemory(next));
    return next.rideLogs.firstWhere((r) => r.id == recordId);
  }

  // Capture only the transaction delta. A later ride or a prior manual check-in must survive undo.
  VoidCallback undoRegistration(MetroPersistedData before, {PendingAutoRide? restore}) {
    final oldIds = before.rideLogs.map((r) => r.id).toSet();
    final added = _state.rideLogs.where((r) => !oldIds.contains(r.id)).toSet();
    final lit = _state.checkedInSegments.toSet()..removeAll(before.checkedInSegments);
    return () => _commit((d) {
      if (added.any((r) => !d.rideLogs.contains(r))) return d;
      final kept = d.rideLogs.where((r) => !added.contains(r)).toList();
      if (lit.isNotEmpty) {
        for (final r in kept) {
          if (!oldIds.contains(r.id)) lit.removeAll(engine.rideSegmentKeys(r));
        }
      }
      return _withLongTermMemory(
        d.copyWith(
          rideLogs: kept,
          checkedInSegments: d.checkedInSegments.where((k) => !lit.contains(k)).toList(),
          pendingAutoRides: restore == null || d.pendingAutoRides.any((p) => p.id == restore.id)
              ? d.pendingAutoRides
              : [restore, ...d.pendingAutoRides],
        ),
      );
    });
  }

  void dismissPendingAutoRide(String id) =>
      _commit((d) => d.copyWith(pendingAutoRides: d.pendingAutoRides.where((p) => p.id != id).toList()));

  void clearPendingAutoRides() => _commit((d) => d.copyWith(pendingAutoRides: const []));

  // MARK: - 快速票价

  void setCalcOrigin(String name) => _setRoute(name, _state.calcDestName, 0, suggestible: false);
  void setCalcDest(String name) => setCalcRoute(_state.calcOriginName, name);

  void setCalcRoute(String origin, String dest, [int offset = 0]) => _setRoute(origin, dest, offset, suggestible: true);
  void _setRoute(String origin, String dest, int offset, {required bool suggestible}) {
    final value = offset.clamp(-5, 5);
    final entry = RecentFareQuery(
      originName: origin,
      destName: dest,
      fareOffset: value,
      suggestible: suggestible && _state.preferences.personalized,
    );
    // Preserve editable history, but suppress a destination immediately
    // replaced for the same origin. A correction is not a negative label.
    final previous = _state.recentQueries.firstOrNull;
    final correction =
        previous != null &&
        previous.originName == origin &&
        previous.destName != dest &&
        entry.queriedAt >= previous.queriedAt &&
        entry.queriedAt - previous.queriedAt < 3000;
    _commit(
      (d) => d.copyWith(
        calcOriginName: origin,
        calcDestName: dest,
        calcFareOffset: value,
        recentQueries: origin == dest
            ? d.recentQueries
            : [
                entry,
                for (final q in d.recentQueries)
                  if (q.routeKey != entry.routeKey) correction && identical(q, previous) ? q.revised(eligible: false) : q,
              ].take(20).toList(),
      ),
    );
  }

  void swapCalcStations() => setCalcRoute(_state.calcDestName, _state.calcOriginName, _state.calcFareOffset);
  void adjustCalcFareOffset(int delta) {
    final d = _state;
    final offset = (d.calcFareOffset + delta).clamp(-5, 5);
    // Keep the editable fare in recent lookups even on the default pair.
    // Adjusting a price supplies no new evidence of the next destination.
    if (!d.recentQueries.any((q) => q.originName == d.calcOriginName && q.destName == d.calcDestName)) {
      _setRoute(d.calcOriginName, d.calcDestName, offset, suggestible: false);
      return;
    }
    _commit(
      (d) => d.copyWith(
        calcFareOffset: offset,
        recentQueries: [
          for (final q in d.recentQueries)
            if (q.originName == d.calcOriginName && q.destName == d.calcDestName) q.revised(offset: offset) else q,
        ],
      ),
    );
  }

  void resetCalcFareOffset() => adjustCalcFareOffset(-_state.calcFareOffset);

  void applyCalcRouteToPassPlanner() => _commit(
    (d) => d.copyWith(
      passInputMode: PassInputMode.station,
      passOriginName: d.calcOriginName,
      passDestName: d.calcDestName,
      passFareOffset: d.calcFareOffset,
    ),
  );

  void togglePin(String origin, String dest, [int offset = 0]) {
    final route = RecentFareQuery(originName: origin, destName: dest, fareOffset: offset);
    _commit((d) {
      final remaining = d.pinnedRoutes.where((q) => q.routeKey != route.routeKey).toList();
      if (remaining.length == d.pinnedRoutes.length &&
          origin != dest &&
          network.stationID(origin) != null &&
          network.stationID(dest) != null) {
        remaining.insert(0, route);
      }
      return d.copyWith(pinnedRoutes: remaining);
    });
  }

  void clearRecentQueries() {
    clearSession();
    _commit((d) => d.copyWith(recentQueries: const []));
  }

  // MARK: - 次卡精算设置、方案与快照

  void setPassInputMode(PassInputMode m) => _commit((d) => d.copyWith(passInputMode: m));
  void setPassOrigin(String n) => _commit((d) => d.copyWith(passOriginName: n));
  void setPassDest(String n) => _commit((d) => d.copyWith(passDestName: n));
  void swapPassStations() => _commit((d) => d.copyWith(passOriginName: d.passDestName, passDestName: d.passOriginName));
  void adjustPassFareOffset(int delta) => _commit((d) => d.copyWith(passFareOffset: (d.passFareOffset + delta).clamp(-5, 5)));
  void setManualFare(double f) => _commit((d) => d.copyWith(manualFare: f.clamp(3.0, 20.0)));
  void setMonthlyRides(int r) => _commit((d) => d.copyWith(monthlyRides: r.clamp(1, 150)));
  void setOverflowStrategy(OverflowStrategy s) => _commit((d) => d.copyWith(overflowStrategy: s));
  void setBusMode(BusTransferMode m) => _commit((d) => d.copyWith(busMode: m));
  void setBusPerTrip(double v) => _commit((d) => d.copyWith(busPerTrip: v.clamp(0.0, 2.0)));
  void setBusMonthlyCount(int c) => _commit((d) => d.copyWith(busMonthlyCount: c.clamp(0, 200)));
  void setBusFare(double f) => _commit((d) => d.copyWith(busFare: f.clamp(1.0, 4.0)));

  SavedCommuteProfile saveCurrentProfile(String rawName) {
    final d = _state;
    final name = rawName.trim().isEmpty ? engine.passRouteTitle(d) : rawName.trim();
    final p = SavedCommuteProfile(
      name: name,
      passInputMode: d.passInputMode,
      passOriginName: d.passOriginName,
      passDestName: d.passDestName,
      passFareOffset: d.passFareOffset,
      manualFare: d.manualFare,
      monthlyRides: d.monthlyRides,
      overflowStrategy: d.overflowStrategy,
      busMode: d.busMode,
      busPerTrip: d.busPerTrip,
      busMonthlyCount: d.busMonthlyCount,
      busFare: d.busFare,
    );
    _commit((d) => d.copyWith(savedProfiles: [p, ...d.savedProfiles.where((x) => x.name != name)].take(24).toList()));
    return p;
  }

  void applyProfile(SavedCommuteProfile p) => _commit(
    (d) => d.copyWith(
      passInputMode: p.passInputMode,
      passOriginName: p.passOriginName,
      passDestName: p.passDestName,
      passFareOffset: p.passFareOffset.clamp(-5, 5),
      manualFare: p.manualFare.clamp(3.0, 20.0),
      monthlyRides: p.monthlyRides.clamp(1, 150),
      overflowStrategy: p.overflowStrategy,
      busMode: p.busMode,
      busPerTrip: p.busPerTrip,
      busMonthlyCount: p.busMonthlyCount.clamp(0, 200),
      busFare: p.busFare.clamp(1.0, 4.0),
    ),
  );

  void deleteProfile(String id) => _commit((d) => d.copyWith(savedProfiles: d.savedProfiles.where((p) => p.id != id).toList()));

  void restoreProfile(SavedCommuteProfile p) =>
      _commit((d) => d.copyWith(savedProfiles: [p, ...d.savedProfiles.where((x) => x.id != p.id)].take(24).toList()));

  MonthlyPassSnapshot recordCurrentPassSnapshot([String note = '']) {
    final d = _state;
    final ev = engine.evaluate(d);
    final now = DateTime.now();
    final snap = MonthlyPassSnapshot(
      title: note.trim().isEmpty ? '${now.year}年${now.month}月 通勤测算' : note.trim(),
      routeSummary: engine.passRouteTitle(d),
      baseFare: engine.passEffectiveFare(d),
      monthlyRides: d.monthlyRides,
      busSummary: engine.busModeSummary(d),
      bestPlanTitle: ev.bestPlan.shortTitle,
      bestCost: ev.bestPlan.total,
      regularCost: ev.regularPlan.total,
      savings: ev.savingsVsRegular,
    );
    _commit((d) => d.copyWith(passSnapshots: [snap, ...d.passSnapshots].take(36).toList()));
    return snap;
  }

  void deletePassSnapshot(String id) => _commit((d) => d.copyWith(passSnapshots: d.passSnapshots.where((s) => s.id != id).toList()));

  void restorePassSnapshot(MonthlyPassSnapshot s) =>
      _commit((d) => d.copyWith(passSnapshots: [s, ...d.passSnapshots.where((x) => x.id != s.id)].take(36).toList()));

  // MARK: - 已购次卡与乘车登记

  void updatePurchasedPass({
    required int totalRides,
    required double price,
    required int activationDateMillis,
    int validDays = 30,
    bool resetRideLogs = false,
    bool archivePreviousFirst = false,
  }) {
    _commit((d) {
      var w = d;
      if (archivePreviousFirst && w.purchasedPass.isRegistered) {
        w = engine.archiveCurrentPass(w, resetForNewPass: false).$1;
      }
      return w.copyWith(
        purchasedPass: PurchasedMetroPass(
          isRegistered: true,
          totalRides: totalRides.clamp(1, 300),
          price: price < 0 ? 0 : price,
          activationDate: activationDateMillis,
          validDays: validDays.clamp(1, 365),
        ),
        rideLogs: resetRideLogs ? w.rideLogs.where((r) => !engine.belongsToPass(r, d.purchasedPass)).toList() : w.rideLogs,
        currentPassCheckedSegments: resetRideLogs ? const [] : w.currentPassCheckedSegments,
      );
    });
  }

  void resetPurchasedPass() => _commit(
    (d) => d.copyWith(
      purchasedPass: PurchasedMetroPass(),
      rideLogs: d.rideLogs.where((r) => !engine.belongsToPass(r, d.purchasedPass)).toList(),
      currentPassCheckedSegments: const [],
    ),
  );

  MetroPersistedData _withLongTermMemory(MetroPersistedData d) =>
      d.copyWith(longTermMemory: CommuteMentalModel.distillLongTermMemory(d, network));

  void addRideRecord({
    required String originName,
    required String destName,
    required int singleFare,
    required bool hasBusBefore,
    required bool hasBusAfter,
    required double busFare,
    int? dateMillis,
    bool roundTrip = false,
    List<String> actualLineNames = const [],
    List<String> viaStationNames = const [],
  }) => _commit(
    (d) => _withLongTermMemory(
      engine.addRideRecord(
        d,
        originName: originName,
        destName: destName,
        singleFare: singleFare,
        hasBusBefore: hasBusBefore,
        hasBusAfter: hasBusAfter,
        busFare: busFare,
        dateMillis: dateMillis,
        roundTrip: roundTrip,
        actualLineNames: actualLineNames,
        viaStationNames: viaStationNames,
      ),
    ),
  );

  PassRideRecord quickRepeatRide(PassRideRecord source, {required bool reverse}) {
    final (updated, created) = engine.quickRepeatRide(_state, source, reverse: reverse);
    _commitDirect(_withLongTermMemory(updated));
    return created;
  }

  void updateRideRecord(PassRideRecord r) => _commit((d) => _withLongTermMemory(engine.updateRideRecord(d, r)));
  void deleteRideRecord(String id) =>
      _commit((d) => _withLongTermMemory(d.copyWith(rideLogs: d.rideLogs.where((r) => r.id != id).toList())));
  void restoreRideRecord(PassRideRecord r) => _commit((d) {
    final list = [r, ...d.rideLogs.where((x) => x.id != r.id)]..sort((a, b) => b.date.compareTo(a.date));
    return _withLongTermMemory(d.copyWith(rideLogs: list));
  });
  void clearRideLogs() => _commit((d) => d.copyWith(rideLogs: multiCity ? const [] : d.rideLogs.where((r) => r.cityId != 'SH').toList()));

  // MARK: - 到期留存卡

  ArchivedMetroPass? archiveCurrentPass({String? customTitle, String note = '', bool resetForNewPass = true}) {
    final (updated, archived) = engine.archiveCurrentPass(_state, customTitle: customTitle, note: note, resetForNewPass: resetForNewPass);
    if (archived != null) _commitDirect(_withLongTermMemory(updated));
    return archived;
  }

  void updateArchivedPass(String id, String title, String note) => _commit(
    (d) => d.copyWith(
      archivedPasses: d.archivedPasses
          .map((p) => p.id != id ? p : p.copyWith(title: title.trim().isEmpty ? p.title : title.trim(), note: note.trim()))
          .toList(),
    ),
  );

  void deleteArchivedPass(String id) => _commit((d) => d.copyWith(archivedPasses: d.archivedPasses.where((p) => p.id != id).toList()));

  // MARK: - 全路网打卡

  void setSegmentCheckIns(Iterable<String> keys, bool checked) {
    final valid = keys.where(fullMap.segmentByKey.containsKey);
    final next = {..._state.checkedInSegments};
    checked ? next.addAll(valid) : next.removeAll(valid);
    _commit((d) => d.copyWith(checkedInSegments: next.toList()..sort()));
  }

  void toggleSegmentCheckIn(String key) {
    if (!fullMap.segmentByKey.containsKey(key)) return;
    _commit((d) {
      final next = {...d.checkedInSegments};
      if (!next.remove(key)) next.add(key);
      return d.copyWith(checkedInSegments: next.toList()..sort());
    });
  }

  (bool, int) toggleLineRangeCheckIn(int lineID, int from, int to) {
    final segs = fullMap.linePathSegments(lineID, from, to);
    if (segs.isEmpty) return (false, 0);
    final keys = segs.map((s) => s.key).toList();
    final active = _state.checkedInSegments.toSet();
    final shouldCheck = !keys.every(active.contains);
    _commit((d) {
      final next = {...d.checkedInSegments};
      shouldCheck ? next.addAll(keys) : next.removeAll(keys);
      return d.copyWith(checkedInSegments: next.toList()..sort());
    });
    return (shouldCheck, keys.length);
  }

  void setEntireLineCheckIn(int lineID, bool checked) {
    final keys = fullMap.segments(lineID).map((s) => s.key).toList();
    if (keys.isEmpty) return;
    _commit((d) {
      final next = {...d.checkedInSegments};
      checked ? next.addAll(keys) : next.removeAll(keys);
      return d.copyWith(checkedInSegments: next.toList()..sort());
    });
  }

  bool isStationCheckedIn(String stationName) => _state.checkedInStations.contains(stationName);

  void toggleStationCheckIn(String stationName) {
    final clean = stationName.trim();
    if (fullMap.stationID(clean) == null) return;
    _commit((d) {
      final next = {...d.checkedInStations};
      if (!next.remove(clean)) next.add(clean);
      return d.copyWith(checkedInStations: next.toList()..sort());
    });
  }

  void setStationCheckIns(Iterable<String> stationNames, bool checked) {
    final valid = stationNames.map((e) => e.trim()).where((n) => fullMap.stationID(n) != null);
    final next = {..._state.checkedInStations};
    checked ? next.addAll(valid) : next.removeAll(valid);
    _commit((d) => d.copyWith(checkedInStations: next.toList()..sort()));
  }

  void clearAllMapCheckIns() => _commit((d) => d.copyWith(checkedInSegments: const [], checkedInStations: const []));

  int syncAllPassRidesToFullMap() {
    final (updated, added) = engine.syncAllPassRidesToFullMap(_state);
    if (added > 0) _commitDirect(updated);
    return added;
  }

  // MARK: - 车号打卡

  TrainCheckInRecord? trainCheckIn(String number, {String cityId = 'SH'}) {
    final clean = number.trim().toUpperCase();
    for (final r in _state.trainCheckIns) {
      if (r.cityId == cityId && r.trainNumber.toUpperCase() == clean) return r;
    }
    return null;
  }

  TrainCheckInRecord checkInTrain(String number, String modelCode, String lineName, {String cityId = 'SH'}) {
    final clean = number.trim().toUpperCase();
    final existing = trainCheckIn(clean, cityId: cityId);
    if (existing != null) return existing;
    final rec = TrainCheckInRecord(cityId: cityId, trainNumber: clean, modelCode: modelCode, lineName: lineName);
    _commit((d) => d.copyWith(trainCheckIns: engine.sortTrainCheckIns([...d.trainCheckIns, rec])));
    return rec;
  }

  void updateTrainNote(String number, String note, {String cityId = 'SH'}) {
    final clean = number.trim().toUpperCase();
    _commit(
      (d) => d.copyWith(
        trainCheckIns: d.trainCheckIns
            .map((r) => r.cityId == cityId && r.trainNumber.toUpperCase() == clean ? r.copyWith(note: note.trim()) : r)
            .toList(),
      ),
    );
  }

  void incrementTrainRideCount(String number, [int delta = 1, String cityId = 'SH']) {
    final clean = number.trim().toUpperCase();
    _commit(
      (d) => d.copyWith(
        trainCheckIns: d.trainCheckIns
            .map(
              (r) => r.cityId == cityId && r.trainNumber.toUpperCase() == clean
                  ? r.copyWith(rideCount: (r.rideCount + delta).clamp(1, 999), lastRiddenAt: nowMillis())
                  : r,
            )
            .toList(),
      ),
    );
  }

  void removeTrainCheckIn(String number, {String cityId = 'SH'}) {
    final clean = number.trim().toUpperCase();
    _commit(
      (d) => d.copyWith(trainCheckIns: d.trainCheckIns.where((r) => r.cityId != cityId || r.trainNumber.toUpperCase() != clean).toList()),
    );
  }

  // MARK: - 备份与模型优化数据集导出

  (String, MetroBackupSummary) encodeBackup() => engine.encodeBackup(_state);
  (MetroBackup, MetroBackupSummary) inspectBackup(String raw) => engine.decodeBackup(raw);

  /// 导出纯脱敏的行程序列 JSON（Schema: `amie_trip_dataset_v1`），不含金额、备注、次卡、通知原文或设备标识，
  /// 供用户自愿发给开发者用于 AMIE 离线模型优化与真实分布评测。
  ({String json, int tripCount, int shanghaiTripCount, int uniqueStations, String suggestedFileName}) encodeModelTrainingDataset({
    bool includeArchivedPasses = true,
    bool anonymizeDates = false,
  }) {
    final seen = <String>{};
    final all = <PassRideRecord>[];
    void collect(Iterable<PassRideRecord> list) {
      for (final r in list) {
        if (r.originName.trim().isEmpty || r.destName.trim().isEmpty || r.originName == r.destName) continue;
        final dedupKey = '${r.cityId}|${r.date}|${r.originName}|${r.destName}';
        if (seen.add(dedupKey)) all.add(r);
      }
    }

    collect(_state.rideLogs);
    if (includeArchivedPasses) {
      for (final p in _state.archivedPasses) {
        collect(p.rideLogs);
      }
    }
    all.sort((a, b) => a.date.compareTo(b.date));

    // 若开启日期匿名化，按整周平移（对齐到 2026-01-05 周一），严格保留星期、时刻、间隔与停留时长特征。
    var shiftMs = 0;
    if (anonymizeDates && all.isNotEmpty) {
      final firstClock = shanghaiClock(all.first.date);
      final firstMondayUtc = DateTime.utc(
        firstClock.year,
        firstClock.month,
        firstClock.day,
      ).subtract(Duration(days: firstClock.weekday - 1));
      final anchorMondayUtc = DateTime.utc(2026, 1, 5);
      shiftMs = anchorMondayUtc.difference(firstMondayUtc).inMilliseconds;
    }

    final stations = <String>{};
    var shCount = 0;
    final rows = <Map<String, Object?>>[];
    int? prevTime;
    for (final r in all) {
      final tMs = r.date + shiftMs;
      final dt = shanghaiClock(tMs);
      final isSh = r.cityId == 'SH';
      if (isSh) shCount++;
      stations
        ..add(r.originName)
        ..add(r.destName);
      final dwellMin = prevTime == null ? null : ((tMs - prevTime) / 60000.0).round();
      prevTime = tMs;
      rows.add({
        't': tMs,
        'cityId': r.cityId,
        'from': r.originName,
        'to': r.destName,
        if (isSh) 'fromId': network.stationID(r.originName),
        if (isSh) 'toId': network.stationID(r.destName),
        'weekday': dt.weekday,
        'workday': workingDay(dt),
        'hour': dt.hour,
        'minute': dt.minute,
        if (r.actualLineNames.isNotEmpty) 'lines': r.actualLineNames,
        if (r.viaStationNames.isNotEmpty) 'via': r.viaStationNames,
        if (dwellMin != null && dwellMin >= 0 && dwellMin <= 43200) 'gapMin': dwellMin,
      });
    }

    final amie = amieRanker;
    final nowDt = shanghaiClock(nowMillis());
    final ymd = '${nowDt.year}${nowDt.month.toString().padLeft(2, '0')}${nowDt.day.toString().padLeft(2, '0')}';
    final payload = <String, Object?>{
      'schema': 'amie_trip_dataset_v1',
      'appVersion': '2.8.1',
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'privacy': {
        'anonymizedDates': anonymizeDates,
        'includesArchivedPasses': includeArchivedPasses,
        'containsPii': false,
        'excludedFields': const ['fare', 'notes', 'passInfo', 'deviceId', 'gps', 'rawNotifications'],
      },
      'summary': {
        'tripCount': rows.length,
        'shanghaiTripCount': shCount,
        'uniqueStations': stations.length,
        'checkedSegmentCount': _state.checkedInSegments.length,
        'checkedStationCount': _state.checkedInStations.length,
      },
      if (amie != null)
        'localModelReplay': {
          'modelName': amie.neural.weights.modelName,
          'modelSha256Prefix': amie.neural.weights.blobSha256.substring(0, 12),
          'historySize': amie.historySize,
          'bayesUpdates': amie.bayes.bayesUpdates,
          'driftEvents': amie.bayes.driftEvents,
          'destHitRate': amie.amieEndVsRule.samples == 0
              ? null
              : double.parse((amie.amieEndVsRule.learnedFirst / amie.amieEndVsRule.samples).toStringAsFixed(4)),
          'ruleHitRate': amie.amieEndVsRule.samples == 0
              ? null
              : double.parse((amie.amieEndVsRule.ruleFirst / amie.amieEndVsRule.samples).toStringAsFixed(4)),
        },
      'trips': rows,
    };

    return (
      json: const JsonEncoder.withIndent('  ').convert(payload),
      tripCount: rows.length,
      shanghaiTripCount: shCount,
      uniqueStations: stations.length,
      suggestedFileName: 'amie_trips_$ymd.json',
    );
  }

  void restoreBackup(MetroBackup backup) {
    clearSession();
    loadError = null;
    final old = _state.preferences;
    final data = engine.normalizeLoadedData(backup.data);
    // Restoring an older device must not silently undo a local opt-out.
    _commitDirect(
      data.copyWith(
        preferences: data.preferences.copyWith(
          multiCity: old.multiCity,
          personalized: old.personalized && data.preferences.personalized,
          neuralRanking: old.neuralRanking && data.preferences.neuralRanking,
          learnAfter: old.learnAfter > data.preferences.learnAfter ? old.learnAfter : data.preferences.learnAfter,
        ),
      ),
      ignoreLoadError: true,
    );
    _syncNativeAutoRecordConfig();
  }

  /// 清空全部业务数据（次卡、乘车记录、留存卡、路网与车辆打卡、常用方案与快照），保留当前外观偏好。
  void clearAllData() {
    clearSession();
    telemetry.clear();
    loadError = null;
    _commitDirect(MetroPersistedData(preferences: _state.preferences), ignoreLoadError: true);
  }

  // MARK: - 持久化

  void reloadFromDisk() {
    final f = _file;
    if (f == null || !f.existsSync()) {
      loadError = null;
      return;
    }
    try {
      final raw = f.readAsStringSync();
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) throw const FormatException('Expected a ledger');
      _lastBatch = decoded['_captureReceipt'] as String?;
      _state = engine.normalizeLoadedData(MetroPersistedData.fromJson(decoded));
      _invalidateLearning();
      storageFileSizeBytes = utf8.encode(raw).length;
      loadError = null;
    } catch (_) {
      loadError = '本机存储文件暂时无法读取，请尝试从备份恢复。';
    }
    notifyListeners();
  }

  void _commit(MetroPersistedData Function(MetroPersistedData) transform) => _commitDirect(transform(_state));

  void _commitDirect(MetroPersistedData next, {bool ignoreLoadError = false}) {
    final p = next.preferences, old = _state.preferences;
    final rebuild =
        !identical(next.rideLogs, _state.rideLogs) ||
        p.neuralRanking != old.neuralRanking ||
        p.personalized != old.personalized ||
        p.learnAfter != old.learnAfter;
    final append = next.rideLogs.length > _state.rideLogs.length && p.learnAfter == old.learnAfter && !ignoreLoadError;
    if (rebuild ||
        next.savedPlaces != _state.savedPlaces ||
        next.pinnedRoutes != _state.pinnedRoutes ||
        next.savedProfiles != _state.savedProfiles ||
        next.recentQueries != _state.recentQueries) {
      suggestionRevision++;
    }
    final correction =
        rebuild &&
        !ignoreLoadError &&
        p.learnAfter == old.learnAfter &&
        p.personalized == old.personalized &&
        p.neuralRanking == old.neuralRanking &&
        next.rideLogs.length == _state.rideLogs.length &&
        !identical(next.rideLogs, _state.rideLogs);
    if (rebuild && !append) {
      telemetry.clear();
      if (_learningPaused && _amieWeights != null) {
        _amieRanker = AmieHybridRanker.create(
          weights: _amieWeights!,
          stationNames: _shStationNames,
          lineMasks: _shLineMaskList,
          lineMaskMap: _lineMasks,
          newestFirst: const [],
        );
      }
    }
    _state = next.copyWith(lastSavedAt: nowMillis());
    if (rebuild) _invalidateLearning(append: append, correction: correction);
    if (p.personalized != old.personalized || p.neuralRanking != old.neuralRanking || p.learnAfter != old.learnAfter) {
      clearSession();
    }
    notifyListeners();
    if (!ignoreLoadError && loadError != null) return;
    final f = _file;
    if (f == null) return;
    final encoded = jsonEncode({..._state.toJson(), if (_lastBatch != null) '_captureReceipt': _lastBatch});
    _writeChain = _writeChain.then((_) async {
      try {
        final tmp = File('${f.path}.tmp');
        await tmp.writeAsString(encoded, flush: true);
        await tmp.rename(f.path);
        storageFileSizeBytes = utf8.encode(encoded).length;
        if (saveFailed && !_disposed) {
          saveFailed = false;
          notifyListeners();
        }
      } catch (_) {
        // Never truncate the good copy when there is insufficient storage.
        if (!saveFailed && !_disposed) {
          saveFailed = true;
          notifyListeners();
        }
      }
    });
  }
}

/// 让任意子树拿到控制器并在变化时重建。
class ToolboxScope extends InheritedNotifier<ToolboxController> {
  const ToolboxScope({super.key, required this.controller, required super.child, bool active = true})
    : super(notifier: active ? controller : null);

  final ToolboxController controller;

  static ToolboxController of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<ToolboxScope>()!.controller;

  static ToolboxController read(BuildContext context) =>
      (context.getElementForInheritedWidgetOfExactType<ToolboxScope>()!.widget as ToolboxScope).controller;
}
