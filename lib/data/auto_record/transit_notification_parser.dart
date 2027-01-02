// 离线交通通知解析引擎（支持全国 10 大核心城市 3,778 站词典优先匹配 + 定位辅助消歧 + 微信/支付宝乘车码兼顾）：
// 适配小米澎湃 OS NFC/焦点通知、华为/OPPO/vivo/三星钱包、Metro大都会、微信/支付宝乘车码及 iOS 快捷指令。

import '../network/city_station_atlas.dart';
import '../network/metro_network.dart';

class AutoCaptureRawEvent {
  const AutoCaptureRawEvent({
    required this.timestamp,
    required this.packageName,
    required this.text,
    this.lat,
    this.lon,
    this.accuracy,
    this.isLocationPing = false,
  });

  final int timestamp;
  final String packageName;
  final String text;
  final double? lat;
  final double? lon;
  final double? accuracy;
  final bool isLocationPing;

  factory AutoCaptureRawEvent.fromMap(Map<Object?, Object?> raw) {
    final ts = raw['ts'];
    final lat = raw['lat'];
    final lon = raw['lon'];
    final acc = raw['acc'];
    final kind = raw['kind']?.toString();
    return AutoCaptureRawEvent(
      timestamp: ts is num ? ts.toInt() : DateTime.now().millisecondsSinceEpoch,
      packageName: (raw['pkg'] ?? '').toString(),
      text: (raw['text'] ?? '').toString(),
      lat: lat is num ? lat.toDouble() : null,
      lon: lon is num ? lon.toDouble() : null,
      accuracy: acc is num ? acc.toDouble() : null,
      isLocationPing: kind == 'loc',
    );
  }
}

enum ParsedTransitKind { metroEntry, metroExit, busRide, locationPing, ignored }

class ParsedTransitEvent {
  const ParsedTransitEvent({
    required this.kind,
    required this.timestamp,
    this.cityId = 'SH',
    this.originName,
    this.destName,
    this.deductedAmount,
    this.lat,
    this.lon,
    this.sourcePackage = '',
    this.rawSummary = '',
    this.fromLocation = false,
  });

  final ParsedTransitKind kind;
  final int timestamp;
  final String cityId;
  final String? originName;
  final String? destName;
  final double? deductedAmount;
  final double? lat;
  final double? lon;
  final String sourcePackage;
  final String rawSummary;
  final bool fromLocation;
}

class TransitNotificationParser {
  TransitNotificationParser(this.fullMap, [CityStationAtlas? atlas]) : atlas = atlas ?? CityStationAtlas.empty() {
    // 为上海 + 图集中其余城市分别构建「先长后短」的非重叠站名词典
    final shTerms = <(String, String)>[for (final st in fullMap.stations) (st.name, st.name)];
    const shAliases = <(String, String)>[
      ('浦东国际机场', '浦东1号2号航站楼'),
      ('浦东机场', '浦东1号2号航站楼'),
      ('虹桥T2', '虹桥2号航站楼'),
      ('虹桥T1', '虹桥1号航站楼'),
      ('虹桥机场T2', '虹桥2号航站楼'),
      ('虹桥机场T1', '虹桥1号航站楼'),
      ('上海站', '上海火车站'),
    ];
    for (final (alias, canonical) in shAliases) {
      if (fullMap.stationID(canonical) != null) shTerms.add((alias, canonical));
    }
    shTerms.sort((a, b) => b.$1.length.compareTo(a.$1.length));
    _termsByCity['SH'] = shTerms;

    for (final city in this.atlas.cities) {
      if (city.id == 'SH') continue;
      final terms = <(String, String)>[
        for (final st in city.stations)
          if (st.name.length >= 2) (st.name, st.name),
      ]..sort((a, b) => b.$1.length.compareTo(a.$1.length));
      _termsByCity[city.id] = terms;
    }
  }

  final MetroFullMapNetwork fullMap;
  final CityStationAtlas atlas;
  final Map<String, List<(String, String)>> _termsByCity = {};

