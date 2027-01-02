// 全国主要城市在役车型扩展库（上海 57 款沿用 MetroFleetDatabase，贵阳全 4 线完整收录，北/广/深/杭收录主力旗舰车型；
// 暂未收录车型库的城市返回空列表，由车辆页优雅提示「当前城市暂未收录车型库」）。

import 'fleet_database.dart';

List<String> _seq(String prefix, int from, int to, int digits) => [
  for (var n = from; n <= to; n++) '$prefix${n.toString().padLeft(digits, '0')}',
];

abstract final class CityFleetDatabase {
  static final Map<String, List<MetroTrainSeries>> _extraCities = {
    'GY': [
      MetroTrainSeries(
        'GY01B',
        'GY01B',
        '贵阳1号线B型',
        '1号线',
        '#1E9E54',
        '6节B型 (4M2T)',
        '中车南京浦镇车辆',
        '2017',
        80,
        '白黑底色配绿色笑脸腰线，融入甲秀楼飞檐与青山绿水元素，贵阳首条地铁主力车',
        _seq('GY01', 1, 34, 2),
        'GY0101–GY0134',
      ),
      MetroTrainSeries(
        'GY02B',
        'GY02B',
        '贵阳2号线B型',
        '2号线',
        '#1E6FD9',
        '6节B型 (4M2T)',
        '中车南京浦镇车辆',
        '2021',
        80,
        '白黑底色配沉稳蓝笑脸腰线，融入黄果树瀑布、甲秀楼飞檐及贵州龙化石元素',
        _seq('GY02', 1, 49, 2),
        'GY0201–GY0249',
      ),
      MetroTrainSeries(
        'GY03B',
        'GY03B',
        '贵阳3号线100km/h B型',
        '3号线',
        '#D62828',
        '6节B型 (4M2T)',
        '中车南京浦镇车辆',
        '2023',
        100,
        '中国红动感涂装，最高时速 100 km/h，南北骨干快线主力编组',
        _seq('GY03', 1, 44, 2),
        'GY0301–GY0344',
      ),
      MetroTrainSeries(
        'GYS1B',
        'GYS1B',
        '贵阳S1线B2型快车',
        'S1线',
        '#7B3FA0',
        '6节B2型 (4M2T)',
        '中车南京浦镇车辆',
        '2024',
        100,
        '苗族银饰造型前脸配百花湖形车灯与四印苗纹紫色色带，市域快线专用车',
        _seq('GYS1', 1, 20, 2),
        'GYS101–GYS120',
      ),
    ],
    'BJ': [
      MetroTrainSeries(
        'BJ01',
        'DKZ4',
        '北京1号线/八通线6B',
        '1号线',
        '#A4343A',
        '6节B型 (3M3T)',
        '中车长客 / 北京地铁车辆装备',
        '1999',
        80,
        '经典金属银灰车身配大红腰线，贯通运营 1 号线与八通线主力车队',
        _seq('S4', 1, 31, 2),
        'S401–S431',
      ),
    ],
    'GZ': [
      MetroTrainSeries(
        'GZ18',
        'GZ18D',
        '广州18号线湾区蓝8D',
        '18号线',
        '#0047BA',
        '8节D型 (6M2T)',
        '中车株洲电力机车',
        '2021',
        160,
        '最高时速 160 km/h 市域高速地铁，流线型“湾区蓝”涂装，全国最快地铁线之一',
        _seq('180', 1, 25, 2),
        '18001–18025',
      ),
    ],
    'SZ': [
      MetroTrainSeries(
        'SZ14',
        'SZ14A',
        '深圳14号线大鹏黄8A',
        '14号线',
        '#F2C800',
        '8节A型 (6M2T)',
        '中车长春轨道客车',
        '2022',
        120,
        '120 km/h GoA4 全自动驾驶快线，“大鹏鸟”明黄灵动涂装',
        _seq('14', 1, 44, 2),
        '1401–1444',
      ),
    ],
    'HZ': [
      MetroTrainSeries(
        'HZ01',
        'PM0G',
        '杭州1号线海棠红6B',
        '1号线',
        '#E3004F',
        '6节B型 (4M2T)',
        '中车南京浦镇车辆',
        '2012',
        80,
        '鼓形车体搭配经典“海棠红”腰线，杭州首条地铁主力编组',
        _seq('HZ01', 1, 48, 2),
        'HZ0101–HZ0148',
      ),
    ],
  };

  static const supportedFleetCities = <String>['SH', 'GY', 'BJ', 'GZ', 'SZ', 'HZ'];

