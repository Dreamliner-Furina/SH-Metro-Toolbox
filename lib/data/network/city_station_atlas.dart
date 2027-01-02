// 全国 10 大核心城市离线轨交站点 WGS-84 坐标图谱（上海 435 站 + 北京/广州/深圳/杭州/南京/苏州/成都/武汉/重庆）。
// 100% 离线、零联网、零地图 SDK，直接与 Android LocationManager / iOS CLLocationManager 返回的 WGS-84 坐标匹配。

import 'dart:convert';
import 'dart:math' as math;

class GeoStation {
  const GeoStation({required this.name, required this.lat, required this.lon});
  final String name;
  final double lat;
  final double lon;
}

class MetroCity {
  const MetroCity({
    required this.id,
    required this.name,
    required this.shortName,
    required this.lat,
    required this.lon,
    required this.stations,
  });

  final String id; // SH, BJ, GZ, SZ, HZ, NJ, SU, CD, WH, CQ
  final String name;
  final String shortName; // 沪, 京, 穗, 深, 杭, 宁, 苏, 蓉, 汉, 渝
  final double lat;
  final double lon;
  final List<GeoStation> stations;
}

class NearestStationMatch {
  const NearestStationMatch({required this.city, required this.station, required this.distanceMeters});
  final MetroCity city;
  final GeoStation station;
  final double distanceMeters;
}

class CityStationAtlas {
  CityStationAtlas._(this.cities) {
    for (final c in cities) {
      _byId[c.id] = c;
      final map = <String, GeoStation>{};
      for (final s in c.stations) {
        map[s.name] = s;
      }
      _stationsByCity[c.id] = map;
    }
  }

  factory CityStationAtlas.fromJsonString(String raw) {
    final j = jsonDecode(raw) as Map<String, dynamic>;
    final list = <MetroCity>[];
    for (final item in (j['cities'] as List? ?? const [])) {
      final m = (item as Map).cast<String, dynamic>();
      final stations = <GeoStation>[
        for (final s in (m['stations'] as List? ?? const []))
          if (s is List && s.length >= 3) GeoStation(name: s[0].toString(), lat: (s[1] as num).toDouble(), lon: (s[2] as num).toDouble()),
      ];
      list.add(
        MetroCity(
          id: m['id'].toString(),
          name: m['name'].toString(),
          shortName: m['short'].toString(),
          lat: (m['lat'] as num).toDouble(),
          lon: (m['lon'] as num).toDouble(),
          stations: stations,
        ),
      );
    }
    return CityStationAtlas._(list);
  }

  CityStationAtlas shanghaiOnly() =>
      cities.length == 1 && cities.first.id == 'SH' ? this : CityStationAtlas._(cities.where((c) => c.id == 'SH').toList());

  factory CityStationAtlas.empty() => CityStationAtlas._(const []);

  final List<MetroCity> cities;
  final Map<String, MetroCity> _byId = {};
  final Map<String, Map<String, GeoStation>> _stationsByCity = {};

  int get totalStationCount => cities.fold(0, (s, c) => s + c.stations.length);
  MetroCity? cityById(String id) => _byId[id];
  String cityName(String id) => _byId[id]?.name ?? const {'SH': '上海', 'GY': '贵阳', 'GZ': '广州', 'BJ': '北京', 'SZ': '深圳', 'HZ': '杭州'}[id] ?? id;
  String cityShort(String id) => _byId[id]?.shortName ?? (id == 'SH' ? '沪' : id);

  GeoStation? station(String cityId, String name) => _stationsByCity[cityId]?[name];

  double? estimateDistanceKm(String cityId, String origin, String dest) {
    final a = station(cityId, origin);
    final b = station(cityId, dest);
    if (a == null || b == null) return null;
    // 轨交实际线路里程通常约等于直线距离 × 1.24
    return (haversineMeters(a.lat, a.lon, b.lat, b.lon) / 1000.0) * 1.24;
  }

