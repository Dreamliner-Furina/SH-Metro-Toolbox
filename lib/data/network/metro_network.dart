// 路网：19 线次卡适用紧凑网（415 站，Dijkstra 算路）+ 24 线全路网（435 站 / 530 区间，打卡与区段结构）。
// 与旧版 Kotlin MetroNetwork.kt 逐函数对应。

import 'dart:convert';
import 'dart:math' as math;

import 'package:collection/collection.dart';

class MetroLineInfo {
  const MetroLineInfo({required this.id, required this.name, required this.shortName, required this.hexColor, required this.stationIDs});
  final int id;
  final String name;
  final String shortName;
  final String hexColor;
  final List<int> stationIDs;
  int get colorArgb => parseMetroHexColor(hexColor);
}

class MetroStation {
  const MetroStation({required this.id, required this.name, required this.fullPinyin, required this.initials, required this.lineIDs});
  final int id;
  final String name;
  final String fullPinyin;
  final String initials;
  final List<int> lineIDs;
}

class MetroRouteSegment {
  const MetroRouteSegment({
    required this.id,
    required this.lineID,
    required this.fromStationID,
    required this.toStationID,
    required this.stops,
  });
  final int id;
  final int lineID;
  final int fromStationID;
  final int toStationID;
  final int stops;
}

class MetroRouteResult {
  const MetroRouteResult({
    required this.originID,
    required this.destinationID,
    required this.distanceKm,
    required this.stops,
    required this.segments,
    required this.stationIDs,
    required this.fare2026,
    required this.fareOld,
  });
  final int originID;
  final int destinationID;
  final double distanceKm;
  final int stops;
  final List<MetroRouteSegment> segments;
  final List<int> stationIDs;
  final int fare2026;
  final int fareOld;
  int get transferCount => math.max(0, segments.length - 1);

  /// 只取两段交接处，排除途经站以及起终点。
  Iterable<int> get transferStationIDs => segments.skip(1).map((leg) => leg.fromStationID);
}

class MetroTrackSegment {
  const MetroTrackSegment({
    required this.key,
    required this.lineID,
    required this.fromID,
    required this.toID,
    required this.distanceKm,
    this.waypoints = const [],
  });
  final String key;
  final int lineID;
  final int fromID;
  final int toID;
  final double distanceKm;
  final List<(double, double)> waypoints;
}

class MetroLineTrackSection {
  const MetroLineTrackSection({
    required this.id,
    required this.title,
    required this.isBranch,
    required this.isLoop,
    required this.stationIDs,
    required this.segments,
  });
  final String id;
  final String title;
  final bool isBranch;
  final bool isLoop;
  final List<int> stationIDs;
  final List<MetroTrackSegment> segments;
}

int parseMetroHexColor(String hex) {
  final cleaned = hex.trim().replaceFirst('#', '');
  final rgb = int.tryParse(cleaned, radix: 16) ?? 0x24221E;
  return 0xFF000000 | rgb;
}

String canonicalSegmentKey(String lineName, String a, String b) => a.compareTo(b) <= 0 ? '$lineName|$a|$b' : '$lineName|$b|$a';

int fare2026(double km) {
  if (km <= 4.0) return 3;
  if (km <= 8.0) return 4;
  if (km <= 12.0) return 5;
  if (km <= 16.0) return 6;
  if (km <= 23.0) return 7;
  if (km <= 30.0) return 8;
  if (km <= 40.0) return 9;
  if (km <= 50.0) return 10;
  return 10 + ((km - 50.0) / 15.0).ceil();
}

int fareOld(double km) => km <= 6.0 ? 3 : 3 + ((km - 6.0) / 10.0).ceil();

const popularRoutes = <(String, String)>[
  ('人民广场', '张江高科'),
  ('莘庄', '人民广场'),
  ('陆家嘴', '张江高科'),
  ('虹桥火车站', '陆家嘴'),
  ('松江新城', '漕河泾开发区'),
  ('嘉定北', '静安寺'),
  ('滴水湖', '龙阳路'),
];

class _Edge {
  const _Edge(this.to, this.meters, this.lineID);
  final int to;
  final int meters;
  final int lineID;
}

class _Arrival {
  const _Arrival(this.node, this.lineID, this.meters, this.transfers, this.seq, this.previous);
  final int node;
  final int lineID;
  final int meters;
  final int transfers;
  final int seq;
  final _Arrival? previous;
}

