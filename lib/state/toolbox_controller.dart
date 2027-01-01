// 应用状态中枢：对应旧版 ToolboxViewModel。所有业务变更都经由 CommuteEngine 的纯函数完成，
// 本类只负责持有状态、原子化落盘（tmp + rename）与通知界面刷新。

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import '../data/auto_record/transit_notification_parser.dart';
import '../data/engine/commute_engine.dart';
import '../data/engine/commute_mental_model.dart';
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
    this.addedPending = 0,
    this.busTransferLinked = 0,
    this.entryDetected = false,
    this.locationInferredCount = 0,
  });

  final List<PassRideRecord> autoLogged;
  final int addedPending;
  final int busTransferLinked;
  final bool entryDetected;
  final int locationInferredCount;

  bool get hasVisibleChange => autoLogged.isNotEmpty || addedPending > 0 || busTransferLinked > 0;
}

class NationalFootprintSummary {
  const NationalFootprintSummary({
    required this.visitedCityIds,
    required this.nonShanghaiRideCount,
    required this.rideCountByCity,
  });

  final List<String> visitedCityIds;
  final int nonShanghaiRideCount;
  final Map<String, int> rideCountByCity;
}

class ToolboxController extends ChangeNotifier {
  ToolboxController._(this.network, this.fullMap, this.cityAtlas, this._file)
    : engine = CommuteEngine(network, fullMap),
      transitParser = TransitNotificationParser(fullMap, cityAtlas);

  final MetroCompactNetwork network;
  final MetroFullMapNetwork fullMap;
  final CityStationAtlas cityAtlas;
  final CommuteEngine engine;
  final TransitNotificationParser transitParser;
  final File? _file;

  MetroPersistedData _state = MetroPersistedData();
  MetroPersistedData get state => _state;
  // 切换区间、记账等操作无需重新生成两套主题。
  late final appearance = ValueNotifier((_state.preferences.colorScheme, _state.preferences.relayPalette));

  @override
  void notifyListeners() {
    Haptic.enabled = _state.preferences.hapticEnabled;
    appearance.value = (_state.preferences.colorScheme, _state.preferences.relayPalette);
    super.notifyListeners();
  }

  @override
  void dispose() {
    appearance.dispose();
    super.dispose();
  }

  int? storageFileSizeBytes;
  String? loadError;

  /// GPS + IP 复合定位实时状态（内存态，不污染持久化备份，不阻塞启动）。
  CompositeLocationResult? liveLocation;
  bool _userEditedCalcRouteThisSession = false;
  bool _locating = false;
  bool get isLocating => _locating;

  /// 当前检测或活跃城市（优先实时定位城市，否则默认上海 SH）。
  String get detectedCityId => liveLocation?.city.id ?? _state.autoCaptureContext.lastLocCityId ?? 'SH';

  /// 当前最近上海车站（若在 25km 内定位到上海某站，优先用于默认出发站与就近提示）。
  String? get nearestShanghaiStation {
    final loc = liveLocation;
    if (loc != null && loc.city.id == 'SH' && loc.nearestStation != null) {
      return loc.nearestStation!.name;
    }
    if (_state.autoCaptureContext.lastLocCityId == 'SH') {
      return _state.autoCaptureContext.lastLocStation;
    }
    return null;
  }

  /// 刷新 GPS + IP 复合定位；若定位到上海某站且本会话用户尚未手动改过起止站，自动将票价页默认出发站切到最近站。
  Future<CompositeLocationResult?> refreshCompositeLocation({
    bool requestPermissionIfNeeded = false,
    bool allowIpFallback = true,
    bool autoApplyNearestOrigin = true,
  }) async {
    if (_locating) return liveLocation;
    _locating = true;
    notifyListeners();
    try {
      final res = await CompositeLocationService.resolve(
        cityAtlas,
        requestPermissionIfNeeded: requestPermissionIfNeeded,
        allowIpFallback: allowIpFallback,
      );
      if (res != null) {
        liveLocation = res;
        if (autoApplyNearestOrigin &&
            !_userEditedCalcRouteThisSession &&
            res.city.id == 'SH' &&
            res.nearestStation != null) {
          final nearName = res.nearestStation!.name;
          if (network.stationID(nearName) != null && _state.calcOriginName != nearName) {
            var nextDest = _state.calcDestName;
            if (nextDest == nearName) {
              final preds = predictDestinations(cityId: 'SH', origin: nearName, limit: 1);
              if (preds.isNotEmpty) nextDest = preds.first.stationName;
            }
            if (nextDest != nearName) {
              _state = _state.copyWith(calcOriginName: nearName, calcDestName: nextDest, calcFareOffset: 0);
            }
          }
        }
      }
      return res;
    } finally {
      _locating = false;
      notifyListeners();
    }
  }