  static final _balanceNoise = RegExp(r'(?:卡内)?余额[\s:：¥￥]*\d+(?:\.\d{1,2})?\s*元?');
  static final _lineNameNoise = RegExp(r'(?:轨道交通|地铁)?\s*(?:\d{1,2}|浦江|磁浮|金山|市域机场|S\d+)\s*(?:号线|线)');
  static final _amountWithCurrency = RegExp(r'(?:扣款|消费|实付|支付|付款|金额|票价|交易|扣除|支出)?[\s:：]*[¥￥]\s*(\d+(?:\.\d{1,2})?)');
  static final _amountWithYuan = RegExp(r'(?:扣款|消费|实付|支付|付款|金额|票价|交易|扣除|支出)?[\s:：]*(\d+(?:\.\d{1,2})?)\s*元');
  static final _paid = RegExp(r'(?:实付|实际扣款|实际支付|实扣|最终支付)(?:金额)?[\s:：¥￥]*(\d+(?:\.\d{1,2})?)(?![\d.])');
  static final _amountAfterVerb = RegExp(r'(?:扣款|消费|支付|付款|交易|扣除|支出)(?:金额|成功)?[\s:：¥￥]*(\d+(?:\.\d{1,2})?)(?![\d.])');
  static final _busRouteCue = RegExp(r'(?:\d{1,4}\s*路|公交车|上海公交|北京公交|广州公交|深圳公交|杭州公交|巴士|奉贤BRT|BRT|有轨电车)');
  static final _entryCue = RegExp(r'(?:行程进行中|进站成功|刷卡进站|已进站|乘车中|入站|进站[：:]|进站站点|进站站名)');
  static final _exitCue = RegExp(r'(?:出站|扣款|消费|实付|支付|付款|支出|交易成功|刷卡成功|行程结束|行程完成|已完成|结算)');
  static final _metroCue = RegExp(r'(?:地铁|轨道交通|轨交|申通|大都会|随申行|乘车码|磁浮|市域|进站|出站|行程进行中|羊城通|深圳通|天府通|京津冀|亿通行|杭州通|金陵通|苏e行|武汉通|渝畅行)');
  static final _explicitOrigin = RegExp(r'(?:进站|起点|出发|上车|从)[\s:：]*([^\s,，。；;→\-—到至]{2,14})');
  static final _explicitDest = RegExp(r'(?:出站|终点|到达|下车|到|至)[\s:：]*([^\s,，。；;→\-—]{2,14})');