class MetroCompactNetwork {
  MetroCompactNetwork(String jsonText) {
    final root = jsonDecode(jsonText) as Map<String, dynamic>;
    final rawLines = (root['lines'] as List?) ?? const [];
    final rawStations = (root['stations'] as List?) ?? const [];
    final rawEdges = (root['edges'] as List?) ?? const [];

    lines = [
      for (var i = 0; i < rawLines.length; i++)
        MetroLineInfo(
          id: i,
          name: rawLines[i][0] as String,
          shortName: (rawLines[i][0] as String).replaceAll('号线', ''),
          hexColor: rawLines[i][1] as String,
          stationIDs: (rawLines[i][2] as List).cast<num>().map((e) => e.toInt()).toList(),
        ),
    ];
    stations = [
      for (var i = 0; i < rawStations.length; i++)
        MetroStation(
          id: i,
          name: rawStations[i][0] as String,
          fullPinyin: rawStations[i][1] as String,
          initials: rawStations[i][2] as String,
          lineIDs: (rawStations[i][3] as List).cast<num>().map((e) => e.toInt()).toList(),
        ),
    ];
    _nameIndex = {for (final s in stations) s.name: s.id};
    _lineNameIndex = {for (final l in lines) l.name: l.id};

    _adjacency = List.generate(stations.length, (_) => <_Edge>[]);
    final segs = <MetroTrackSegment>[];
    final segMap = <String, MetroTrackSegment>{};
    final byLine = <int, List<MetroTrackSegment>>{};
    var total = 0.0;
    for (final e in rawEdges) {
      final u = (e[0] as num).toInt();
      final v = (e[1] as num).toInt();
      final dist = (e[2] as num).toDouble();
      final lineID = (e[3] as num).toInt();
      if (u < 0 || v < 0 || u >= stations.length || v >= stations.length) continue;
      // 源数据精确到米，避免距离累加的浮点误差改变同里程排序和分段票价。
      final meters = (dist * 1000).round();
      _adjacency[u].add(_Edge(v, meters, lineID));
      _adjacency[v].add(_Edge(u, meters, lineID));
      final lineName = lineID < lines.length ? lines[lineID].name : 'L$lineID';
      final key = canonicalSegmentKey(lineName, stations[u].name, stations[v].name);
      if (!segMap.containsKey(key)) {
        final seg = MetroTrackSegment(key: key, lineID: lineID, fromID: u, toID: v, distanceKm: dist);
        segs.add(seg);
        segMap[key] = seg;
        byLine.putIfAbsent(lineID, () => []).add(seg);
        total += dist;
      }
    }
    allSegments = segs;
    segmentByKey = segMap;
    segmentsByLine = byLine;
    totalNetworkDistanceKm = total;
  }

  late final List<MetroLineInfo> lines;
  late final List<MetroStation> stations;
  late final List<MetroTrackSegment> allSegments;
  late final Map<String, MetroTrackSegment> segmentByKey;
  late final Map<int, List<MetroTrackSegment>> segmentsByLine;
  late final double totalNetworkDistanceKm;
  late final List<List<_Edge>> _adjacency;
  late final Map<String, int> _nameIndex;
  late final Map<String, int> _lineNameIndex;

  int? stationID(String name) => _nameIndex[name];
  MetroStation? station(int id) => (id >= 0 && id < stations.length) ? stations[id] : null;
  MetroLineInfo? line(int id) => (id >= 0 && id < lines.length) ? lines[id] : null;
  int? lineID(String name) => _lineNameIndex[name];

  List<MetroStation> searchStations(String query, {int? lineID, Set<String> preferred = const {}}) {
    final q = query.trim().toLowerCase().replaceAll(' ', '');
    final pool = lineID != null ? (line(lineID)?.stationIDs ?? const <int>[]) : List.generate(stations.length, (i) => i);
    if (q.isEmpty) {
      if (lineID != null) return pool.map(station).whereType<MetroStation>().toList();
      final sorted = [...stations]
        ..sort((a, b) {
          final c = b.lineIDs.length.compareTo(a.lineIDs.length);
          return c != 0 ? c : a.id.compareTo(b.id);
        });
      return sorted;
    }
    final scored = <(MetroStation, int)>[];
    for (final idx in pool) {
      final st = station(idx);
      if (st == null) continue;
      final nameLow = st.name.toLowerCase();
      final lineMatch = st.lineIDs.any((lid) => line(lid)?.name.toLowerCase().contains(q) ?? false);
      int? score;
      if (nameLow == q) {
        score = -20;
      } else if (nameLow.startsWith(q)) {
        score = 0;
      } else if (st.initials == q) {
        score = 1;
      } else if (st.initials.startsWith(q)) {
        score = 2;
      } else if (st.fullPinyin.startsWith(q)) {
        score = 3;
      } else if (nameLow.contains(q)) {
        score = 4;
      } else if (st.initials.contains(q)) {
        score = 5;
      } else if (st.fullPinyin.contains(q)) {
        score = 6;
      } else if (lineMatch) {
        score = 7;
      }
      if (score != null) scored.add((st, score));
    }
    scored.sort((a, b) {
      var c = a.$2.compareTo(b.$2);
      if (c != 0) return c;
      // Only break fuzzy ties. Exact names, initials, and explicit line order win.
      if (lineID == null && a.$2 >= 2 && a.$2 < 7) {
        final x = preferred.contains(a.$1.name), y = preferred.contains(b.$1.name);
        if (x != y) return x ? -1 : 1;
      }
      c = b.$1.lineIDs.length.compareTo(a.$1.lineIDs.length);
      if (c != 0) return c;
      return a.$1.id.compareTo(b.$1.id);
    });
    return scored.map((e) => e.$1).toList();
  }

  // 同一出发站的多个目的地建议共用一次搜索。路径仅在展示时回溯。
  final _trees = <(int, bool), List<_Arrival?>>{};
  final _routes = <(int, int, bool), MetroRouteResult>{};