  /// 根据经纬度快速识别所在城市（默认 95 km 内有效）。
  MetroCity? detectCity(double lat, double lon, {double maxKm = 95.0}) {
    MetroCity? best;
    var bestDist = maxKm * 1000.0;
    for (final c in cities) {
      final d = haversineMeters(lat, lon, c.lat, c.lon);
      if (d < bestDist) {
        bestDist = d;
        best = c;
      }
    }
    return best;
  }

  /// 查找距离 (lat, lon) 最近的地铁站。
  NearestStationMatch? nearestStation(double lat, double lon, {double maxDistanceMeters = 1800.0, String? preferredCityId}) {
    // 先按站点距离搜索所有城市，不能让市中心距离排除真实的边界车站。
    if (!lat.isFinite || !lon.isFinite || lat.abs() > 90 || lon.abs() > 180 || maxDistanceMeters <= 0) return null;
    final targetCities = preferredCityId != null && _byId.containsKey(preferredCityId) ? [_byId[preferredCityId]!] : cities;
    final latSpan = maxDistanceMeters / 110000.0;
    final lonSpan = latSpan / math.max(0.1, math.cos((lat.abs() + latSpan) * math.pi / 180));

    NearestStationMatch? best;
    var bestDist = maxDistanceMeters;
    for (final city in targetCities) {
      for (final st in city.stations) {
        // 先用经纬度包围盒粗筛，避免多余三角函数计算
        if ((st.lat - lat).abs() > latSpan || (st.lon - lon).abs() > lonSpan) continue;
        final d = haversineMeters(lat, lon, st.lat, st.lon);
        if (d < bestDist) {
          bestDist = d;
          best = NearestStationMatch(city: city, station: st, distanceMeters: d);
        }
      }
    }
    return best;
  }

  /// 从通知文案中的城市或交通卡名识别目标城市（覆盖全国 26 座主要轨交城市，含贵阳）。
  static String? detectCityFromText(String text) {
    const cues = <(String, List<String>)>[
      ('SH', ['上海', '申通', '大都会', '随申行']),
      ('BJ', ['北京', '京津冀', '市政交通一卡通', '亿通行', '京港地铁']),
      ('GZ', ['广州', '羊城通', '岭南通']),
      ('SZ', ['深圳', '深圳通']),
      ('HZ', ['杭州', '杭州通', '杭港地铁']),
      ('NJ', ['南京', '金陵通']),
      ('SU', ['苏州', '苏州通', '苏e行']),
      ('CD', ['成都', '天府通']),
      ('WH', ['武汉', '武汉通']),
      ('CQ', ['重庆', '畅通卡', '渝畅行']),
      ('GY', ['贵阳', '贵阳轨道', '贵阳地铁', '黔通', '一应黔行', '爽爽贵阳']),
      ('TJ', ['天津', '天津地铁']),
      ('XA', ['西安', '长安通']),
      ('CS', ['长沙', '潇湘卡']),
      ('ZZ', ['郑州', '绿城通']),
      ('QD', ['青岛', '琴岛通']),
      ('SY', ['沈阳', '盛京通']),
      ('DL', ['大连', '明珠卡']),
      ('XM', ['厦门', 'e通卡']),
      ('FZ', ['福州', '榕城通']),
      ('KM', ['昆明', '春城e路通']),
      ('HF', ['合肥', '合肥通']),
      ('NB', ['宁波', '甬城通']),
      ('WX', ['无锡', '太湖交通卡']),
      ('NN', ['南宁', '邕桂通']),
      ('JN', ['济南', '泉城通']),
    ];
    for (final (id, words) in cues) {
      for (final w in words) {
        if (text.contains(w)) return id;
      }
    }
    return null;
  }

  static double haversineMeters(double lat1, double lon1, double lat2, double lon2) {
    const r = 6371000.0;
    final dLat = (lat2 - lat1) * math.pi / 180.0;
    final dLon = (lon2 - lon1) * math.pi / 180.0;
    final a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * math.pi / 180.0) * math.cos(lat2 * math.pi / 180.0) * math.sin(dLon / 2) * math.sin(dLon / 2);
    return 2 * r * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }
}