  ParsedTransitEvent parse(AutoCaptureRawEvent raw) {
    final validFix =
        raw.lat != null &&
        raw.lon != null &&
        raw.lat!.abs() <= 90 &&
        raw.lon!.abs() <= 180 &&
        (raw.accuracy == null || (raw.accuracy! > 0 && raw.accuracy! <= 550));
    if (raw.isLocationPing && validFix) {
      final near = atlas.nearestStation(raw.lat!, raw.lon!, maxDistanceMeters: 550.0);
      if (near == null) {
        return ParsedTransitEvent(kind: ParsedTransitKind.ignored, timestamp: raw.timestamp, sourcePackage: raw.packageName);
      }
      return ParsedTransitEvent(
        kind: ParsedTransitKind.locationPing,
        timestamp: raw.timestamp,
        cityId: near.city.id,
        originName: near.station.name,
        lat: raw.lat,
        lon: raw.lon,
        sourcePackage: raw.packageName,
        rawSummary: '${near.city.name}·${near.station.name}（约${near.distanceMeters.round()}m）',
      );
    }

    final normalized = raw.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (normalized.isEmpty) {
      return ParsedTransitEvent(kind: ParsedTransitKind.ignored, timestamp: raw.timestamp, sourcePackage: raw.packageName);
    }
    if (RegExp(r'(?:支付|扣款|交易|进站|入站|出站|刷卡)\s*(?:失败|取消|异常|未完成)|退款|退票|撤销|余额不足|未扣款|待支付|待扣款|待付款|未出站|请出站|预计扣款|预计支付|预估车费|预计票价|行程规划|路线推荐')
        .hasMatch(normalized)) {
      return ParsedTransitEvent(kind: ParsedTransitKind.ignored, timestamp: raw.timestamp, sourcePackage: raw.packageName);
    }
    final summary = normalized.length > 110 ? '${normalized.substring(0, 110)}…' : normalized;
    final amount = _extractFareAmount(normalized);

    // 三级城市消歧：1) 通知显式城市/交通卡名 -> 2) 附带经纬度 -> 3) 双站联合命中（优先上海）
    final textCity = CityStationAtlas.detectCityFromText(normalized);
    final locCity = validFix ? atlas.detectCity(raw.lat!, raw.lon!)?.id : null;
    final preferredCity = textCity ?? locCity;

    final (matchedCity, stations) = _resolveCityAndStations(normalized, preferredCity);
    final effectiveCity = preferredCity ?? matchedCity ?? 'SH';

    // 若附带经纬度但通知缺站名，尝试用瞬时网络定位补出当前站（650m 内）
    final nearby = validFix ? atlas.nearestStation(raw.lat!, raw.lon!, maxDistanceMeters: 650.0, preferredCityId: preferredCity) : null;

    final nearFromLoc = nearby?.city.id == effectiveCity ? nearby : null;
    final isBus = _busRouteCue.hasMatch(normalized) && !normalized.contains('地铁') && !normalized.contains('出站');
    final hasExit = _exitCue.hasMatch(normalized);
    final hasEntry = _entryCue.hasMatch(normalized);
    final explicitExit = normalized.contains('出站') || normalized.contains('行程结束') || normalized.contains('行程完成');
    // "支付宝" and "微信支付" are source labels, not proof of a completed ride.
    if (!hasEntry && !isBus && !explicitExit && amount == null && !RegExp('结算成功|交易成功|扣款成功').hasMatch(normalized)) {
      return ParsedTransitEvent(kind: ParsedTransitKind.ignored, timestamp: raw.timestamp);
    }
    // Route alerts, suggested trips and incomplete entry messages are not payments.
    if (stations.length >= 2 && !isBus && (hasExit || amount != null) && (!hasEntry || amount != null || explicitExit)) {
      var origin = stations[0];
      var dest = stations.last;
      final labeled = _resolveLabeledPair(normalized, matchedCity ?? effectiveCity);
      if (labeled != null) {
        origin = labeled.$1;
        dest = labeled.$2;
      }
      if (labeled == null && stations.toSet().length > 2) {
        return ParsedTransitEvent(
          kind: ParsedTransitKind.metroExit,
          timestamp: raw.timestamp,
          cityId: effectiveCity,
          deductedAmount: amount,
          sourcePackage: raw.packageName,
          rawSummary: summary,
        );
      }
      if (origin != dest) {
        return ParsedTransitEvent(
          kind: ParsedTransitKind.metroExit,
          timestamp: raw.timestamp,
          cityId: matchedCity ?? effectiveCity,
          originName: origin,
          destName: dest,
          deductedAmount: amount,
          lat: raw.lat,
          lon: raw.lon,
          sourcePackage: raw.packageName,
          rawSummary: summary,
        );
      }
    }

    // 2) 公交车刷卡事件（如澎湃 OS 提示「公交车 扣款 2.00 元」或「1元」；避免误伤含地铁词通知）
    if (isBus && amount != null && amount >= 0.5 && amount <= 10.0) {
      return ParsedTransitEvent(
        kind: ParsedTransitKind.busRide,
        timestamp: raw.timestamp,
        cityId: effectiveCity,
        deductedAmount: amount,
        lat: raw.lat,
        lon: raw.lon,
        sourcePackage: raw.packageName,
        rawSummary: summary,
      );
    }

    // 3) 进站 / 行程进行中（若附带进站瞬时定位，即便通知只写了「行程进行中」也能立刻补出进站站名！）
    if (hasEntry && (amount == null || amount == 0) && !explicitExit) {
      return ParsedTransitEvent(
        kind: ParsedTransitKind.metroEntry,
        timestamp: raw.timestamp,
        cityId: nearFromLoc?.city.id ?? effectiveCity,
        originName: stations.isNotEmpty ? stations.first : nearFromLoc?.station.name,
        fromLocation: stations.isEmpty && nearFromLoc != null,
        lat: raw.lat,
        lon: raw.lon,
        sourcePackage: raw.packageName,
        rawSummary: summary,
      );
    }

    if (hasEntry && !explicitExit && stations.length == 1 && amount != null) {
      return ParsedTransitEvent(
        kind: ParsedTransitKind.metroExit,
        timestamp: raw.timestamp,
        cityId: effectiveCity,
        originName: stations.first,
        deductedAmount: amount,
        sourcePackage: raw.packageName,
        rawSummary: summary,
      );
    }

    // 4) 出站仅含 1 个地铁站名 + 扣款/出站词
    if (stations.length == 1 && (hasExit || (amount != null && _metroCue.hasMatch(normalized)))) {
      return ParsedTransitEvent(
        kind: ParsedTransitKind.metroExit,
        timestamp: raw.timestamp,
        cityId: matchedCity ?? effectiveCity,
        destName: stations.first,
        deductedAmount: amount,
        lat: raw.lat,
        lon: raw.lon,
        sourcePackage: raw.packageName,
        rawSummary: summary,
      );
    }

    // 5) 微信/支付宝乘车码或 Apple Pay 仅含「地铁/乘车码 + 金额」：若有瞬时定位则补出出站站，否则入待确认并推荐同价路线
    if (_metroCue.hasMatch(normalized) && amount != null && amount >= 1.5 && amount <= 40.0) {
      return ParsedTransitEvent(
        kind: ParsedTransitKind.metroExit,
        timestamp: raw.timestamp,
        cityId: nearFromLoc?.city.id ?? effectiveCity,
        destName: nearFromLoc?.station.name,
        fromLocation: nearFromLoc != null,
        deductedAmount: amount,
        lat: raw.lat,
        lon: raw.lon,
        sourcePackage: raw.packageName,
        rawSummary: summary,
      );
    }

    return ParsedTransitEvent(
      kind: ParsedTransitKind.ignored,
      timestamp: raw.timestamp,
      cityId: effectiveCity,
      sourcePackage: raw.packageName,
      rawSummary: summary,
    );
  }

