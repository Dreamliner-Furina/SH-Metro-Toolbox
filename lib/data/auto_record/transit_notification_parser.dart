// 离线交通通知解析引擎（基于上海 435 站词典优先匹配，零联网、不依赖死板句式）：
// 适配小米澎湃 OS NFC 交通卡/焦点通知、华为/OPPO/vivo/三星钱包、Metro大都会、支付宝/微信及 iOS 快捷指令。

import '../network/metro_network.dart';

class AutoCaptureRawEvent {
  const AutoCaptureRawEvent({
    required this.timestamp,
    required this.packageName,
    required this.text,
  });

  final int timestamp;
  final String packageName;
  final String text;

  factory AutoCaptureRawEvent.fromMap(Map<Object?, Object?> raw) {
    final ts = raw['ts'];
    return AutoCaptureRawEvent(
      timestamp: ts is num ? ts.toInt() : DateTime.now().millisecondsSinceEpoch,
      packageName: (raw['pkg'] ?? '').toString(),
      text: (raw['text'] ?? '').toString(),
    );
  }
}

enum ParsedTransitKind { metroEntry, metroExit, busRide, ignored }

class ParsedTransitEvent {
  const ParsedTransitEvent({
    required this.kind,
    required this.timestamp,
    this.originName,
    this.destName,
    this.deductedAmount,
    this.sourcePackage = '',
    this.rawSummary = '',
  });

  final ParsedTransitKind kind;
  final int timestamp;
  final String? originName;
  final String? destName;
  final double? deductedAmount;
  final String sourcePackage;
  final String rawSummary;
}

class TransitNotificationParser {
  TransitNotificationParser(this.fullMap) {
    final terms = <(String, String)>[];
    for (final st in fullMap.stations) {
      terms.add((st.name, st.name));
    }
    const aliasPairs = <(String, String)>[
      ('浦东国际机场', '浦东1号2号航站楼'),
      ('浦东机场', '浦东1号2号航站楼'),
      ('虹桥T2', '虹桥2号航站楼'),
      ('虹桥T1', '虹桥1号航站楼'),
      ('虹桥机场T2', '虹桥2号航站楼'),
      ('虹桥机场T1', '虹桥1号航站楼'),
      ('上海站', '上海火车站'),
    ];
    for (final (alias, canonical) in aliasPairs) {
      if (fullMap.stationID(canonical) != null) {
        terms.add((alias, canonical));
      }
    }
    terms.sort((a, b) => b.$1.length.compareTo(a.$1.length));
    _stationTerms = terms;
  }

  final MetroFullMapNetwork fullMap;
  late final List<(String, String)> _stationTerms;

  static final _balanceNoise = RegExp(r'(?:卡内)?余额[\s:：¥￥]*\d+(?:\.\d{1,2})?\s*元?');
  static final _lineNameNoise = RegExp(r'(?:轨道交通|地铁)?\s*(?:\d{1,2}|浦江|磁浮|金山|市域机场)\s*(?:号线|线)');
  static final _amountWithCurrency = RegExp(r'(?:扣款|消费|实付|支付|金额|票价|交易|扣除)?[\s:：]*[¥￥]\s*(\d+(?:\.\d{1,2})?)');
  static final _amountWithYuan = RegExp(r'(?:扣款|消费|实付|支付|金额|票价|交易|扣除)?[\s:：]*(\d+(?:\.\d{1,2})?)\s*元');
  static final _amountAfterVerb = RegExp(r'(?:扣款|消费|实付|支付|交易|扣除)[\s:：¥￥]*(\d+(?:\.\d{1,2})?)');
  static final _busRouteCue = RegExp(r'(?:\d{1,4}\s*路|公交车|上海公交|巴士|奉贤BRT|BRT|有轨电车)');
  static final _entryCue = RegExp(r'(?:行程进行中|进站成功|刷卡进站|已进站|乘车中|入站)');
  static final _exitCue = RegExp(r'(?:出站|扣款|消费|实付|支付|交易成功|刷卡成功|行程结束|已完成|结算)');
  static final _metroCue = RegExp(r'(?:地铁|轨道交通|轨交|申通|大都会|磁浮|市域|进站|出站|行程进行中)');
  static final _explicitOrigin = RegExp(r'(?:进站|起点|出发|上车|从)[\s:：]*([^\s,，。；;→\-—到至]{2,14})');
  static final _explicitDest = RegExp(r'(?:出站|终点|到达|下车|到|至)[\s:：]*([^\s,，。；;→\-—]{2,14})');