  /// 出行心智模型预测此刻最可能的目的地（融合时段节律、10 小时返程、历史频率衰减、同线换乘枢纽与城市枢纽）。
  List<SmartDestination> predictDestinations({String? cityId, String? origin, DateTime? now, int limit = 6}) {
    final cid = cityId ?? 'SH';
    final orig = origin ?? (cid == 'SH' ? _state.calcOriginName : (liveLocation?.nearestStation?.name ?? ''));
    return CommuteMentalModel.predictDestinations(
      data: _state,
      network: network,
      fullMap: fullMap,
      atlas: cityAtlas,
      cityId: cid,
      currentOrigin: orig,
      now: now,
      limit: limit,
    );
  }

  Future<void> _writeChain = Future.value();

  static Future<ToolboxController> load() async {
    final compact = await rootBundle.loadString('assets/data/shmetro_compact.json');
    final full = await rootBundle.loadString('assets/data/shmetro_full_map.json');
    CityStationAtlas atlas;
    try {
      final rawAtlas = await rootBundle.loadString('assets/data/china_metro_stations.json');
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
    c._syncNativeAutoRecordConfig();
    return c;
  }

  /// 测试 / 预览用：不落盘。
  factory ToolboxController.inMemory(String compactJson, String fullJson, {String? atlasJson}) {
    MetroFleetDatabase.ensureIndexed();
    final atlas = atlasJson != null ? CityStationAtlas.fromJsonString(atlasJson) : CityStationAtlas.empty();
    return ToolboxController._(MetroCompactNetwork(compactJson), MetroFullMapNetwork(fullJson), atlas, null);
  }

  // MARK: - 派生计算

  MetroRouteResult? calcRoute() => engine.calcRoute(_state);
  int calcEffectiveFare() => engine.calcEffectiveFare(_state);
  MetroRouteResult? passRoute() => engine.passRoute(_state);
  double passEffectiveFare() => engine.passEffectiveFare(_state);
  CommuteEvaluationSummary evaluate({int? rides, double? fare}) => engine.evaluate(_state, rides: rides, fare: fare);
  PriceHikeComparison? priceHikeComparison() => engine.priceHikeComparison(_state);
  PurchasedPassUsageSummary purchasedPassSummary() => engine.purchasedPassSummary(_state);
  RideMilestoneSummary rideMilestoneSummary() => engine.rideMilestoneSummary(_state);
  MetroFootprintSummary footprintSummary() => engine.footprintSummary(_state.checkedInSegments.toSet());
  (List<String>, List<String>) currentPassFootprint() => engine.footprintFromRides(_state.rideLogs);

  // MARK: - 偏好

  void setColorScheme(AppColorSchemeMode m) => _commit((d) => d.copyWith(preferences: d.preferences.copyWith(colorScheme: m)));
  void setPalette(RelayAccentPalette p) => _commit((d) => d.copyWith(preferences: d.preferences.copyWith(relayPalette: p)));
  void setTrainLivery(TrainLiveryPreference l) => _commit((d) => d.copyWith(preferences: d.preferences.copyWith(trainLivery: l)));
  void setShowHomeTrivia(bool v) => _commit((d) => d.copyWith(preferences: d.preferences.copyWith(showHomeTrivia: v)));
  void setHapticEnabled(bool v) => _commit((d) => d.copyWith(preferences: d.preferences.copyWith(hapticEnabled: v)));
  void setAutoPopAfterRideLog(bool v) => _commit((d) => d.copyWith(preferences: d.preferences.copyWith(autoPopAfterRideLog: v)));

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
    _commit((d) => d.copyWith(preferences: d.preferences.copyWith(autoRecordEnabled: v)));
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

  Future<AutoRecordSyncResult> syncNativeAutoCaptures() async {
    final events = await AutoRecordBridge.drainCapturedQueue();
    if (events.isEmpty) return const AutoRecordSyncResult();
    return ingestAutoCaptureEvents(events);
  }

  AutoRecordSyncResult ingestAutoCaptureEvents(List<AutoCaptureRawEvent> events) {
    if (events.isEmpty) return const AutoRecordSyncResult();
    final ordered = [...events]..sort((a, b) => a.timestamp.compareTo(b.timestamp));

    var working = _state;
    var ctx = working.autoCaptureContext;
    final busEnabled = working.preferences.autoRecordBusTransfer;
    final autoMode = working.preferences.autoRecordMode == AutoRecordMode.auto;

    final autoLogged = <PassRideRecord>[];
    var addedPending = 0;
    var busTransferLinked = 0;
    var entryDetected = false;
    var locationInferredCount = 0;
    var dirty = false;

    const busWindowMs = 120 * 60 * 1000;
    const entryWindowMs = 4 * 60 * 60 * 1000;
    const dedupeWindowMs = 3 * 60 * 1000;
    const minTunnelTravelMs = 4 * 60 * 1000;
    const maxTunnelTravelMs = 95 * 60 * 1000;

    for (final raw in ordered) {
      final ev = transitParser.parse(raw);
      switch (ev.kind) {
        case ParsedTransitKind.ignored:
          continue;

        case ParsedTransitKind.locationPing:
          final station = ev.originName;
          if (station == null) continue;
          // 隧道失星复星启发式：上一站 4~95 分钟前且同城不同站、直线距离 >= 0.8 km、合理速度 10~115 km/h → 仅入待确认（标注「定位推测」）
          if (ctx.lastLocStation != null &&
              ctx.lastLocAt != null &&
              ctx.lastLocCityId == ev.cityId &&
              ctx.lastLocStation != station) {
            final dtMs = ev.timestamp - ctx.lastLocAt!;
            if (dtMs >= minTunnelTravelMs && dtMs <= maxTunnelTravelMs) {
              final distKm = cityAtlas.estimateDistanceKm(ev.cityId, ctx.lastLocStation!, station) ?? 0.0;
              final hours = dtMs / 3600000.0;
              final speedKmh = hours > 0 ? distKm / hours : 0.0;
              if (distKm >= 0.9 && speedKmh >= 10.0 && speedKmh <= 115.0) {
                final dup = working.rideLogs.any(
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
                  addedPending++;
                  locationInferredCount++;
                }
              }
            }
          }
          ctx = AutoCaptureContext(
            activeEntryCityId: ctx.activeEntryCityId,
            activeEntryStation: ctx.activeEntryStation,
            activeEntryAt: ctx.activeEntryAt,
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
              busTransferLinked++;
              dirty = true;
            }
          }
          ctx = AutoCaptureContext(
            activeEntryCityId: ctx.activeEntryCityId,
            activeEntryStation: ctx.activeEntryStation,
            activeEntryAt: ctx.activeEntryAt,
            lastBusTapAt: ev.timestamp,
            lastBusFare: busFare,
            lastLocCityId: ctx.lastLocCityId,
            lastLocStation: ctx.lastLocStation,
            lastLocAt: ctx.lastLocAt,
          );
          dirty = true;

        case ParsedTransitKind.metroEntry:
          ctx = AutoCaptureContext(
            activeEntryCityId: ev.cityId,
            activeEntryStation: ev.originName ?? ctx.activeEntryStation,
            activeEntryAt: ev.timestamp,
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
          var origin = ev.originName;
          final dest = ev.destName;
          if (origin == null &&
              ctx.activeEntryStation != null &&
              ctx.activeEntryAt != null &&
              (ctx.activeEntryCityId == null || ctx.activeEntryCityId == cityId) &&
              ev.timestamp >= ctx.activeEntryAt! &&
              (ev.timestamp - ctx.activeEntryAt!) <= entryWindowMs &&
              ctx.activeEntryStation != dest) {
            origin = ctx.activeEntryStation;
          }
          // 若进站通知没带站名但被动定位曾记录过上车前所在地铁站（95 分钟内），也可补出出发站（此时走待确认防误判）
          var usedPassiveOrigin = false;
          if (origin == null &&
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

          var hasBusBefore = false;
          var busFare = working.busFare;
          int? nextBusTapAt = ctx.lastBusTapAt;
          double? nextBusFare = ctx.lastBusFare;
          if (busEnabled && ctx.lastBusTapAt != null) {
            final refStart = (ctx.activeEntryAt != null &&
                    ev.timestamp >= ctx.activeEntryAt! &&
                    (ev.timestamp - ctx.activeEntryAt!) <= entryWindowMs)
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

          ctx = AutoCaptureContext(
            activeEntryCityId: null,
            activeEntryStation: null,
            activeEntryAt: null,
            lastBusTapAt: nextBusTapAt,
            lastBusFare: nextBusFare,
            lastLocCityId: dest != null ? cityId : ctx.lastLocCityId,
            lastLocStation: dest ?? ctx.lastLocStation,
            lastLocAt: dest != null ? ev.timestamp : ctx.lastLocAt,
          );

          final isComplete = origin != null && dest != null && origin != dest;

          if (isComplete) {
            final dupLog = working.rideLogs.any(
              (r) => r.cityId == cityId && r.originName == origin && r.destName == dest && (r.date - ev.timestamp).abs() <= dedupeWindowMs,
            );
            final dupPending = working.pendingAutoRides.any(
              (p) => p.cityId == cityId && p.originName == origin && p.destName == dest && (p.timestamp - ev.timestamp).abs() <= dedupeWindowMs,
            );
            if (dupLog || dupPending) {
              dirty = true;
              continue;
            }
          } else {
            final dupPartial = working.pendingAutoRides.any(
              (p) =>
                  p.cityId == cityId &&
                  p.originName == origin &&
                  p.destName == dest &&
                  p.deductedAmount == ev.deductedAmount &&
                  (p.timestamp - ev.timestamp).abs() <= dedupeWindowMs,
            );
            if (dupPartial) {
              dirty = true;
              continue;
            }
          }

          if (autoMode && isComplete && !usedPassiveOrigin) {
            final baseFare = _canonicalMetroFare(cityId, origin, dest, ev.deductedAmount);
            final beforeCount = working.rideLogs.length;
            working = engine.addRideRecord(
              working,
              cityId: cityId,
              originName: origin,
              destName: dest,
              singleFare: baseFare,
              hasBusBefore: hasBusBefore,
              hasBusAfter: false,
              busFare: busFare,
              dateMillis: ev.timestamp,
            );
            if (working.rideLogs.length > beforeCount) {
              autoLogged.add(working.rideLogs.first);
            }
            dirty = true;
          } else {
            final pending = PendingAutoRide(
              timestamp: ev.timestamp,
              cityId: cityId,
              originName: origin,
              destName: dest,
              deductedAmount: ev.deductedAmount,
              hasBusBefore: hasBusBefore,
              hasBusAfter: false,
              busFare: busFare,
              sourcePackage: ev.sourcePackage,
              rawSummary: ev.rawSummary,
              isLocationInferred: usedPassiveOrigin,
            );
            working = working.copyWith(pendingAutoRides: [pending, ...working.pendingAutoRides].take(20).toList());
            addedPending++;
            dirty = true;
          }
      }
    }

    if (dirty) {
      _commitDirect(working.copyWith(autoCaptureContext: ctx));
    }
    return AutoRecordSyncResult(
      autoLogged: autoLogged,
      addedPending: addedPending,
      busTransferLinked: busTransferLinked,
      entryDetected: entryDetected,
      locationInferredCount: locationInferredCount,
    );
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
    final amt = pending.deductedAmount;
    final candidates = <(String, String)>[
      for (final r in _state.rideLogs.where((x) => x.cityId == pending.cityId)) (r.originName, r.destName),
      if (pending.cityId == 'SH') ...[
        for (final q in _state.recentQueries) (q.originName, q.destName),
        for (final p in _state.savedProfiles)
          if (p.passInputMode == PassInputMode.station) (p.passOriginName, p.passDestName),
      ],
    ];
    if (amt != null) {
      for (final (o, d) in candidates) {
        if (o == d) continue;
        final fare = _canonicalMetroFare(pending.cityId, o, d, null);
        if ((fare - amt).abs() <= 0.05 || (fare - 1.0 - amt).abs() <= 0.05 || (fare * 0.9 - amt).abs() <= 0.15) {
          return (o, d);
        }
      }
    }
    return candidates.isNotEmpty ? candidates.first : null;
  }

  PassRideRecord? confirmPendingAutoRide(String id, {String? originOverride, String? destOverride}) {
    final target = _state.pendingAutoRides.where((p) => p.id == id).firstOrNull;
    if (target == null) return null;
    final origin = originOverride ?? target.originName;
    final dest = destOverride ?? target.destName;
    if (origin == null || dest == null || origin.isEmpty || dest.isEmpty || origin == dest) return null;

    final baseFare = _canonicalMetroFare(target.cityId, origin, dest, target.deductedAmount);
    var next = _state.copyWith(pendingAutoRides: _state.pendingAutoRides.where((p) => p.id != id).toList());
    next = engine.addRideRecord(
      next,
      cityId: target.cityId,
      originName: origin,
      destName: dest,
      singleFare: baseFare,
      hasBusBefore: target.hasBusBefore,
      hasBusAfter: target.hasBusAfter,
      busFare: target.busFare,
      dateMillis: target.timestamp,
    );
    _commitDirect(next);
    return next.rideLogs.firstOrNull;
  }

  void dismissPendingAutoRide(String id) =>
      _commit((d) => d.copyWith(pendingAutoRides: d.pendingAutoRides.where((p) => p.id != id).toList()));

  void clearPendingAutoRides() => _commit((d) => d.copyWith(pendingAutoRides: const []));

  // MARK: - 快速票价

  void setCalcOrigin(String name) => setCalcRoute(name, _state.calcDestName);
  void setCalcDest(String name) => setCalcRoute(_state.calcOriginName, name);

  void setCalcRoute(String origin, String dest, [int offset = 0]) {
    _userEditedCalcRouteThisSession = true;
    final value = offset.clamp(-5, 5);
    final entry = RecentFareQuery(originName: origin, destName: dest, fareOffset: value);
    _commit(
      (d) => d.copyWith(
        calcOriginName: origin,
        calcDestName: dest,
        calcFareOffset: value,
        recentQueries: origin == dest
            ? d.recentQueries
            : [entry, ...d.recentQueries.where((q) => q.routeKey != entry.routeKey)].take(20).toList(),
      ),
    );
  }

  void swapCalcStations() => setCalcRoute(_state.calcDestName, _state.calcOriginName, _state.calcFareOffset);
  void adjustCalcFareOffset(int delta) => setCalcRoute(_state.calcOriginName, _state.calcDestName, _state.calcFareOffset + delta);
  void resetCalcFareOffset() => setCalcRoute(_state.calcOriginName, _state.calcDestName);

  void applyCalcRouteToPassPlanner() => _commit(
    (d) => d.copyWith(
      passInputMode: PassInputMode.station,
      passOriginName: d.calcOriginName,
      passDestName: d.calcDestName,
      passFareOffset: d.calcFareOffset,
    ),
  );

  void clearRecentQueries() => _commit((d) => d.copyWith(recentQueries: const []));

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

  void restoreProfile(SavedCommuteProfile p) => _commit(
    (d) => d.copyWith(savedProfiles: [p, ...d.savedProfiles.where((x) => x.id != p.id)].take(24).toList()),
  );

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

  void restorePassSnapshot(MonthlyPassSnapshot s) => _commit(
    (d) => d.copyWith(passSnapshots: [s, ...d.passSnapshots.where((x) => x.id != s.id)].take(36).toList()),
  );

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
        rideLogs: resetRideLogs ? const [] : w.rideLogs,
        currentPassCheckedSegments: resetRideLogs ? const [] : w.currentPassCheckedSegments,
      );
    });
  }

  void resetPurchasedPass() =>
      _commit((d) => d.copyWith(purchasedPass: PurchasedMetroPass(), rideLogs: const [], currentPassCheckedSegments: const []));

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
    (d) => engine.addRideRecord(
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
  );

  PassRideRecord quickRepeatRide(PassRideRecord source, {required bool reverse}) {
    final (updated, created) = engine.quickRepeatRide(_state, source, reverse: reverse);
    _commitDirect(updated);
    return created;
  }

  void updateRideRecord(PassRideRecord r) => _commit((d) => engine.updateRideRecord(d, r));
  void deleteRideRecord(String id) => _commit((d) => d.copyWith(rideLogs: d.rideLogs.where((r) => r.id != id).toList()));
  void restoreRideRecord(PassRideRecord r) => _commit((d) {
    final list = [r, ...d.rideLogs.where((x) => x.id != r.id)]..sort((a, b) => b.date.compareTo(a.date));
    return d.copyWith(rideLogs: list);
  });
  void clearRideLogs() => _commit((d) => d.copyWith(rideLogs: const []));

  // MARK: - 到期留存卡

  ArchivedMetroPass? archiveCurrentPass({String? customTitle, String note = '', bool resetForNewPass = true}) {
    final (updated, archived) = engine.archiveCurrentPass(
      _state,
      customTitle: customTitle,
      note: note,
      resetForNewPass: resetForNewPass,
    );
    if (archived != null) _commitDirect(updated);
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

  void clearAllMapCheckIns() => _commit((d) => d.copyWith(checkedInSegments: const []));

  int syncAllPassRidesToFullMap() {
    final (updated, added) = engine.syncAllPassRidesToFullMap(_state);
    if (added > 0) _commitDirect(updated);
    return added;
  }

  // MARK: - 车号打卡

  TrainCheckInRecord? trainCheckIn(String number) {
    final clean = number.trim().toUpperCase();
    for (final r in _state.trainCheckIns) {
      if (r.trainNumber.toUpperCase() == clean) return r;
    }
    return null;
  }

  TrainCheckInRecord checkInTrain(String number, String modelCode, String lineName) {
    final clean = number.trim().toUpperCase();
    final existing = trainCheckIn(clean);
    if (existing != null) return existing;
    final rec = TrainCheckInRecord(trainNumber: clean, modelCode: modelCode, lineName: lineName);
    _commit((d) => d.copyWith(trainCheckIns: engine.sortTrainCheckIns([...d.trainCheckIns, rec])));
    return rec;
  }

  void updateTrainNote(String number, String note) {
    final clean = number.trim().toUpperCase();
    _commit(
      (d) => d.copyWith(
        trainCheckIns: d.trainCheckIns.map((r) => r.trainNumber.toUpperCase() == clean ? r.copyWith(note: note.trim()) : r).toList(),
      ),
    );
  }

  void incrementTrainRideCount(String number, [int delta = 1]) {
    final clean = number.trim().toUpperCase();
    _commit(
      (d) => d.copyWith(
        trainCheckIns: d.trainCheckIns
            .map(
              (r) => r.trainNumber.toUpperCase() == clean
                  ? r.copyWith(rideCount: (r.rideCount + delta).clamp(1, 999), lastRiddenAt: nowMillis())
                  : r,
            )
            .toList(),
      ),
    );
  }

  void removeTrainCheckIn(String number) {
    final clean = number.trim().toUpperCase();
    _commit((d) => d.copyWith(trainCheckIns: d.trainCheckIns.where((r) => r.trainNumber.toUpperCase() != clean).toList()));
  }

  // MARK: - 备份

  (String, MetroBackupSummary) encodeBackup() => engine.encodeBackup(_state);
  (MetroBackup, MetroBackupSummary) inspectBackup(String raw) => engine.decodeBackup(raw);

  void restoreBackup(MetroBackup backup) {
    loadError = null;
    _commitDirect(engine.normalizeLoadedData(backup.data), ignoreLoadError: true);
  }

  /// 清空全部业务数据（次卡、乘车记录、留存卡、路网与车辆打卡、常用方案与快照），保留当前外观偏好。
  void clearAllData() {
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
      _state = engine.normalizeLoadedData(MetroPersistedData.fromJson(jsonDecode(raw)));
      storageFileSizeBytes = utf8.encode(raw).length;
      loadError = null;
    } catch (_) {
      loadError = '本机存储文件暂时无法读取，请尝试从备份恢复。';
    }
    notifyListeners();
  }

  void _commit(MetroPersistedData Function(MetroPersistedData) transform) => _commitDirect(transform(_state));

  void _commitDirect(MetroPersistedData next, {bool ignoreLoadError = false}) {
    _state = next.copyWith(lastSavedAt: nowMillis());
    notifyListeners();
    if (!ignoreLoadError && loadError != null) return;
    final f = _file;
    if (f == null) return;
    final encoded = jsonEncode(_state.toJson());
    _writeChain = _writeChain.then((_) async {
      try {
        final tmp = File('${f.path}.tmp');
        await tmp.writeAsString(encoded, flush: true);
        await tmp.rename(f.path);
        storageFileSizeBytes = utf8.encode(encoded).length;
      } catch (_) {
        try {
          await f.writeAsString(encoded, flush: true);
        } catch (_) {}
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