  (String?, List<String>) _resolveCityAndStations(String text, String? preferredCity) {
    if (preferredCity != null && _termsByCity.containsKey(preferredCity)) {
      final hits = _extractStations(text, _termsByCity[preferredCity]!);
      return (preferredCity, hits);
    }
    // 优先检查上海双站匹配，再检查图集中其余城市的双站匹配（双站同时命中同一城市极高置信度）
    final shHits = _extractStations(text, _termsByCity['SH']!);
    if (shHits.length >= 2) return ('SH', shHits);

    String? bestCity;
    List<String> bestHits = shHits;
    if (shHits.isNotEmpty) bestCity = 'SH';

    for (final entry in _termsByCity.entries) {
      if (entry.key == 'SH' || entry.key == preferredCity) continue;
      final hits = _extractStations(text, entry.value);
      if (hits.length >= 2) return (entry.key, hits);
      if (hits.length > bestHits.length) {
        bestCity = entry.key;
        bestHits = hits;
      }
    }
    return (bestCity, bestHits);
  }

  double? _extractFareAmount(String text) {
    final cleaned = text.replaceAll(_balanceNoise, ' ');
    for (final re in [_paid, _amountAfterVerb, _amountWithCurrency, _amountWithYuan]) {
      final m = re.firstMatch(cleaned);
      if (m != null) {
        final v = double.tryParse(m.group(1)!);
        if (v != null && v >= 0 && v <= 50.0) return v;
      }
    }
    return null;
  }

  List<String> _extractStations(String text, List<(String, String)> terms) {
    final cleaned = text.replaceAll(_lineNameNoise, ' ');
    final occupied = List<bool>.filled(cleaned.length, false);
    final hits = <(int, String)>[];

    for (final (term, canonical) in terms) {
      var start = 0;
      while (true) {
        final idx = cleaned.indexOf(term, start);
        if (idx < 0) break;
        final end = idx + term.length;
        var clash = false;
        for (var i = idx; i < end; i++) {
          if (occupied[i]) {
            clash = true;
            break;
          }
        }
        if (!clash) {
          for (var i = idx; i < end; i++) {
            occupied[i] = true;
          }
          if (end < cleaned.length && cleaned[end] == '站') {
            occupied[end] = true;
          }
          hits.add((idx, canonical));
        }
        start = end;
      }
    }

    hits.sort((a, b) => a.$1.compareTo(b.$1));
    final unique = <String>[];
    for (final (_, name) in hits) {
      if (unique.isEmpty || unique.last != name) {
        unique.add(name);
      }
    }
    return unique;
  }

  (String, String)? _resolveLabeledPair(String text, String cityId) {
    final terms = _termsByCity[cityId];
    if (terms == null) return null;
    final om = _explicitOrigin.firstMatch(text);
    final dm = _explicitDest.firstMatch(text);
    if (om == null || dm == null) return null;
    final oHits = _extractStations(om.group(1)!, terms);
    final dHits = _extractStations(dm.group(1)!, terms);
    if (oHits.isEmpty || dHits.isEmpty || oHits.first == dHits.first) return null;
    return (oHits.first, dHits.first);
  }
}
