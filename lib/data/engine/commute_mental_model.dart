// 出行心智模型引擎（100% 端侧离线）：
// 融合「当前位置 × 时段节律（早高峰/晚高峰/10小时返程意图）× 历史行程时间衰减频率 × 同线枢纽与城市核心枢纽冷启动」，
// 自动预测用户此刻最可能想前往的目的地，消除「人在滴水湖却默认人民广场、翻半天找站」的摩擦。

import '../models/models.dart';
import 'amie_hybrid_ranker.dart';
import 'local_destination_ranker.dart';
import 'neural_telemetry.dart';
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
    bool captureTrace=false,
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
    Scores historic;
    if (cityId == 'SH' && amieRanker != null && data.preferences.personalized) {
      final out = amieRanker.predictWithObservation(recent, currentOrigin, nowMs, neuralEnabled: data.preferences.neuralRanking,captureTrace:captureTrace);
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
      addScore(e.key, e.value.score, e.value.reason, e.value.priority);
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