  /// 严格按照里程最短计价。相同里程选换乘更少的走法。
  MetroRouteResult? shortestRoute(int from, int to) => _route(from, to, fewestTransfers: false);

  /// 少换乘走法可能绕行。站序和里程属于该走法，票价仍使用最短计价里程。
  MetroRouteResult? fewestTransfersRoute(int from, int to) {
    final shortest = shortestRoute(from, to);
    if (shortest == null || shortest.transferCount == 0) return shortest;
    final other = _route(from, to, fewestTransfers: true, priceFrom: shortest);
    return other != null && other.transferCount < shortest.transferCount ? other : shortest;
  }

  List<_Arrival?> _search(int from, bool fewestTransfers) {
    // 不能只按站去重。3、4 号线共线时，两种到达方式的后续换乘成本不同。
    int compare(_Arrival a, _Arrival b) {
      final distance = a.meters.compareTo(b.meters);
      final transfers = a.transfers.compareTo(b.transfers);
      final primary = fewestTransfers ? transfers : distance;
      if (primary != 0) return primary;
      final secondary = fewestTransfers ? distance : transfers;
      return secondary != 0 ? secondary : a.seq.compareTo(b.seq);
    }

    final best = List<_Arrival?>.filled(stations.length, null);
    final settled = <(int, int)>{};
    final queue = HeapPriorityQueue<_Arrival>(compare);
    var seq = 0;
    queue.add(_Arrival(from, -1, 0, 0, seq++, null));
    while (queue.isNotEmpty) {
      final cur = queue.removeFirst();
      if (!settled.add((cur.node, cur.lineID))) continue;
      best[cur.node] ??= cur;
      for (final e in _adjacency[cur.node]) {
        if (settled.contains((e.to, e.lineID))) continue;
        final change = cur.lineID != -1 && cur.lineID != e.lineID;
        queue.add(_Arrival(e.to, e.lineID, cur.meters + e.meters, cur.transfers + (change ? 1 : 0), seq++, cur));
      }
    }
    return best;
  }

  MetroRouteResult? _route(int from, int to, {required bool fewestTransfers, MetroRouteResult? priceFrom}) {
    if (station(from) == null || station(to) == null) return null;
    final key = (from, to, fewestTransfers);
    final cached = _routes[key];
    if (cached != null) return cached;
    final treeKey = (from, fewestTransfers);
    final tree = _trees.remove(treeKey) ?? _search(from, fewestTransfers);
    if (_trees.length >= 6) _trees.remove(_trees.keys.first);
    _trees[treeKey] = tree;
    final goal = tree[to];
    if (goal == null) return null;

    final pathNodes = <int>[];
    final pathLines = <int>[];
    for (_Arrival? cur = goal; cur != null; cur = cur.previous) {
      pathNodes.add(cur.node);
      if (cur.previous != null) pathLines.add(cur.lineID);
    }
    final nodes = pathNodes.reversed.toList();
    final lns = pathLines.reversed.toList();
    final exact = goal.meters / 1000;
    final segments = <MetroRouteSegment>[];
    for (var i = 0; i < lns.length; i++) {
      final last = segments.lastOrNull;
      if (last != null && last.lineID == lns[i]) {
        segments[segments.length - 1] = MetroRouteSegment(
          id: last.id,
          lineID: last.lineID,
          fromStationID: last.fromStationID,
          toStationID: nodes[i + 1],
          stops: last.stops + 1,
        );
      } else {
        segments.add(MetroRouteSegment(id: segments.length, lineID: lns[i], fromStationID: nodes[i], toStationID: nodes[i + 1], stops: 1));
      }
    }
    final result = MetroRouteResult(
      originID: from,
      destinationID: to,
      distanceKm: exact,
      stops: lns.length,
      segments: List.unmodifiable(segments),
      stationIDs: List.unmodifiable(nodes),
      fare2026: priceFrom?.fare2026 ?? fare2026(exact),
      fareOld: priceFrom?.fareOld ?? fareOld(exact),
    );
    if (_routes.length >= 48) _routes.remove(_routes.keys.first);
    _routes[key] = result;
    return result;
  }
}

// MARK: - 24 线全路网

enum RailLineKind {
  metro('metro', null),
  chongming('chongming', '崇明线'),
  maglev('maglev', '磁浮'),
  suburban('suburban', '市域铁'),
  railway('railway', '金山铁路');

  const RailLineKind(this.raw, this.badgeText);
  final String raw;
  final String? badgeText;
  bool get isPassEligible => this == RailLineKind.metro;
  static RailLineKind fromRaw(String raw) => values.firstWhere((e) => e.raw == raw, orElse: () => metro);
}

class FullMapLineInfo {
  const FullMapLineInfo({
    required this.id,
    required this.name,
    required this.shortName,
    required this.hexColor,
    required this.kind,
    required this.stationIDs,
  });
  final int id;
  final String name;
  final String shortName;
  final String hexColor;
  final RailLineKind kind;
  final List<int> stationIDs;
  int get colorArgb => parseMetroHexColor(hexColor);
}

