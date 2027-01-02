// 出行心智模型引擎（100% 端侧离线）：
// 融合「当前位置 × 时段节律（早高峰/晚高峰/10小时返程意图）× 历史行程时间衰减频率 × 同线枢纽与城市核心枢纽冷启动」，
// 自动预测用户此刻最可能想前往的目的地，消除「人在滴水湖却默认人民广场、翻半天找站」的摩擦。

import 'dart:math' as math;

import '../models/models.dart';
import 'amie_hybrid_ranker.dart';
import 'local_destination_ranker.dart';
import 'neural_telemetry.dart';
import 'shanghai_station_semantics.dart';
import 'trip_transformer_v3_ranker.dart';
import '../network/city_station_atlas.dart';
import '../network/metro_network.dart';

class SmartDestination {
  const SmartDestination({
    required this.cityId,
    required this.stationName,
    required this.reasonTag,
    required this.score,
    this.estimatedFare,
  });

  final String cityId;
  final String stationName;
  final String reasonTag;
  final double score;
  final int? estimatedFare;
}

class CommuteMentalModel {
  const CommuteMentalModel._();

  static const _cityHubs = <String, List<String>>{
    'SH': ['人民广场', '世纪大道', '徐家汇', '陆家嘴', '虹桥火车站', '静安寺', '南京东路', '龙阳路', '上海火车站', '浦东1号2号航站楼'],
    'GY': ['喷水池', '林城西路', '贵阳北站', '北京路', '中山西路', '花果园', '延安西路', '观山湖公园'],
    'BJ': ['国贸', '西直门', '北京南站', '王府井', '东直门', '西单', '中关村', '三元桥'],
    'GZ': ['体育西路', '珠江新城', '广州南站', '公园前', '嘉禾望岗', '客村', '万胜围'],
    'SZ': ['车公庙', '福田', '深圳北', '老街', '世界之窗', '会展中心', '高新园'],
    'HZ': ['凤起路', '龙翔桥', '火车东站', '钱江路', '武林广场', '西湖文化广场', '市民中心'],
    'NJ': ['新街口', '南京南站', '鼓楼', '大行宫', '元通', '夫子庙'],
    'SU': ['东方之门', '苏州火车站', '乐桥', '广济南路', '星湖街', '时代广场'],
    'CD': ['天府广场', '春熙路', '火车南站', '孵化园', '骡马市', '中医大省医院'],
    'WH': ['江汉路', '光谷广场', '洪山广场', '中南路', '汉口火车站', '武昌火车站'],
    'CQ': ['较场口', '观音桥', '重庆北站南广场', '红旗河沟', '两路口', '沙坪坝'],
  };

  static List<PassRideRecord> eligibleRides(MetroPersistedData data, MetroCompactNetwork net, String city, int now) {
    if (!data.preferences.personalized) return const [];
    final result = <PassRideRecord>[];
    PassRideRecord? newer;
    for (final r in data.rideLogs) {
      if (r.date <= data.preferences.learnAfter) break;
      if (r.date >= now ||
          r.syntheticReturn ||
          r.cityId != city ||
          r.originName == r.destName ||
          (city == 'SH' && (net.stationID(r.originName) == null || net.stationID(r.destName) == null))) {
        continue;
      }
      // Reverse entries from old ledgers may predate syntheticReturn.
      if (newer != null && (newer.date - r.date != 60000 || newer.originName != r.destName || newer.destName != r.originName)) {
        result.add(newer);
        if (result.length == LocalDestinationRanker.maxHistory) {
          // Never leave half a simultaneous group at the window boundary.
          if (r.date == newer.date) result.removeWhere((x) => x.date == r.date);
          return result;
        }
      }
      newer = r;
    }
    if (newer != null) result.add(newer);
    return result;
  }

  static List<Trip> history(MetroPersistedData data, MetroCompactNetwork net, String city, int now) => [
    for (final r in eligibleRides(data, net, city, now)) (from: r.originName, to: r.destName, time: r.date),
  ];