  ParsedTransitEvent parse(AutoCaptureRawEvent raw) {
    final normalized = raw.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (normalized.isEmpty) {
      return ParsedTransitEvent(kind: ParsedTransitKind.ignored, timestamp: raw.timestamp, sourcePackage: raw.packageName);
    }
    final summary = normalized.length > 110 ? '${normalized.substring(0, 110)}…' : normalized;
    final amount = _extractFareAmount(normalized);
    final stations = _extractStations(normalized);

    // 1) 明确命中 2 个及以上地铁站：直接按起讫站生成地铁出站完成事件
    if (stations.length >= 2) {
      var origin = stations[0];
      var dest = stations[1];
      // 若文案把“出站”写在“进站”前面（如「出站：世纪大道，进站：人民广场」），按标签语义纠正顺序
      final labeled = _resolveLabeledPair(normalized);
      if (labeled != null) {
        origin = labeled.$1;
        dest = labeled.$2;
      }
      if (origin != dest) {
        return ParsedTransitEvent(
          kind: ParsedTransitKind.metroExit,
          timestamp: raw.timestamp,
          originName: origin,
          destName: dest,
          deductedAmount: amount,
          sourcePackage: raw.packageName,
          rawSummary: summary,
        );
      }
    }

    // 2) 公交车刷卡事件（如澎湃 OS 提示「公交车 扣款 2.00 元」或「1元」；避免误伤含地铁关键词的通知）
    final isBus = _busRouteCue.hasMatch(normalized) && !normalized.contains('地铁') && !normalized.contains('出站');
    if (isBus && amount != null && amount >= 0.5 && amount <= 10.0) {
      return ParsedTransitEvent(
        kind: ParsedTransitKind.busRide,
        timestamp: raw.timestamp,
        deductedAmount: amount,
        sourcePackage: raw.packageName,
        rawSummary: summary,
      );
    }

    // 3) 进站 / 行程进行中（无明确出站扣款金额，或仅 0~1 个站名且含进站词）
    final hasEntry = _entryCue.hasMatch(normalized);
    final hasExit = _exitCue.hasMatch(normalized);
    if (hasEntry && (amount == null || amount == 0) && !normalized.contains('出站')) {
      return ParsedTransitEvent(
        kind: ParsedTransitKind.metroEntry,
        timestamp: raw.timestamp,
        originName: stations.isNotEmpty ? stations.first : null,
        sourcePackage: raw.packageName,
        rawSummary: summary,
      );
    }

    // 4) 出站仅含 1 个地铁站名 + 扣款/出站关键词（可与 4 小时内进站缓存配对）
    if (stations.length == 1 && (amount != null || hasExit)) {
      return ParsedTransitEvent(
        kind: ParsedTransitKind.metroExit,
        timestamp: raw.timestamp,
        destName: stations.first,
        deductedAmount: amount,
        sourcePackage: raw.packageName,
        rawSummary: summary,
      );
    }

    // 5) 含强上海地铁语义 + 合理扣款金额（>= 1.5 元，含满 90 折/公交优惠后的最低实付），缺站名则进入待补全队列
    if (_metroCue.hasMatch(normalized) && amount != null && amount >= 1.5 && amount <= 40.0) {
      return ParsedTransitEvent(
        kind: ParsedTransitKind.metroExit,
        timestamp: raw.timestamp,
        deductedAmount: amount,
        sourcePackage: raw.packageName,
        rawSummary: summary,
      );
    }

    return ParsedTransitEvent(
      kind: ParsedTransitKind.ignored,
      timestamp: raw.timestamp,
      sourcePackage: raw.packageName,
      rawSummary: summary,
    );
  }

  /// 提取扣款金额，先剔除「余额 xx 元」避免把卡内余额误当票价。
  double? _extractFareAmount(String text) {
    final cleaned = text.replaceAll(_balanceNoise, ' ');
    for (final re in [_amountAfterVerb, _amountWithCurrency, _amountWithYuan]) {
      final m = re.firstMatch(cleaned);
      if (m != null) {
        final v = double.tryParse(m.group(1)!);
        if (v != null && v >= 0 && v <= 50.0) return v;
      }
    }
    return null;
  }

  /// 基于 435 站词典按原文先后顺序提取非重叠站名（先长后短匹配，防子串抢占）。
  List<String> _extractStations(String text) {
    final cleaned = text.replaceAll(_lineNameNoise, ' ');
    final occupied = List<bool>.filled(cleaned.length, false);
    final hits = <(int, String)>[];

    for (final (term, canonical) in _stationTerms) {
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
          // 顺便吞掉紧跟的「站」字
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

  (String, String)? _resolveLabeledPair(String text) {
    final om = _explicitOrigin.firstMatch(text);
    final dm = _explicitDest.firstMatch(text);
    if (om == null || dm == null) return null;
    final oHits = _extractStations(om.group(1)!);
    final dHits = _extractStations(dm.group(1)!);
    if (oHits.isEmpty || dHits.isEmpty) return null;
    if (oHits.first == dHits.first) return null;
    return (oHits.first, dHits.first);
  }
}