class FullMapStation {
  const FullMapStation({
    required this.id,
    required this.name,
    required this.fullPinyin,
    required this.initials,
    required this.lineIDs,
    required this.x,
    required this.y,
  });
  final int id;
  final String name;
  final String fullPinyin;
  final String initials;
  final List<int> lineIDs;
  final double x;
  final double y;
  bool get isTransfer => lineIDs.length > 1;
}

class _State {
  const _State(this.station, this.stage);
  final int station;
  final int stage;
  @override
  bool operator ==(Object other) => other is _State && other.station == station && other.stage == stage;
  @override
  int get hashCode => station * 31 + stage;
}

class _PermScore implements Comparable<_PermScore> {
  const _PermScore(
    this.endpointMiss,
    this.disconnected,
    this.chainMiss,
    this.chainKm,
    this.viaInversions,
    this.anchorHops,
    this.inversions,
  );
  final int endpointMiss;
  final int disconnected;
  final int chainMiss;
  final double chainKm;
  final int viaInversions;
  final int anchorHops;
  final int inversions;

  @override
  int compareTo(_PermScore o) {
    if (endpointMiss != o.endpointMiss) return endpointMiss.compareTo(o.endpointMiss);
    if (disconnected != o.disconnected) return disconnected.compareTo(o.disconnected);
    if (chainMiss != o.chainMiss) return chainMiss.compareTo(o.chainMiss);
    if ((chainKm - o.chainKm).abs() > 1e-6) return chainKm.compareTo(o.chainKm);
    if (viaInversions != o.viaInversions) return viaInversions.compareTo(o.viaInversions);
    if (anchorHops != o.anchorHops) return anchorHops.compareTo(o.anchorHops);
    return inversions.compareTo(o.inversions);
  }
}

class MetroFullMapNetwork {
  MetroFullMapNetwork(String jsonText) {
    final root = jsonDecode(jsonText) as Map<String, dynamic>;
    canvasWidth = ((root['width'] as num?) ?? 2400).toDouble();
    canvasHeight = ((root['height'] as num?) ?? 1920).toDouble();
    final rawLines = (root['lines'] as List?) ?? const [];
    final rawStations = (root['stations'] as List?) ?? const [];
    final rawEdges = (root['edges'] as List?) ?? const [];

    lines = [
      for (var i = 0; i < rawLines.length; i++)
        () {
          final name = rawLines[i][0] as String;
          final short = switch (name) {
            '机场联络线' => '机场线',
            '金山铁路' => '金山',
            '磁浮线' => '磁浮',
            '南汇线' => '南汇',
            '浦江线' => '浦江',
            _ => name.replaceAll('号线', ''),
          };
          return FullMapLineInfo(
            id: i,
            name: name,
            shortName: short,
            hexColor: rawLines[i][1] as String,
            kind: RailLineKind.fromRaw(rawLines[i][2] as String),
            stationIDs: (rawLines[i][3] as List).cast<num>().map((e) => e.toInt()).toList(),
          );
        }(),
    ];
    stations = [
      for (var i = 0; i < rawStations.length; i++)
        FullMapStation(
          id: i,
          name: rawStations[i][0] as String,
          fullPinyin: rawStations[i][1] as String,
          initials: rawStations[i][2] as String,
          lineIDs: (rawStations[i][3] as List).cast<num>().map((e) => e.toInt()).toList(),
          x: (rawStations[i][4] as num).toDouble(),
          y: (rawStations[i][5] as num).toDouble(),
        ),
    ];
    _nameIndex = {for (final s in stations) s.name: s.id};
    _lineNameIndex = {for (final l in lines) l.name: l.id};

    final segs = <MetroTrackSegment>[];
    final segMap = <String, MetroTrackSegment>{};
    final byLine = <int, List<MetroTrackSegment>>{};
    var total = 0.0;
    for (final e in rawEdges) {
      final u = (e[0] as num).toInt();
      final v = (e[1] as num).toInt();
      final dist = (e[2] as num).toDouble();
      final lineID = (e[3] as num).toInt();
      if (u < 0 || v < 0 || u >= stations.length || v >= stations.length) continue;
      final lineName = lineID < lines.length ? lines[lineID].name : 'L$lineID';
      final key = canonicalSegmentKey(lineName, stations[u].name, stations[v].name);
      final rawWaypoints = e is List && e.length > 4 && e[4] is List ? e[4] as List : const [];
      final waypoints = <(double, double)>[
        for (final pt in rawWaypoints)
          if (pt is List && pt.length >= 2) ((pt[0] as num).toDouble(), (pt[1] as num).toDouble()),
      ];
      if (!segMap.containsKey(key)) {
        final seg = MetroTrackSegment(key: key, lineID: lineID, fromID: u, toID: v, distanceKm: dist, waypoints: waypoints);
        segs.add(seg);
        segMap[key] = seg;
        byLine.putIfAbsent(lineID, () => []).add(seg);
        total += dist;
      }
    }
    allSegments = segs;
    segmentByKey = segMap;
    segmentsByLine = byLine;
    totalNetworkDistanceKm = total;

    _hopAdj = List.generate(stations.length, (_) => <int>[]);
    for (final s in segs) {
      _hopAdj[s.fromID].add(s.toID);
      _hopAdj[s.toID].add(s.fromID);
    }
    sectionsByLine = {for (final l in lines) l.id: _buildTrackSections(l, byLine[l.id] ?? const [], stations)};
  }