  // Compare only routes the route engine can actually show. A via-less
  // single line may have been inferred by CommuteEngine, so abstain on it.
  static String? routeHint(MetroPersistedData data, MetroCompactNetwork net, MetroRouteResult shortest, MetroRouteResult fewer, int now) {
    if (!data.preferences.neuralRanking || fewer.transferCount >= shortest.transferCount) return null;
    final from = net.station(shortest.originID)!.name, to = net.station(shortest.destinationID)!.name;
    bool matches(PassRideRecord r, MetroRouteResult route) =>
        r.actualLineNames.length == route.segments.length &&
        r.viaStationNames.length == route.transferCount &&
        route.segments.indexed.every((e) => net.line(e.$2.lineID)?.name == r.actualLineNames[e.$1]) &&
        route.transferStationIDs.indexed.every((e) => net.station(e.$2)?.name == r.viaStationNames[e.$1]);
    final recent = eligibleRides(
      data,
      net,
      'SH',
      now,
    ).where((r) => r.originName == from && r.destName == to && r.viaStationNames.isNotEmpty).take(6).toList();
    if (recent.length < 3) return null;
    for (final (route, label) in [(shortest, '里程最短'), (fewer, '换乘最少')]) {
      final count = recent.where((r) => matches(r, route)).length;
      if (count * 4 >= recent.length * 3 && matches(recent.first, route)) {
        return '近 ${recent.length} 次有换乘记录的同向行程中，$count 次与「$label」一致';
      }
    }
    return null;
  }

  static int _slotBucket(int hour) => hour < 6 || hour >= 22
      ? 3
      : hour <= 10
      ? 0
      : hour <= 15
      ? 1
      : 2;

  /// 从全部历史行程（含归档留存卡，突破 96 笔滑动窗口）提炼紧凑持久化长期出行记忆。
  static LongTermMobilityMemory distillLongTermMemory(MetroPersistedData data, MetroCompactNetwork net, {int? nowMs}) {
    if (!data.preferences.personalized) return const LongTermMobilityMemory();
    final now = nowMs ?? nowMillis();
    final seen = <String>{};
    final all = <PassRideRecord>[];
    void collect(Iterable<PassRideRecord> list) {
      for (final r in list) {
        if (r.date > now || r.date <= data.preferences.learnAfter || r.syntheticReturn || r.cityId != 'SH') continue;
        if (r.originName == r.destName || net.stationID(r.originName) == null || net.stationID(r.destName) == null) continue;
        final k = '${r.date}|${r.originName}|${r.destName}';
        if (seen.add(k)) all.add(r);
      }
    }

    collect(data.rideLogs);
    for (final p in data.archivedPasses) {
      collect(p.rideLogs);
    }
    if (all.isEmpty) return const LongTermMobilityMemory();

    final od = <String, double>{};
    final slots = <String, Map<String, double>>{};
    final semKinds = <String, double>{};

    for (final r in all) {
      final ageDays = math.max(0.0, (now - r.date) / 86400000.0);
      // 长期记忆采用 270 天慢衰减半衰期，让跨月/跨留存卡的长期稳定习惯得以留存
      final w = math.exp(-ageDays / 270.0).clamp(0.15, 1.0);
      final odKey = '${r.originName}|${r.destName}';
      od[odKey] = (od[odKey] ?? 0.0) + w;

      final dt = shanghaiClock(r.date);
      final slotKey = '${workingDay(dt) ? 1 : 0}|${_slotBucket(dt.hour)}';
      final bucket = slots.putIfAbsent(slotKey, () => <String, double>{});
      bucket[r.destName] = (bucket[r.destName] ?? 0.0) + w;

      final info = ShanghaiStationSemantics.of(r.destName);
      if (info != null) {
        semKinds[info.primary.raw] = (semKinds[info.primary.raw] ?? 0.0) + w;
        if (info.secondary != null) {
          semKinds[info.secondary!.raw] = (semKinds[info.secondary!.raw] ?? 0.0) + 0.5 * w;
        }
      }
    }

    // 仅保留 Top-120 OD 与每时段 Top-12 目的地，控制持久化体积 < 4 KB
    final topOdEntries = od.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final trimmedOd = {for (final e in topOdEntries.take(120)) e.key: double.parse(e.value.toStringAsFixed(3))};
    final trimmedSlots = <String, Map<String, double>>{};
    for (final e in slots.entries) {
      final sorted = e.value.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
      trimmedSlots[e.key] = {for (final x in sorted.take(12)) x.key: double.parse(x.value.toStringAsFixed(3))};
    }
    final trimmedKinds = {for (final e in semKinds.entries) e.key: double.parse(e.value.toStringAsFixed(3))};

    return LongTermMobilityMemory(
      totalAbsorbedTrips: math.max(all.length, data.longTermMemory.totalAbsorbedTrips),
      odWeights: trimmedOd,
      slotDestWeights: trimmedSlots,
      semanticKindWeights: trimmedKinds,
      lastUpdatedAt: now,
    );
  }