  static bool hasFleet(String cityId) => cityId == 'SH' || (_extraCities[cityId]?.isNotEmpty ?? false);

  static List<MetroTrainSeries> seriesForCity(String cityId) {
    if (cityId == 'SH') return MetroFleetDatabase.allSeries;
    return _extraCities[cityId] ?? const [];
  }

  static List<String> lineNamesForCity(String cityId) {
    if (cityId == 'SH') {
      MetroFleetDatabase.ensureIndexed();
      return MetroFleetDatabase.lineNamesOrdered;
    }
    final list = seriesForCity(cityId);
    final seen = <String>[];
    for (final s in list) {
      if (!seen.contains(s.lineName)) seen.add(s.lineName);
    }
    return seen;
  }

  static List<MetroTrainSeries> seriesByLine(String cityId, String lineName) {
    if (cityId == 'SH') {
      MetroFleetDatabase.ensureIndexed();
      return MetroFleetDatabase.seriesByLine[lineName] ?? const [];
    }
    return seriesForCity(cityId).where((s) => s.lineName == lineName).toList();
  }

  static int totalTrainCount(String cityId) {
    if (cityId == 'SH') return MetroFleetDatabase.totalTrainCount;
    return seriesForCity(cityId).fold(0, (s, e) => s + e.trainNumbers.length);
  }

  static MetroTrainSeries? findSeriesAnyCity(String modelCodeOrId) {
    final sh = MetroFleetDatabase.series(modelCodeOrId);
    if (sh != null) return sh;
    for (final list in _extraCities.values) {
      for (final s in list) {
        if (s.id == modelCodeOrId || s.modelCode == modelCodeOrId) return s;
      }
    }
    return null;
  }

  // 旧备份没有城市，按车型而非车号还原。上海与广州就有同号的 18001。
  static final _cityByModel = {
    for (final entry in _extraCities.entries)
      for (final series in entry.value) ...{series.id: entry.key, series.modelCode: entry.key},
  };

  static String cityForModel(String code) {
    final id = code.trim().toUpperCase();
    if (id.isEmpty || (id.codeUnitAt(0) >= 48 && id.codeUnitAt(0) <= 57)) return 'SH';
    return _cityByModel[id] ?? 'SH';
  }

  static final _extraNumbers = {
    for (final entry in _extraCities.entries)
      entry.key: {
        for (final s in entry.value)
          for (final number in s.trainNumbers) number.toUpperCase(): TrainLookupMatch(number, s),
      },
  };

  static TrainLookupMatch? lookupAnyCity(String rawInput, {String? cityId}) {
    if (cityId == null || cityId == 'SH') {
      final sh = MetroFleetDatabase.lookup(rawInput);
      if (sh != null || cityId == 'SH') return sh;
    }
    final cleaned = MetroFleetDatabase.normalize(rawInput).replaceAll('-', '');
    if (cleaned.isEmpty) return null;
    if (cityId != null) return _extraNumbers[cityId]?[cleaned];
    for (final numbers in _extraNumbers.values) {
      final hit = numbers[cleaned];
      if (hit != null) return hit;
    }
    return null;
  }

  static (TrainLookupMatch?, List<MetroTrainSeries>) search(String cityId, String query) {
    if (cityId == 'SH') return MetroFleetDatabase.search(query);
    return MetroFleetDatabase.searchCatalog(seriesForCity(cityId), query, lookupAnyCity(query, cityId: cityId));
  }

  /// 明确标出同号异城，用户点选后才切换城市，避免在另一个城市误打卡。
  static Map<String, MetroTrainSeries> otherCities(String cityId, String query) {
    final q = MetroFleetDatabase.normalize(query);
    if (q.length < 3) return const {};
    final result = <String, MetroTrainSeries>{};
    for (final id in supportedFleetCities) {
      if (id == cityId) continue;
      final series =
          lookupAnyCity(q, cityId: id)?.series ??
          seriesForCity(id).where((s) => s.id == q || MetroFleetDatabase.normalize(s.modelCode) == q).firstOrNull;
      if (series != null) result[id] = series;
    }
    return result;
  }

  static Iterable<String> exampleNumbers(String cityId) {
    if (cityId == 'SH') return const ['1152', '0201', '0952', '14025', 'JC4001', 'T0105'];
    final series = seriesForCity(cityId);
    return {
      for (final s in series) s.trainNumbers.first,
      if (series.length == 1) ...[series.single.trainNumbers.last, series.single.modelCode],
    };
  }
}