  late final double canvasWidth;
  late final double canvasHeight;
  late final List<FullMapLineInfo> lines;
  late final List<FullMapStation> stations;
  late final List<MetroTrackSegment> allSegments;
  late final Map<String, MetroTrackSegment> segmentByKey;
  late final Map<int, List<MetroTrackSegment>> segmentsByLine;
  late final Map<int, List<MetroLineTrackSection>> sectionsByLine;
  late final double totalNetworkDistanceKm;
  late final Map<String, int> _nameIndex;
  late final Map<String, int> _lineNameIndex;
  late final List<List<int>> _hopAdj;

  FullMapStation? station(int id) => (id >= 0 && id < stations.length) ? stations[id] : null;
  int? stationID(String name) => _nameIndex[name];
  FullMapLineInfo? line(int id) => (id >= 0 && id < lines.length) ? lines[id] : null;
  int? lineID(String name) => _lineNameIndex[name];
  List<MetroTrackSegment> segments(int lineID) => segmentsByLine[lineID] ?? const [];
  List<MetroLineTrackSection> sections(int lineID) => sectionsByLine[lineID] ?? const [];

  int explorationPercentage(int lineID, Set<String> checked) {
    final segs = segments(lineID);
    if (segs.isEmpty) return 0;
    final lit = segs.where((s) => checked.contains(s.key)).length;
    if (lit <= 0) return 0;
    if (lit >= segs.length) return 100;
    return ((lit / segs.length) * 100.0).round().clamp(1, 99);
  }

  List<MetroTrackSegment> linePathSegments(int lineID, int from, int to) {
    if (from == to) return const [];
    final lineSegs = segments(lineID);
    if (lineSegs.isEmpty) return const [];
    final adj = <int, List<(int, MetroTrackSegment)>>{};
    for (final s in lineSegs) {
      adj.putIfAbsent(s.fromID, () => []).add((s.toID, s));
      adj.putIfAbsent(s.toID, () => []).add((s.fromID, s));
    }
    if (!adj.containsKey(from) || !adj.containsKey(to)) return const [];
    final visited = <int>{from};
    final prevNode = <int, int>{};
    final prevSeg = <int, MetroTrackSegment>{};
    final queue = <int>[from];
    var head = 0;
    var found = false;
    while (head < queue.length) {
      final u = queue[head++];
      if (u == to) {
        found = true;
        break;
      }
      for (final (next, seg) in adj[u] ?? const <(int, MetroTrackSegment)>[]) {
        if (visited.add(next)) {
          prevNode[next] = u;
          prevSeg[next] = seg;
          queue.add(next);
        }
      }
    }
    if (!found) return const [];
    final result = <MetroTrackSegment>[];
    var cur = to;
    while (cur != from) {
      final seg = prevSeg[cur];
      final prev = prevNode[cur];
      if (seg == null || prev == null) break;
      result.add(seg);
      cur = prev;
    }
    return result.reversed.toList();
  }