  static List<SmartDestination> predictDestinations({
    required MetroPersistedData data,
    required MetroCompactNetwork network,
    required MetroFullMapNetwork fullMap,
    required CityStationAtlas atlas,
    required String cityId,
    required String currentOrigin,
    DateTime? now,
    int limit = 6,
    bool includeQueries = true,
    LocalDestinationRanker? ranker,
    TripTransformerV3Ranker? v3Ranker,
    AmieHybridRanker? amieRanker,
    bool captureTrace = false,
    void Function(PredictionObservation)? onV3Observation,
  }) {
    final current = now ?? DateTime.now();
    final nowMs = current.millisecondsSinceEpoch;
    final personal = data.preferences.personalized;
    final scores = <String, double>{};
    final tags = <String, String>{};
    final tagPriority = <String, int>{};

    void addScore(String dest, double delta, String tag, int prio) {
      if (dest.isEmpty || dest == currentOrigin) return;
      if (cityId == 'SH' ? network.stationID(dest) == null : atlas.station(cityId, dest) == null) return;
      scores[dest] = (scores[dest] ?? 0.0) + delta;
      if (prio > (tagPriority[dest] ?? -1)) {
        tagPriority[dest] = prio;
        tags[dest] = tag;
      }
    }

    final recent = history(data, network, cityId, nowMs);
    final ltMem = (data.longTermMemory.lastUpdatedAt ?? 0) > nowMs ? const LongTermMobilityMemory() : data.longTermMemory;
    Scores historic;
    if (cityId == 'SH' && amieRanker != null && data.preferences.personalized) {
      final out = amieRanker.predictWithObservation(
        recent,
        currentOrigin,
        nowMs,
        neuralEnabled: data.preferences.neuralRanking,
        captureTrace: captureTrace,
        longTermKindAffinity: ltMem.normalizedSemanticAffinity,
      );
      historic = out.scores;
      onV3Observation?.call(out.observation);
    } else if (cityId == 'SH' && v3Ranker != null && data.preferences.personalized && data.preferences.neuralRanking) {
      final out = v3Ranker.predictWithObservation(recent, currentOrigin, nowMs, neuralEnabled: true);
      historic = out.scores;
      onV3Observation?.call(out.observation);
    } else {
      historic = ranker?.rank(recent, currentOrigin, nowMs) ?? historyPolicy(recent, currentOrigin, nowMs);
    }
    for (final e in historic.entries) {
      // An exploratory slot is evidence of a possible destination, not a
      // second independent vote on top of the same line and hub priors.
      if (e.value.reason != '新站候选') addScore(e.key, e.value.score, e.value.reason, e.value.priority);
    }

    // 2.5) 用户常去地点先验（家 / 公司 / 学校 / 自定义）× 时段节律 + 持久化长期记忆（突破 96 笔滑动窗口）
    if (cityId == 'SH' && personal) {
      final dt = shanghaiClock(nowMs);
      final work = workingDay(dt);
      final minOfDay = dt.hour * 60 + dt.minute;
      final isMorning = work && minOfDay >= 390 && minOfDay <= 630; // 06:30–10:30
      final isEveningHome = (work && minOfDay >= 960 && minOfDay <= 1410) || (!work && minOfDay >= 1080 && minOfDay <= 1410);
      final isCold = recent.length < 12;

      final homeStation = data.savedPlaces.where((p) => p.kind == SavedPlaceKind.home).firstOrNull?.stationName;
      final workOrSchool = {
        for (final p in data.savedPlaces)
          if (p.kind == SavedPlaceKind.work || p.kind == SavedPlaceKind.school) p.stationName,
      };
      for (final p in data.savedPlaces) {
        if (p.stationName == currentOrigin) continue;
        if (p.kind == SavedPlaceKind.home) {
          final fromWork = workOrSchool.contains(currentOrigin);
          final w = isEveningHome ? (isCold ? 7.8 : 4.2) + (fromWork ? 2.0 : 0.0) : (isCold ? 3.2 : 1.6);
          addScore(p.stationName, w, isEveningHome ? '回家 · ${p.label}' : p.label, isEveningHome ? 91 : 76);
        } else if (p.kind == SavedPlaceKind.work || p.kind == SavedPlaceKind.school) {
          final fromHome = homeStation != null && currentOrigin == homeStation;
          final w = isMorning ? (isCold ? 7.8 : 4.0) + (fromHome ? 2.0 : 0.0) : (isCold ? 3.0 : 1.5);
          addScore(p.stationName, w, isMorning ? '去${p.label}' : p.label, isMorning ? 91 : 75);
        } else {
          addScore(p.stationName, isCold ? 2.8 : 1.4, p.label, 72);
        }
      }

      // 长期记忆（跨月 / 跨留存卡不遗忘）
      if (!ltMem.isEmpty) {
        final prefix = '$currentOrigin|';
        var odSum = 0.0;
        final odHits = <(String, double)>[];
        ltMem.odWeights.forEach((k, v) {
          if (k.startsWith(prefix)) {
            final dest = k.substring(prefix.length);
            odHits.add((dest, v));
            odSum += v;
          }
        });
        if (odSum > 0.5) {
          final scale = recent.length < 16 ? 2.8 : 1.35;
          for (final (dest, v) in odHits) {
            final frac = v / odSum;
            if (frac >= 0.08) addScore(dest, scale * frac * math.min(1.5, math.log(1.0 + v)), '长期记忆', 66);
          }
        }
        final slotKey = '${work ? 1 : 0}|${_slotBucket(dt.hour)}';
        final slotMap = ltMem.slotDestWeights[slotKey];
        if (slotMap != null && slotMap.isNotEmpty) {
          final sTot = slotMap.values.fold<double>(0.0, (a, b) => a + b);
          if (sTot > 1.0) {
            for (final e in slotMap.entries.take(4)) {
              final frac = e.value / sTot;
              if (frac >= 0.12) addScore(e.key, 1.15 * frac, '长期节律', 58);
            }
          }
        }
      }
    }

    // 3) 常用通勤方案与最近查询（仅上海）
    if (cityId == 'SH') {
      if (personal) {
        for (final q in data.pinnedRoutes) {
          if (q.queriedAt <= nowMs && q.originName == currentOrigin) addScore(q.destName, 8.5, '已固定', 95);
        }
        for (final p in data.savedProfiles) {
          if (p.updatedAt > nowMs) continue;
          if (p.passInputMode != PassInputMode.station) continue;
          if (p.passOriginName == currentOrigin) {
            addScore(p.passDestName, 4.5, '常用方案', 70);
          } else if (p.passDestName == currentOrigin) {
            addScore(p.passOriginName, 3.8, '常用方案返程', 68);
          }
        }
        for (var i = 0; includeQueries && i < data.recentQueries.length && i < 8; i++) {
          final q = data.recentQueries[i];
          if (!q.suggestible || q.queriedAt <= data.preferences.learnAfter || q.queriedAt >= nowMs) continue;
          final w = 1.6 - i * 0.14;
          if (q.originName == currentOrigin) {
            addScore(q.destName, w * 1.8, '最近查过', 50);
          } else if (q.destName == currentOrigin) {
            addScore(q.originName, w * 1.1, '最近查过', 45);
          }
        }
      }
      // 4) 同线换乘枢纽冷启动（如人在滴水湖 16 号线 → 自动推荐同线关键换乘站「龙阳路」）
      final sid = fullMap.stationID(currentOrigin);
      final st = sid == null ? null : fullMap.station(sid);
      if (st != null) {
        final lineSet = st.lineIDs.toSet();
        for (final other in fullMap.stations) {
          if (other.id == st.id || !other.isTransfer) continue;
          if (other.lineIDs.any(lineSet.contains)) {
            final hubWeight = 0.85 + other.lineIDs.length * 0.45;
            addScore(other.name, hubWeight, '同线枢纽', 25);
          }
        }
      }
    }

    // 5) 城市热门枢纽兜底（确保新用户或新到某站也有精准 1 键选项）
    final hubs = _cityHubs[cityId] ?? (atlas.cityById(cityId)?.stations.take(8).map((e) => e.name).toList() ?? const <String>[]);
    for (var i = 0; i < hubs.length; i++) {
      final name = hubs[i];
      if (cityId != 'SH' && atlas.station(cityId, name) == null) continue;
      addScore(name, 0.9 - i * 0.06, '热门枢纽', 10);
    }

    final leader = scores.values.fold<double>(0, math.max);
    for (final e in historic.entries) {
      if (e.value.reason != '新站候选') continue;
      final bound = math.min(leader * .90, e.value.score);
      final gain = bound - (scores[e.key] ?? 0);
      if (gain > 0) addScore(e.key, gain, e.value.reason, e.value.priority);
    }

    int order(MapEntry<String, double> a, MapEntry<String, double> b) {
      final c = b.value.compareTo(a.value);
      return c != 0 ? c : a.key.compareTo(b.key);
    }

    final ranked = scores.entries.toList()..sort(order);
    final out = <SmartDestination>[];
    for (final e in ranked.take(limit)) {
      int? fare;
      if (cityId == 'SH') {
        final o = network.stationID(currentOrigin);
        final d = network.stationID(e.key);
        if (o != null && d != null) {
          fare = network.shortestRoute(o, d)?.fare2026;
        }
      }
      out.add(SmartDestination(cityId: cityId, stationName: e.key, reasonTag: tags[e.key] ?? '推荐', score: e.value, estimatedFare: fare));
    }
    return out;
  }
}