  /// 按出行自然顺序排列用户勾选的线路。例：嘉定北 → 南京东路，[2号线, 11号线] → [11号线, 2号线]。
  List<String> orderLinesForTrip(List<String> lineNames, String originName, String destName, [List<String> viaStationNames = const []]) {
    final unique = <String>[];
    for (final n in lineNames) {
      if (n.isNotEmpty && !unique.contains(n)) unique.add(n);
    }
    if (unique.length <= 1) return unique;
    final originID = stationID(originName);
    final destID = stationID(destName);
    if (originID == null || destID == null || originID == destID) return unique;
    final originStation = station(originID)!;
    final destStation = station(destID)!;

    final knownIDs = <int>[];
    final unknownNames = <String>[];
    for (final n in unique) {
      final lid = lineID(n);
      if (lid != null) {
        knownIDs.add(lid);
      } else {
        unknownNames.add(n);
      }
    }
    if (knownIDs.length <= 1) return unique;

    final distFromOrigin = _bfsHops(originID);
    final distToDest = _bfsHops(destID);
    final originLineSet = originStation.lineIDs.toSet();
    final destLineSet = destStation.lineIDs.toSet();
    final viaIDs = viaStationNames.map(stationID).whereType<int>().toList();

    final stationSets = <int, Set<int>>{};
    final dOrigin = <int, int>{};
    final dDest = <int, int>{};
    for (final lid in knownIDs) {
      final st = (line(lid)?.stationIDs ?? const <int>[]).toSet();
      stationSets[lid] = st;
      dOrigin[lid] = st.isEmpty ? 999 : st.map((s) => distFromOrigin[s]).reduce(math.min);
      dDest[lid] = st.isEmpty ? 999 : st.map((s) => distToDest[s]).reduce(math.min);
    }
    bool sharesTransfer(int a, int b) {
      final sa = stationSets[a];
      final sb = stationSets[b];
      if (sa == null || sb == null) return false;
      return sa.any(sb.contains);
    }

    final anyServesOrigin = knownIDs.any(originLineSet.contains);
    final anyServesDest = knownIDs.any(destLineSet.contains);

    if (knownIDs.length <= 7) {
      var bestPerm = [...knownIDs];
      _PermScore? bestScore;
      void evaluate(List<int> perm) {
        final k = perm.length;
        final oMiss = (anyServesOrigin && !originLineSet.contains(perm[0])) ? 1 : 0;
        final dMiss = (anyServesDest && !destLineSet.contains(perm[k - 1])) ? 1 : 0;
        var disconnected = 0;
        for (var i = 0; i < k - 1; i++) {
          if (!sharesTransfer(perm[i], perm[i + 1])) disconnected++;
        }
        final stageSegs = (originLineSet.contains(perm[0]) && destLineSet.contains(perm[k - 1]))
            ? _stagePathSegments(perm, originID, destID, viaIDs.toSet())
            : null;
        final chainMiss = stageSegs != null ? 0 : 1;
        final chainKm = stageSegs?.fold<double>(0, (a, s) => a + s.distanceKm) ?? 1e9;
        final anchorHops = (dOrigin[perm[0]] ?? 999) + (dDest[perm[k - 1]] ?? 999);
        var viaInv = 0;
        if (viaIDs.isNotEmpty) {
          final viaPos = <int>[];
          for (final vid in viaIDs) {
            final p = perm.indexWhere((l) => stationSets[l]?.contains(vid) ?? false);
            if (p >= 0) viaPos.add(p);
          }
          for (var i = 0; i < viaPos.length; i++) {
            for (var j = i + 1; j < viaPos.length; j++) {
              if (viaPos[i] > viaPos[j]) viaInv++;
            }
          }
        }
        var inv = 0;
        for (var i = 0; i < k; i++) {
          final pi = (dOrigin[perm[i]] ?? 999) - (dDest[perm[i]] ?? 999);
          for (var j = i + 1; j < k; j++) {
            final pj = (dOrigin[perm[j]] ?? 999) - (dDest[perm[j]] ?? 999);
            if (pi > pj) inv++;
          }
        }
        final score = _PermScore(oMiss + dMiss, disconnected, chainMiss, chainKm, viaInv, anchorHops, inv);
        if (bestScore == null || score.compareTo(bestScore!) < 0) {
          bestScore = score;
          bestPerm = [...perm];
        }
      }

      final work = [...knownIDs];
      void permute(int idx) {
        if (idx == work.length) {
          evaluate(work);
          return;
        }
        for (var i = idx; i < work.length; i++) {
          final tmp = work[idx];
          work[idx] = work[i];
          work[i] = tmp;
          permute(idx + 1);
          work[i] = work[idx];
          work[idx] = tmp;
        }
      }

      permute(0);
      return [...bestPerm.map((l) => line(l)?.name).whereType<String>(), ...unknownNames];
    }

    final sorted = [...knownIDs]
      ..sort((a, b) {
        int key(int lid) {
          final bias = originLineSet.contains(lid) ? -10000 : (destLineSet.contains(lid) ? 10000 : 0);
          return bias + (dOrigin[lid] ?? 999) - (dDest[lid] ?? 999);
        }

        return key(a).compareTo(key(b));
      });
    return [...sorted.map((l) => line(l)?.name).whereType<String>(), ...unknownNames];
  }

  List<MetroTrackSegment> segmentsForRide({
    required String originName,
    required String destName,
    required List<String> actualLineNames,
    List<String> viaStationNames = const [],
  }) {
    final originID = stationID(originName);
    final destID = stationID(destName);
    if (originID == null || destID == null || originID == destID) return const [];
    final orderedNames = orderLinesForTrip(actualLineNames, originName, destName, viaStationNames);
    final orderedLineIDs = orderedNames.map(lineID).whereType<int>().toList();
    final viaIDs = viaStationNames.map(stationID).whereType<int>().where((v) => v != originID && v != destID).toList();

    if (viaIDs.isNotEmpty) {
      final waypoints = [originID, ...viaIDs, destID];
      final prefSet = orderedLineIDs.isEmpty ? null : orderedLineIDs.toSet();
      final combined = <MetroTrackSegment>[];
      for (var i = 0; i < waypoints.length - 1; i++) {
        combined.addAll(_weightedPathSegments(waypoints[i], waypoints[i + 1], prefSet, prefSet == null));
      }
      return combined;
    }
    if (orderedLineIDs.length == 1) {
      final single = linePathSegments(orderedLineIDs[0], originID, destID);
      if (single.isNotEmpty) return single;
    } else if (orderedLineIDs.length >= 2) {
      final staged = _stagePathSegments(orderedLineIDs, originID, destID);
      if (staged != null) return staged;
    }
    return _weightedPathSegments(originID, destID, orderedLineIDs.isEmpty ? null : orderedLineIDs.toSet(), orderedLineIDs.isEmpty);
  }

  List<int> _bfsHops(int start) {
    final dist = List<int>.filled(stations.length, 999);
    if (start < 0 || start >= stations.length) return dist;
    dist[start] = 0;
    final q = <int>[start];
    var head = 0;
    while (head < q.length) {
      final u = q[head++];
      final nd = dist[u] + 1;
      for (final v in _hopAdj[u]) {
        if (dist[v] > nd) {
          dist[v] = nd;
          q.add(v);
        }
      }
    }
    return dist;
  }

  List<MetroTrackSegment>? _stagePathSegments(
    List<int> orderedLineIDs,
    int originID,
    int destID, [
    Set<int> preferredTransfers = const {},
  ]) {
    final k = orderedLineIDs.length;
    if (k < 1) return null;
    final lineAdj = <int, Map<int, List<(int, MetroTrackSegment)>>>{};
    final lineStations = <int, Set<int>>{};
    for (final lid in orderedLineIDs.toSet()) {
      final adj = <int, List<(int, MetroTrackSegment)>>{};
      final st = <int>{};
      for (final s in segments(lid)) {
        adj.putIfAbsent(s.fromID, () => []).add((s.toID, s));
        adj.putIfAbsent(s.toID, () => []).add((s.fromID, s));
        st
          ..add(s.fromID)
          ..add(s.toID);
      }
      lineAdj[lid] = adj;
      lineStations[lid] = st;
    }
    if (!(lineStations[orderedLineIDs[0]]?.contains(originID) ?? false) ||
        !(lineStations[orderedLineIDs[k - 1]]?.contains(destID) ?? false)) {
      return null;
    }
    final start = _State(originID, 0);
    final goal = _State(destID, k - 1);
    final dist = <_State, double>{};
    final prevState = <_State, _State>{};
    final prevSeg = <_State, MetroTrackSegment>{};
    final visited = <_State>{};
    var seq = 0;
    final pq = HeapPriorityQueue<(double, int, _State)>((a, b) {
      final c = a.$1.compareTo(b.$1);
      return c != 0 ? c : a.$2.compareTo(b.$2);
    });
    dist[start] = 0;
    pq.add((0, seq++, start));
    while (pq.isNotEmpty) {
      final (cost, _, state) = pq.removeFirst();
      if (!visited.add(state)) continue;
      if (state == goal) break;
      final s = state.stage;
      final u = state.station;
      final lid = orderedLineIDs[s];
      for (final (nextStation, seg) in lineAdj[lid]?[u] ?? const <(int, MetroTrackSegment)>[]) {
        final next = _State(nextStation, s);
        final nd = cost + math.max(0.05, seg.distanceKm);
        if (nd < (dist[next] ?? double.infinity)) {
          dist[next] = nd;
          prevState[next] = state;
          prevSeg[next] = seg;
          pq.add((nd, seq++, next));
        }
      }
      if (s + 1 < k) {
        final nextLine = orderedLineIDs[s + 1];
        if (lineStations[nextLine]?.contains(u) ?? false) {
          final next = _State(u, s + 1);
          final nd = cost + (preferredTransfers.contains(u) ? 0.0001 : 0.005);
          if (nd < (dist[next] ?? double.infinity)) {
            dist[next] = nd;
            prevState[next] = state;
            prevSeg.remove(next);
            pq.add((nd, seq++, next));
          }
        }
      }
    }
    if (!dist.containsKey(goal)) return null;
    final result = <MetroTrackSegment>[];
    var cur = goal;
    while (cur != start) {
      final prev = prevState[cur];
      if (prev == null) break;
      final seg = prevSeg[cur];
      if (seg != null) result.add(seg);
      cur = prev;
    }
    return result.reversed.toList();
  }

  List<MetroTrackSegment> _weightedPathSegments(int from, int to, Set<int>? preferred, bool preferPassEligibleOnly) {
    if (from == to || from < 0 || to < 0 || from >= stations.length || to >= stations.length) return const [];
    final adj = List.generate(stations.length, (_) => <(int, MetroTrackSegment, double)>[]);
    for (final s in allSegments) {
      final base = math.max(0.1, s.distanceKm);
      final mult = preferred != null
          ? (preferred.contains(s.lineID) ? 1.0 : 50.0)
          : preferPassEligibleOnly
          ? ((line(s.lineID)?.kind.isPassEligible ?? true) ? 1.0 : 25.0)
          : 1.0;
      adj[s.fromID].add((s.toID, s, base * mult));
      adj[s.toID].add((s.fromID, s, base * mult));
    }
    final dist = List<double>.filled(stations.length, double.infinity);
    final prevNode = List<int>.filled(stations.length, -1);
    final prevSeg = List<MetroTrackSegment?>.filled(stations.length, null);
    final visited = List<bool>.filled(stations.length, false);
    var seq = 0;
    final pq = HeapPriorityQueue<(double, int, int)>((a, b) {
      final c = a.$1.compareTo(b.$1);
      return c != 0 ? c : a.$2.compareTo(b.$2);
    });
    dist[from] = 0;
    pq.add((0, seq++, from));
    while (pq.isNotEmpty) {
      final (cost, _, u) = pq.removeFirst();
      if (visited[u]) continue;
      visited[u] = true;
      if (u == to) break;
      for (final (v, seg, w) in adj[u]) {
        final nd = cost + w;
        if (nd < dist[v]) {
          dist[v] = nd;
          prevNode[v] = u;
          prevSeg[v] = seg;
          pq.add((nd, seq++, v));
        }
      }
    }
    if (!dist[to].isFinite) return const [];
    final result = <MetroTrackSegment>[];
    var cur = to;
    while (cur != from && cur >= 0) {
      final seg = prevSeg[cur];
      if (seg == null) break;
      result.add(seg);
      cur = prevNode[cur];
    }
    return result.reversed.toList();
  }

  static List<MetroLineTrackSection> _buildTrackSections(
    FullMapLineInfo line,
    List<MetroTrackSegment> segments,
    List<FullMapStation> stations,
  ) {
    if (segments.isEmpty) return const [];
    final adj = <int, List<(int, MetroTrackSegment)>>{};
    for (final s in segments) {
      adj.putIfAbsent(s.fromID, () => []).add((s.toID, s));
      adj.putIfAbsent(s.toID, () => []).add((s.fromID, s));
    }
    final keys = adj.keys.toList()..sort();
    final endpoints = keys.where((k) => adj[k]!.length == 1).toList();
    final forks = keys.where((k) => adj[k]!.length >= 3).toList();
    String nameOf(int id) => (id >= 0 && id < stations.length) ? stations[id].name : '';

    if (endpoints.isEmpty) {
      final start = line.stationIDs.isNotEmpty ? line.stationIDs.first : segments[0].fromID;
      final orderedStations = <int>[start];
      final orderedSegs = <MetroTrackSegment>[];
      final used = <String>{};
      var cur = start;
      while (used.length < segments.length) {
        final candidates = (adj[cur] ?? const []).where((c) => !used.contains(c.$2.key)).toList();
        (int, MetroTrackSegment)? chosen;
        if (orderedSegs.isEmpty && line.stationIDs.length > 1) {
          final pref = line.stationIDs[1];
          chosen = candidates.firstWhereOrNull((c) => c.$1 == pref) ?? candidates.firstOrNull;
        } else {
          chosen = candidates.firstOrNull;
        }
        if (chosen == null) break;
        used.add(chosen.$2.key);
        orderedSegs.add(chosen.$2);
        if (chosen.$1 != start) orderedStations.add(chosen.$1);
        cur = chosen.$1;
      }
      return [
        MetroLineTrackSection(
          id: 'full-${line.id}-loop',
          title: '环线（共 ${orderedSegs.length} 段）',
          isBranch: false,
          isLoop: true,
          stationIDs: orderedStations,
          segments: orderedSegs,
        ),
      ];
    }

    (List<int>, List<MetroTrackSegment>) traceLeg(int start, (int, MetroTrackSegment) first, Set<int> stopAt) {
      final nodes = <int>[start, first.$1];
      final segs = <MetroTrackSegment>[first.$2];
      var prev = start;
      var cur = first.$1;
      while (!stopAt.contains(cur)) {
        final nexts = (adj[cur] ?? const []).where((c) => c.$1 != prev).toList();
        if (nexts.length != 1) break;
        nodes.add(nexts[0].$1);
        segs.add(nexts[0].$2);
        prev = cur;
        cur = nexts[0].$1;
      }
      return (nodes, segs);
    }

    final fork = forks.firstOrNull;
    if (fork != null) {
      final legs = (adj[fork] ?? const []).map((c) => traceLeg(fork, c, {fork})).toList();
      // 稳定降序（与 Kotlin sortedByDescending 一致）
      final indexed = legs.indexed.toList()
        ..sort((a, b) {
          final c = b.$2.$2.length.compareTo(a.$2.$2.length);
          return c != 0 ? c : a.$1.compareTo(b.$1);
        });
      final sortedLegs = indexed.map((e) => e.$2).toList();
      if (sortedLegs.length >= 2) {
        final a = sortedLegs[0];
        final b = sortedLegs[1];
        final mainNodes = [...a.$1.reversed, ...b.$1.skip(1)];
        final mainSegs = [...a.$2.reversed, ...b.$2];
        final sections = <MetroLineTrackSection>[
          MetroLineTrackSection(
            id: 'full-${line.id}-main',
            title: '主线 · ${nameOf(mainNodes.firstOrNull ?? fork)} ↔ ${nameOf(mainNodes.lastOrNull ?? fork)}',
            isBranch: false,
            isLoop: false,
            stationIDs: mainNodes,
            segments: mainSegs,
          ),
        ];
        for (final (idx, br) in sortedLegs.skip(2).indexed) {
          sections.add(
            MetroLineTrackSection(
              id: 'full-${line.id}-branch-$idx',
              title: '支线 · ${nameOf(fork)} → ${nameOf(br.$1.lastOrNull ?? fork)}',
              isBranch: true,
              isLoop: false,
              stationIDs: br.$1,
              segments: br.$2,
            ),
          );
        }
        return sections;
      }
    }

    final first = line.stationIDs.firstOrNull;
    final preferredStart = (first != null && endpoints.contains(first)) ? first : endpoints[0];
    final firstStep = adj[preferredStart]?.firstOrNull;
    if (firstStep == null) return const [];
    final traced = traceLeg(preferredStart, firstStep, const {});
    return [
      MetroLineTrackSection(
        id: 'full-${line.id}-linear',
        title: '${nameOf(traced.$1.firstOrNull ?? preferredStart)} ↔ ${nameOf(traced.$1.lastOrNull ?? preferredStart)}',
        isBranch: false,
        isLoop: false,
        stationIDs: traced.$1,
        segments: traced.$2,
      ),
    ];
  }
}
