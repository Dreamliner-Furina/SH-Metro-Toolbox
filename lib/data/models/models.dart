// 数据模型：与旧版 Android（kotlinx.serialization）/ iOS（Codable）备份 JSON 完全互通。
// 日期字段统一以「Apple 参考纪元秒」写出，读入时兼容 Unix 毫秒、Unix 秒与 ISO-8601 字符串。

import 'dart:math' as math;

import 'package:uuid/uuid.dart';

import '../fleet/city_fleets.dart';

const _uuid = Uuid();
String newId() => _uuid.v4().toUpperCase();
int nowMillis() => DateTime.now().millisecondsSinceEpoch;

// MARK: - 日期编解码

const double _appleRefEpochSeconds = 978307200.0;

double encodeAppleDate(int millis) => millis / 1000.0 - _appleRefEpochSeconds;

int decodeAppleDate(Object? raw, {int? fallback}) {
  if (raw is num) {
    final n = raw.toDouble();
    if (n > 100000000000.0) return n.toInt();
    if (n > 1400000000.0) return (n * 1000.0).toInt();
    return ((n + _appleRefEpochSeconds) * 1000.0).toInt();
  }
  if (raw is String) {
    final asNum = double.tryParse(raw);
    if (asNum != null) return decodeAppleDate(asNum, fallback: fallback);
    final dt = DateTime.tryParse(raw);
    if (dt != null) return dt.millisecondsSinceEpoch;
  }
  return fallback ?? nowMillis();
}

int? decodeAppleDateOrNull(Object? raw) => raw == null ? null : decodeAppleDate(raw);

T _enumBy<T>(List<T> values, String Function(T) key, Object? raw, T fallback) {
  for (final v in values) {
    if (key(v) == raw) return v;
  }
  return fallback;
}

List<String> _strList(Object? raw) => raw is List ? raw.map((e) => e.toString()).toList() : <String>[];

int _int(Object? raw, int fallback) => raw is num ? raw.toInt() : (raw is String ? int.tryParse(raw) ?? fallback : fallback);
double _dbl(Object? raw, double fallback) => raw is num ? raw.toDouble() : (raw is String ? double.tryParse(raw) ?? fallback : fallback);
bool _bool(Object? raw, bool fallback) => raw is bool ? raw : fallback;
String _str(Object? raw, String fallback) => raw is String ? raw : fallback;
Map<String, dynamic> _map(Object? raw) => raw is Map ? raw.cast<String, dynamic>() : <String, dynamic>{};

// MARK: - 本地日历工具（与 java.time.LocalDate 语义一致）

DateTime localDate(int millis) {
  final d = DateTime.fromMillisecondsSinceEpoch(millis);
  return DateTime(d.year, d.month, d.day);
}

int daysBetween(DateTime a, DateTime b) => DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

// MARK: - 外观偏好（旧字段原样保留，保证旧备份可读）

enum AppColorSchemeMode {
  light('light', '浅色'),
  dark('dark', '深色'),
  system('system', '跟随系统');

  const AppColorSchemeMode(this.raw, this.title);
  final String raw;
  final String title;
}

enum RelayAccentPalette {
  relayBlack('relayBlack', '石墨', 0xFF3A3A3F),
  signalRed('signalRed', '申通红', 0xFFE3002A),
  signalGreen('signalGreen', '开通绿', 0xFF1A7F45),
  signalAmber('signalAmber', '琥珀', 0xFFC26A00),
  signalBlue('signalBlue', '调度蓝', 0xFF0A5FD8),
  maglevTeal('maglevTeal', '磁浮青', 0xFF00808E);

  const RelayAccentPalette(this.raw, this.title, this.seed);
  final String raw;
  final String title;
  final int seed;
}

enum RelayGridStyle {
  standard('standard'),
  subtle('subtle');

  const RelayGridStyle(this.raw);
  final String raw;
}

enum TrainLiveryPreference {
  line1('line1', '1号线 · 申通红'),
  line2('line2', '2号线 · 翡翠绿');

  const TrainLiveryPreference(this.raw, this.title);
  final String raw;
  final String title;
}

enum AutoRecordMode {
  auto('auto', '全自动'),
  semiAuto('semiAuto', '半自动');

  const AutoRecordMode(this.raw, this.title);
  final String raw;
  final String title;
}

class AppPreferences {
  const AppPreferences({
    this.colorScheme = AppColorSchemeMode.system,
    this.relayPalette = RelayAccentPalette.signalBlue,
    this.gridStyle = RelayGridStyle.standard,
    this.trainLivery = TrainLiveryPreference.line1,
    this.showHomeTrivia = true,
    this.multiCity = false,
    this.hapticEnabled = true,
    this.reduceMotion = false,
    this.personalized = true,
    this.neuralRanking = true,
    this.learnAfter = 0,
    this.autoPopAfterRideLog = true,
    this.autoRecordEnabled = false,
    this.autoRecordMode = AutoRecordMode.auto,
    this.autoRecordBusTransfer = true,
    this.autoLocationAssist = true,
    this.passiveLocationSensing = false,
    this.onboardingHintDismissed = false,
  });

  final AppColorSchemeMode colorScheme;
  final RelayAccentPalette relayPalette;
  final RelayGridStyle gridStyle; // 新 UI 不再读取，仅为兼容旧备份保留
  final TrainLiveryPreference trainLivery;
  final bool showHomeTrivia;
  final bool multiCity;
  final bool hapticEnabled;
  final bool reduceMotion;
  final bool personalized;
  final bool neuralRanking;
  final int learnAfter;
  final bool autoPopAfterRideLog;
  final bool autoRecordEnabled;
  final AutoRecordMode autoRecordMode;
  final bool autoRecordBusTransfer;
  final bool autoLocationAssist;
  final bool passiveLocationSensing;
  final bool onboardingHintDismissed;

  AppPreferences copyWith({
    AppColorSchemeMode? colorScheme,
    RelayAccentPalette? relayPalette,
    TrainLiveryPreference? trainLivery,
    bool? showHomeTrivia,
    bool? multiCity,
    bool? hapticEnabled,
    bool? reduceMotion,
    bool? personalized,
    bool? neuralRanking,
    int? learnAfter,
    bool? autoPopAfterRideLog,
    bool? autoRecordEnabled,
    AutoRecordMode? autoRecordMode,
    bool? autoRecordBusTransfer,
    bool? autoLocationAssist,
    bool? passiveLocationSensing,
    bool? onboardingHintDismissed,
  }) => AppPreferences(
    colorScheme: colorScheme ?? this.colorScheme,
    relayPalette: relayPalette ?? this.relayPalette,
    gridStyle: gridStyle,
    trainLivery: trainLivery ?? this.trainLivery,
    showHomeTrivia: showHomeTrivia ?? this.showHomeTrivia,
    multiCity: multiCity ?? this.multiCity,
    hapticEnabled: hapticEnabled ?? this.hapticEnabled,
    reduceMotion: reduceMotion ?? this.reduceMotion,
    personalized: personalized ?? this.personalized,
    neuralRanking: neuralRanking ?? this.neuralRanking,
    learnAfter: learnAfter ?? this.learnAfter,
    autoPopAfterRideLog: autoPopAfterRideLog ?? this.autoPopAfterRideLog,
    autoRecordEnabled: autoRecordEnabled ?? this.autoRecordEnabled,
    autoRecordMode: autoRecordMode ?? this.autoRecordMode,
    autoRecordBusTransfer: autoRecordBusTransfer ?? this.autoRecordBusTransfer,
    autoLocationAssist: autoLocationAssist ?? this.autoLocationAssist,
    passiveLocationSensing: passiveLocationSensing ?? this.passiveLocationSensing,
    onboardingHintDismissed: onboardingHintDismissed ?? this.onboardingHintDismissed,
  );

  Map<String, dynamic> toJson() => {
    'designStyle': 'dispatchPanel',
    'colorScheme': colorScheme.raw,
    'relayPalette': relayPalette.raw,
    'gridStyle': gridStyle.raw,
    'trainLivery': trainLivery.raw,
    'showHomeTrivia': showHomeTrivia,
    'multiCity': multiCity,
    'hapticEnabled': hapticEnabled,
    'reduceMotion': reduceMotion,
    'personalized': personalized,
    'neuralRanking': neuralRanking,
    'learnAfter': learnAfter,
    'autoPopAfterRideLog': autoPopAfterRideLog,
    'autoRecordEnabled': autoRecordEnabled,
    'autoRecordMode': autoRecordMode.raw,
    'autoRecordBusTransfer': autoRecordBusTransfer,
    'autoLocationAssist': autoLocationAssist,
    'passiveLocationSensing': passiveLocationSensing,
    'onboardingHintDismissed': onboardingHintDismissed,
  };

  factory AppPreferences.fromJson(Object? raw) {
    final j = _map(raw);
    return AppPreferences(
      colorScheme: _enumBy(AppColorSchemeMode.values, (e) => e.raw, j['colorScheme'], AppColorSchemeMode.system),
      relayPalette: _enumBy(RelayAccentPalette.values, (e) => e.raw, j['relayPalette'], RelayAccentPalette.signalBlue),
      gridStyle: _enumBy(RelayGridStyle.values, (e) => e.raw, j['gridStyle'], RelayGridStyle.standard),
      trainLivery: _enumBy(TrainLiveryPreference.values, (e) => e.raw, j['trainLivery'], TrainLiveryPreference.line1),
      showHomeTrivia: _bool(j['showHomeTrivia'], true),
      multiCity: _bool(j['multiCity'], false),
      hapticEnabled: _bool(j['hapticEnabled'], true),
      reduceMotion: _bool(j['reduceMotion'], false),
      personalized: _bool(j['personalized'], true),
      neuralRanking: _bool(j['neuralRanking'], true),
      learnAfter: _int(j['learnAfter'], 0),
      autoPopAfterRideLog: _bool(j['autoPopAfterRideLog'], true),
      autoRecordEnabled: _bool(j['autoRecordEnabled'], false),
      autoRecordMode: _enumBy(AutoRecordMode.values, (e) => e.raw, j['autoRecordMode'], AutoRecordMode.auto),
      autoRecordBusTransfer: _bool(j['autoRecordBusTransfer'], true),
      autoLocationAssist: _bool(j['autoLocationAssist'], true),
      passiveLocationSensing: _bool(j['passiveLocationSensing'], false),
      onboardingHintDismissed: _bool(j['onboardingHintDismissed'], false),
    );
  }
}

/// 自动记录捕获到的待确认行程（半自动模式、缺站名降级或定位隧道推测）。
class PendingAutoRide {
  PendingAutoRide({
    String? id,
    int? timestamp,
    this.cityId = 'SH',
    this.originName,
    this.destName,
    this.deductedAmount,
    this.hasBusBefore = false,
    this.hasBusAfter = false,
    this.busFare = 2.0,
    this.sourcePackage = '',
    this.rawSummary = '',
    this.isLocationInferred = false,
  }) : id = id ?? newId(),
       timestamp = timestamp ?? nowMillis();

  final String id;
  final int timestamp;
  final String cityId;
  final String? originName;
  final String? destName;
  final double? deductedAmount;
  final bool hasBusBefore;
  final bool hasBusAfter;
  final double busFare;
  final String sourcePackage;
  final String rawSummary;
  final bool isLocationInferred;

  bool get isComplete => originName != null && destName != null && originName!.isNotEmpty && destName!.isNotEmpty && originName != destName;

  PendingAutoRide copyWith({
    String? cityId,
    String? originName,
    String? destName,
    double? deductedAmount,
    bool? hasBusBefore,
    bool? hasBusAfter,
    double? busFare,
    bool? isLocationInferred,
  }) => PendingAutoRide(
    id: id,
    timestamp: timestamp,
    cityId: cityId ?? this.cityId,
    originName: originName ?? this.originName,
    destName: destName ?? this.destName,
    deductedAmount: deductedAmount ?? this.deductedAmount,
    hasBusBefore: hasBusBefore ?? this.hasBusBefore,
    hasBusAfter: hasBusAfter ?? this.hasBusAfter,
    busFare: busFare ?? this.busFare,
    sourcePackage: sourcePackage,
    rawSummary: rawSummary,
    isLocationInferred: isLocationInferred ?? this.isLocationInferred,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'timestamp': encodeAppleDate(timestamp),
    'cityId': cityId,
    'originName': originName,
    'destName': destName,
    'deductedAmount': deductedAmount,
    'hasBusBefore': hasBusBefore,
    'hasBusAfter': hasBusAfter,
    'busFare': busFare,
    'sourcePackage': sourcePackage,
    'rawSummary': rawSummary,
    'isLocationInferred': isLocationInferred,
  };

  factory PendingAutoRide.fromJson(Object? raw) {
    final j = _map(raw);
    return PendingAutoRide(
      id: _str(j['id'], newId()),
      timestamp: decodeAppleDate(j['timestamp']),
      cityId: _str(j['cityId'], 'SH'),
      originName: j['originName'] is String ? j['originName'] as String : null,
      destName: j['destName'] is String ? j['destName'] as String : null,
      deductedAmount: j['deductedAmount'] is num ? (j['deductedAmount'] as num).toDouble() : null,
      hasBusBefore: _bool(j['hasBusBefore'], false),
      hasBusAfter: _bool(j['hasBusAfter'], false),
      busFare: _dbl(j['busFare'], 2.0),
      sourcePackage: _str(j['sourcePackage'], ''),
      rawSummary: _str(j['rawSummary'], ''),
      isLocationInferred: _bool(j['isLocationInferred'], false),
    );
  }
}

/// 跨重启保存的轻量自动记录上下文：正在进行的地铁进站 + 最近一次公交刷卡 + 被动定位最近站（用于隧道失星复星推断）。
class AutoCaptureContext {
  const AutoCaptureContext({
    this.inferredEntry = false,
    this.busCityId,
    this.activeEntryCityId,
    this.activeEntryStation,
    this.activeEntryAt,
    this.lastBusTapAt,
    this.lastBusFare,
    this.lastLocCityId,
    this.lastLocStation,
    this.lastLocAt,
  });

  final bool inferredEntry;
  final String? busCityId;
  final String? activeEntryCityId;
  final String? activeEntryStation;
  final int? activeEntryAt;
  final int? lastBusTapAt;
  final double? lastBusFare;
  final String? lastLocCityId;
  final String? lastLocStation;
  final int? lastLocAt;

  Map<String, dynamic> toJson() => {
    'inferredEntry': inferredEntry,
    'busCityId': busCityId,
    'activeEntryCityId': activeEntryCityId,
    'activeEntryStation': activeEntryStation,
    'activeEntryAt': activeEntryAt == null ? null : encodeAppleDate(activeEntryAt!),
    'lastBusTapAt': lastBusTapAt == null ? null : encodeAppleDate(lastBusTapAt!),
    'lastBusFare': lastBusFare,
    'lastLocCityId': lastLocCityId,
    'lastLocStation': lastLocStation,
    'lastLocAt': lastLocAt == null ? null : encodeAppleDate(lastLocAt!),
  };

  factory AutoCaptureContext.fromJson(Object? raw) {
    final j = _map(raw);
    return AutoCaptureContext(
      inferredEntry: _bool(j['inferredEntry'], false),
      busCityId: j['busCityId'] is String ? j['busCityId'] as String : null,
      activeEntryCityId: j['activeEntryCityId'] is String ? j['activeEntryCityId'] as String : null,
      activeEntryStation: j['activeEntryStation'] is String ? j['activeEntryStation'] as String : null,
      activeEntryAt: decodeAppleDateOrNull(j['activeEntryAt']),
      lastBusTapAt: decodeAppleDateOrNull(j['lastBusTapAt']),
      lastBusFare: j['lastBusFare'] is num ? (j['lastBusFare'] as num).toDouble() : null,
      lastLocCityId: j['lastLocCityId'] is String ? j['lastLocCityId'] as String : null,
      lastLocStation: j['lastLocStation'] is String ? j['lastLocStation'] as String : null,
      lastLocAt: decodeAppleDateOrNull(j['lastLocAt']),
    );
  }
}

// MARK: - 次卡与计费枚举

enum MetroPassTier {
  p35('p35', 35, 190.0, 0xFFE67E22),
  p45('p45', 45, 210.0, 0xFF1F8A4C),
  p60('p60', 60, 270.0, 0xFF7B3FA0),
  p90('p90', 90, 390.0, 0xFFD6336C);

  const MetroPassTier(this.raw, this.rides, this.price, this.tint);
  final String raw;
  final int rides;
  final double price;
  final int tint;

  String get displayName => '$rides次卡';
  String get shortName => '$rides次';
  double get fullUnitPrice => price / rides;
}

enum PassInputMode {
  station('按起止站'),
  manual('自定义均价');

  const PassInputMode(this.label);
  final String label;
}

enum BusTransferMode {
  none('无公交'),
  perTrip('按单次通勤'),
  monthly('按每月次数');

  const BusTransferMode(this.label);
  final String label;
}

enum OverflowStrategy {
  regular('常规补差'),
  rebuy('续购最优');

  const OverflowStrategy(this.label);
  final String label;
}

// MARK: - 已购次卡与乘车记录

class PurchasedMetroPass {
  PurchasedMetroPass({this.isRegistered = false, this.totalRides = 45, this.price = 210.0, int? activationDate, this.validDays = 30})
    : activationDate = activationDate ?? nowMillis();

  final bool isRegistered;
  final int totalRides;
  final double price;
  final int activationDate;
  final int validDays;

  PurchasedMetroPass copyWith({bool? isRegistered, int? totalRides, double? price, int? activationDate, int? validDays}) =>
      PurchasedMetroPass(
        isRegistered: isRegistered ?? this.isRegistered,
        totalRides: totalRides ?? this.totalRides,
        price: price ?? this.price,
        activationDate: activationDate ?? this.activationDate,
        validDays: validDays ?? this.validDays,
      );

  DateTime get activationLocalDate => localDate(activationDate);
  DateTime get expirationLocalDate {
    final a = activationLocalDate;
    return DateTime(a.year, a.month, a.day + (math.max(1, validDays) - 1));
  }

  int get expirationDateMillis => expirationLocalDate.millisecondsSinceEpoch;

  int daysUntilActivation([int? now]) {
    final diff = daysBetween(activationLocalDate, localDate(now ?? nowMillis()));
    return math.max(0, -diff);
  }

  int remainingDays([int? now]) {
    final diff = daysBetween(activationLocalDate, localDate(now ?? nowMillis()));
    if (diff < 0) return math.max(1, validDays);
    return math.max(0, math.max(1, validDays) - diff);
  }

  bool isExpired([int? now]) => isRegistered && remainingDays(now) == 0;

  String statusText([int? now]) {
    if (!isRegistered) return '待登记';
    final until = daysUntilActivation(now);
    if (until > 0) return '$until天后生效';
    if (remainingDays(now) == 0) return '已过期';
    return '生效中';
  }

  static double suggestedPrice(int rides) => switch (rides) {
    35 => 190.0,
    45 => 210.0,
    60 => 270.0,
    90 => 390.0,
    _ => math.max(1.0, rides * 4.5).roundToDouble(),
  };

  Map<String, dynamic> toJson() => {
    'isRegistered': isRegistered,
    'totalRides': totalRides,
    'price': price,
    'activationDate': encodeAppleDate(activationDate),
    'validDays': validDays,
  };

  factory PurchasedMetroPass.fromJson(Object? raw) {
    final j = _map(raw);
    return PurchasedMetroPass(
      isRegistered: _bool(j['isRegistered'], false),
      totalRides: _int(j['totalRides'], 45),
      price: _dbl(j['price'], 210.0),
      activationDate: decodeAppleDate(j['activationDate']),
      validDays: _int(j['validDays'], 30),
    );
  }
}

class PassRideRecord {
  PassRideRecord({
    String? id,
    int? date,
    this.cityId = 'SH',
    required this.originName,
    required this.destName,
    required this.singleFare,
    this.syntheticReturn = false,
    this.hasBusBefore = false,
    this.hasBusAfter = false,
    this.busFare = 2.0,
    this.actualLineNames = const [],
    this.viaStationNames = const [],
  }) : id = id ?? newId(),
       date = date ?? nowMillis();

  final String id;
  final int date;
  final String cityId;
  final String originName;
  final String destName;
  final int singleFare;
  final bool syntheticReturn;
  final bool hasBusBefore;
  final bool hasBusAfter;
  final double busFare;
  final List<String> actualLineNames;
  final List<String> viaStationNames;

  int get busSegmentCount => (hasBusBefore ? 1 : 0) + (hasBusAfter ? 1 : 0);

  String? get busTransferBadge {
    if (hasBusBefore && hasBusAfter) return '前后公交 -¥2';
    if (hasBusBefore) return '前段公交 -¥1';
    if (hasBusAfter) return '后段公交 -¥1';
    return null;
  }

  PassRideRecord copyWith({
    int? date,
    String? cityId,
    String? originName,
    String? destName,
    int? singleFare,
    bool? hasBusBefore,
    bool? hasBusAfter,
    double? busFare,
    List<String>? actualLineNames,
    List<String>? viaStationNames,
  }) => PassRideRecord(
    id: id,
    date: date ?? this.date,
    cityId: cityId ?? this.cityId,
    originName: originName ?? this.originName,
    destName: destName ?? this.destName,
    singleFare: singleFare ?? this.singleFare,
    syntheticReturn: syntheticReturn && (date == null || date == this.date),
    hasBusBefore: hasBusBefore ?? this.hasBusBefore,
    hasBusAfter: hasBusAfter ?? this.hasBusAfter,
    busFare: busFare ?? this.busFare,
    actualLineNames: actualLineNames ?? this.actualLineNames,
    viaStationNames: viaStationNames ?? this.viaStationNames,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'date': encodeAppleDate(date),
    if (cityId != 'SH') 'cityId': cityId,
    'originName': originName,
    'destName': destName,
    'singleFare': singleFare,
    if (syntheticReturn) 'syntheticReturn': true,
    'hasBusBefore': hasBusBefore,
    'hasBusAfter': hasBusAfter,
    'busFare': busFare,
    'actualLineNames': actualLineNames,
    'viaStationNames': viaStationNames,
  };

  factory PassRideRecord.fromJson(Object? raw) {
    final j = _map(raw);
    return PassRideRecord(
      id: _str(j['id'], newId()),
      date: decodeAppleDate(j['date']),
      cityId: _str(j['cityId'], 'SH'),
      originName: _str(j['originName'], ''),
      destName: _str(j['destName'], ''),
      singleFare: _int(j['singleFare'], 3),
      syntheticReturn: _bool(j['syntheticReturn'], false),
      hasBusBefore: _bool(j['hasBusBefore'], false),
      hasBusAfter: _bool(j['hasBusAfter'], false),
      busFare: _dbl(j['busFare'], 2.0),
      actualLineNames: _strList(j['actualLineNames']),
      viaStationNames: _strList(j['viaStationNames']),
    );
  }
}

class TrainCheckInRecord {
  TrainCheckInRecord({
    this.cityId = 'SH',
    required this.trainNumber,
    required this.modelCode,
    required this.lineName,
    this.rideCount = 1,
    int? firstRiddenAt,
    int? lastRiddenAt,
    this.note = '',
  }) : firstRiddenAt = firstRiddenAt ?? nowMillis(),
       lastRiddenAt = lastRiddenAt ?? nowMillis();

  final String cityId;
  final String trainNumber;
  final String modelCode;
  final String lineName;
  final int rideCount;
  final int firstRiddenAt;
  final int lastRiddenAt;
  final String note;

  TrainCheckInRecord copyWith({String? modelCode, String? lineName, int? rideCount, int? lastRiddenAt, String? note}) => TrainCheckInRecord(
    cityId: cityId,
    trainNumber: trainNumber,
    modelCode: modelCode ?? this.modelCode,
    lineName: lineName ?? this.lineName,
    rideCount: rideCount ?? this.rideCount,
    firstRiddenAt: firstRiddenAt,
    lastRiddenAt: lastRiddenAt ?? this.lastRiddenAt,
    note: note ?? this.note,
  );

  Map<String, dynamic> toJson() => {
    'cityId': cityId,
    'trainNumber': trainNumber,
    'modelCode': modelCode,
    'lineName': lineName,
    'rideCount': rideCount,
    'firstRiddenAt': encodeAppleDate(firstRiddenAt),
    'lastRiddenAt': encodeAppleDate(lastRiddenAt),
    'note': note,
  };

  factory TrainCheckInRecord.fromJson(Object? raw) {
    final j = _map(raw);
    return TrainCheckInRecord(
      cityId: _str(j['cityId'], CityFleetDatabase.cityForModel(_str(j['modelCode'], ''))),
      trainNumber: _str(j['trainNumber'], ''),
      modelCode: _str(j['modelCode'], ''),
      lineName: _str(j['lineName'], ''),
      rideCount: _int(j['rideCount'], 1),
      firstRiddenAt: decodeAppleDate(j['firstRiddenAt']),
      lastRiddenAt: decodeAppleDate(j['lastRiddenAt']),
      note: _str(j['note'], ''),
    );
  }
}

class ArchivedMetroPass {
  ArchivedMetroPass({
    String? id,
    required this.title,
    this.note = '',
    required this.totalRides,
    required this.usedRides,
    required this.price,
    required this.activationDate,
    required this.expirationDate,
    required this.validDays,
    int? archivedAt,
    required this.passBusCashCost,
    required this.normalMetroTotal,
    required this.normalTotalWithBus,
    required this.netSavingsVsPass,
    required this.isBrokenEven,
    this.visitedStationNames = const [],
    this.riddenLineNames = const [],
    this.checkedSegmentKeys = const [],
    this.rideLogs = const [],
  }) : id = id ?? newId(),
       archivedAt = archivedAt ?? nowMillis();

  final String id;
  final String title;
  final String note;
  final int totalRides;
  final int usedRides;
  final double price;
  final int activationDate;
  final int expirationDate;
  final int validDays;
  final int archivedAt;
  final double passBusCashCost;
  final double normalMetroTotal;
  final double normalTotalWithBus;
  final double netSavingsVsPass;
  final bool isBrokenEven;
  final List<String> visitedStationNames;
  final List<String> riddenLineNames;
  final List<String> checkedSegmentKeys;
  final List<PassRideRecord> rideLogs;

  double get passTotalWithBus => price + passBusCashCost;

  String get periodText {
    final s = localDate(activationDate);
    final e = localDate(expirationDate);
    String two(int v) => v.toString().padLeft(2, '0');
    final sStr = '${s.year.toString().padLeft(4, '0')}.${two(s.month)}.${two(s.day)}';
    final eStr = s.year == e.year ? '${two(e.month)}.${two(e.day)}' : '${e.year}.${two(e.month)}.${two(e.day)}';
    return '$sStr – $eStr';
  }

  ArchivedMetroPass copyWith({String? title, String? note, List<String>? visitedStationNames, List<String>? riddenLineNames}) =>
      ArchivedMetroPass(
        id: id,
        title: title ?? this.title,
        note: note ?? this.note,
        totalRides: totalRides,
        usedRides: usedRides,
        price: price,
        activationDate: activationDate,
        expirationDate: expirationDate,
        validDays: validDays,
        archivedAt: archivedAt,
        passBusCashCost: passBusCashCost,
        normalMetroTotal: normalMetroTotal,
        normalTotalWithBus: normalTotalWithBus,
        netSavingsVsPass: netSavingsVsPass,
        isBrokenEven: isBrokenEven,
        visitedStationNames: visitedStationNames ?? this.visitedStationNames,
        riddenLineNames: riddenLineNames ?? this.riddenLineNames,
        checkedSegmentKeys: checkedSegmentKeys,
        rideLogs: rideLogs,
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'note': note,
    'totalRides': totalRides,
    'usedRides': usedRides,
    'price': price,
    'activationDate': encodeAppleDate(activationDate),
    'expirationDate': encodeAppleDate(expirationDate),
    'validDays': validDays,
    'archivedAt': encodeAppleDate(archivedAt),
    'passBusCashCost': passBusCashCost,
    'normalMetroTotal': normalMetroTotal,
    'normalTotalWithBus': normalTotalWithBus,
    'netSavingsVsPass': netSavingsVsPass,
    'isBrokenEven': isBrokenEven,
    'visitedStationNames': visitedStationNames,
    'riddenLineNames': riddenLineNames,
    'checkedSegmentKeys': checkedSegmentKeys,
    'rideLogs': rideLogs.map((e) => e.toJson()).toList(),
  };

  factory ArchivedMetroPass.fromJson(Object? raw) {
    final j = _map(raw);
    return ArchivedMetroPass(
      id: _str(j['id'], newId()),
      title: _str(j['title'], '留存卡'),
      note: _str(j['note'], ''),
      totalRides: _int(j['totalRides'], 0),
      usedRides: _int(j['usedRides'], 0),
      price: _dbl(j['price'], 0),
      activationDate: decodeAppleDate(j['activationDate']),
      expirationDate: decodeAppleDate(j['expirationDate']),
      validDays: _int(j['validDays'], 30),
      archivedAt: decodeAppleDate(j['archivedAt']),
      passBusCashCost: _dbl(j['passBusCashCost'], 0),
      normalMetroTotal: _dbl(j['normalMetroTotal'], 0),
      normalTotalWithBus: _dbl(j['normalTotalWithBus'], 0),
      netSavingsVsPass: _dbl(j['netSavingsVsPass'], 0),
      isBrokenEven: _bool(j['isBrokenEven'], false),
      visitedStationNames: _strList(j['visitedStationNames']),
      riddenLineNames: _strList(j['riddenLineNames']),
      checkedSegmentKeys: _strList(j['checkedSegmentKeys']),
      rideLogs: (j['rideLogs'] is List ? j['rideLogs'] as List : const []).map(PassRideRecord.fromJson).toList(),
    );
  }
}

String formatYuan(double value) => (value.roundToDouble() - value).abs() < 0.001 ? value.toStringAsFixed(0) : value.toStringAsFixed(1);

enum SavedPlaceKind {
  home('home', '家'),
  work('work', '公司'),
  school('school', '学校'),
  custom('custom', '常去');

  const SavedPlaceKind(this.raw, this.defaultLabel);
  final String raw;
  final String defaultLabel;
}

/// 用户主动设定的常去地点（家 / 公司 / 学校 / 自定义）：直接提升首页一键查路与 AMIE 冷启动预测命中率。
class SavedStationPlace {
  SavedStationPlace({
    String? id,
    required this.kind,
    String? label,
    required this.stationName,
    int? updatedAt,
  }) : id = id ?? newId(),
       label = (label == null || label.trim().isEmpty) ? kind.defaultLabel : label.trim(),
       updatedAt = updatedAt ?? nowMillis();

  final String id;
  final SavedPlaceKind kind;
  final String label;
  final String stationName;
  final int updatedAt;

  SavedStationPlace copyWith({SavedPlaceKind? kind, String? label, String? stationName, int? updatedAt}) => SavedStationPlace(
    id: id,
    kind: kind ?? this.kind,
    label: label ?? this.label,
    stationName: stationName ?? this.stationName,
    updatedAt: updatedAt ?? nowMillis(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.raw,
    'label': label,
    'stationName': stationName,
    'updatedAt': encodeAppleDate(updatedAt),
  };

  factory SavedStationPlace.fromJson(Object? raw) {
    final j = _map(raw);
    final kind = _enumBy(SavedPlaceKind.values, (e) => e.raw, j['kind'], SavedPlaceKind.custom);
    return SavedStationPlace(
      id: _str(j['id'], newId()),
      kind: kind,
      label: _str(j['label'], kind.defaultLabel),
      stationName: _str(j['stationName'], ''),
      updatedAt: decodeAppleDate(j['updatedAt']),
    );
  }
}

/// 端侧持久化长期出行记忆（突破 96 笔滑动窗口与次卡归档限制，永不遗忘跨月/跨年稳定习惯）。
class LongTermMobilityMemory {
  const LongTermMobilityMemory({
    this.totalAbsorbedTrips = 0,
    this.odWeights = const {},
    this.slotDestWeights = const {},
    this.semanticKindWeights = const {},
    this.lastUpdatedAt,
  });

  final int totalAbsorbedTrips;
  /// 持久化有界 OD 频次权重：`"起点|终点" -> 衰减累计次数`（上限 120 条）
  final Map<String, double> odWeights;
  /// 时段节律长期目的地权重：`"$workday|$bucket" -> {stationName: weight}`（workday 0/1, bucket 0..3）
  final Map<String, Map<String, double>> slotDestWeights;
  /// 用户个人长期业态偏好权重：`semanticKindRaw -> weight`（如 commercial / hub / tech / university）
  final Map<String, double> semanticKindWeights;
  final int? lastUpdatedAt;

  bool get isEmpty => totalAbsorbedTrips == 0 && odWeights.isEmpty && slotDestWeights.isEmpty;

  /// 归一化后的长期业态偏好（总和 1.0，供站点语义探索层调制）
  Map<String, double> get normalizedSemanticAffinity {
    if (semanticKindWeights.isEmpty) return const {};
    final tot = semanticKindWeights.values.fold<double>(0.0, (a, b) => a + b);
    if (tot <= 1e-6) return const {};
    return {for (final e in semanticKindWeights.entries) e.key: e.value / tot};
  }

  Map<String, dynamic> toJson() => {
    'totalAbsorbedTrips': totalAbsorbedTrips,
    'odWeights': odWeights,
    'slotDestWeights': slotDestWeights,
    'semanticKindWeights': semanticKindWeights,
    'lastUpdatedAt': lastUpdatedAt == null ? null : encodeAppleDate(lastUpdatedAt!),
  };

  factory LongTermMobilityMemory.fromJson(Object? raw) {
    final j = _map(raw);
    Map<String, double> dblMap(Object? m) {
      if (m is! Map) return const {};
      final out = <String, double>{};
      m.forEach((k, v) {
        if (k is String && v is num && v.toDouble().isFinite && v.toDouble() > 0) {
          out[k] = v.toDouble();
        }
      });
      return out;
    }

    final slots = <String, Map<String, double>>{};
    final rawSlots = j['slotDestWeights'];
    if (rawSlots is Map) {
      rawSlots.forEach((k, v) {
        if (k is String) {
          final inner = dblMap(v);
          if (inner.isNotEmpty) slots[k] = inner;
        }
      });
    }
    return LongTermMobilityMemory(
      totalAbsorbedTrips: _int(j['totalAbsorbedTrips'], 0),
      odWeights: dblMap(j['odWeights']),
      slotDestWeights: slots,
      semanticKindWeights: dblMap(j['semanticKindWeights']),
      lastUpdatedAt: decodeAppleDateOrNull(j['lastUpdatedAt']),
    );
  }
}

class SavedCommuteProfile {
  SavedCommuteProfile({
    String? id,
    required this.name,
    required this.passInputMode,
    required this.passOriginName,
    required this.passDestName,
    required this.passFareOffset,
    required this.manualFare,
    required this.monthlyRides,
    required this.overflowStrategy,
    required this.busMode,
    required this.busPerTrip,
    required this.busMonthlyCount,
    required this.busFare,
    int? updatedAt,
  }) : id = id ?? newId(),
       updatedAt = updatedAt ?? nowMillis();

  final String id;
  final String name;
  final PassInputMode passInputMode;
  final String passOriginName;
  final String passDestName;
  final int passFareOffset;
  final double manualFare;
  final int monthlyRides;
  final OverflowStrategy overflowStrategy;
  final BusTransferMode busMode;
  final double busPerTrip;
  final int busMonthlyCount;
  final double busFare;
  final int updatedAt;

  String get routeLabel => passInputMode == PassInputMode.station ? '$passOriginName ↔ $passDestName' : '自定义均价 ¥${formatYuan(manualFare)}';

  String get busShortLabel => switch (busMode) {
    BusTransferMode.none => '无公交',
    BusTransferMode.perTrip => busPerTrip >= 2.0 ? '往返公交接驳' : '单程公交接驳',
    BusTransferMode.monthly => '月换乘 $busMonthlyCount 次',
  };

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'passInputMode': passInputMode.label,
    'passOriginName': passOriginName,
    'passDestName': passDestName,
    'passFareOffset': passFareOffset,
    'manualFare': manualFare,
    'monthlyRides': monthlyRides,
    'overflowStrategy': overflowStrategy.label,
    'busMode': busMode.label,
    'busPerTrip': busPerTrip,
    'busMonthlyCount': busMonthlyCount,
    'busFare': busFare,
    'updatedAt': encodeAppleDate(updatedAt),
  };

  factory SavedCommuteProfile.fromJson(Object? raw) {
    final j = _map(raw);
    return SavedCommuteProfile(
      id: _str(j['id'], newId()),
      name: _str(j['name'], '方案'),
      passInputMode: _enumBy(PassInputMode.values, (e) => e.label, j['passInputMode'], PassInputMode.station),
      passOriginName: _str(j['passOriginName'], '人民广场'),
      passDestName: _str(j['passDestName'], '张江高科'),
      passFareOffset: _int(j['passFareOffset'], 0),
      manualFare: _dbl(j['manualFare'], 6.0),
      monthlyRides: _int(j['monthlyRides'], 44),
      overflowStrategy: _enumBy(OverflowStrategy.values, (e) => e.label, j['overflowStrategy'], OverflowStrategy.regular),
      busMode: _enumBy(BusTransferMode.values, (e) => e.label, j['busMode'], BusTransferMode.none),
      busPerTrip: _dbl(j['busPerTrip'], 1.0),
      busMonthlyCount: _int(j['busMonthlyCount'], 44),
      busFare: _dbl(j['busFare'], 2.0),
      updatedAt: decodeAppleDate(j['updatedAt']),
    );
  }
}

class RecentFareQuery {
  RecentFareQuery({
    String? id,
    required this.originName,
    required this.destName,
    this.fareOffset = 0,
    this.suggestible = true,
    int? queriedAt,
  }) : id = id ?? newId(),
       queriedAt = queriedAt ?? nowMillis();

  final String id;
  final String originName;
  final String destName;
  final int fareOffset;
  final int queriedAt;
  final bool suggestible;

  RecentFareQuery revised({int? offset, bool? eligible}) => RecentFareQuery(
    id: id,
    originName: originName,
    destName: destName,
    fareOffset: offset ?? fareOffset,
    queriedAt: queriedAt,
    suggestible: eligible ?? suggestible,
  );

  String get routeKey => '$originName|$destName';

  Map<String, dynamic> toJson() => {
    'id': id,
    'originName': originName,
    'destName': destName,
    'fareOffset': fareOffset,
    'queriedAt': encodeAppleDate(queriedAt),
    if (!suggestible) 'suggestible': false,
  };

  factory RecentFareQuery.fromJson(Object? raw) {
    final j = _map(raw);
    return RecentFareQuery(
      id: _str(j['id'], newId()),
      originName: _str(j['originName'], ''),
      destName: _str(j['destName'], ''),
      fareOffset: _int(j['fareOffset'], 0),
      queriedAt: decodeAppleDate(j['queriedAt']),
      suggestible: _bool(j['suggestible'], true),
    );
  }
}

class MonthlyPassSnapshot {
  MonthlyPassSnapshot({
    String? id,
    required this.title,
    required this.routeSummary,
    required this.baseFare,
    required this.monthlyRides,
    required this.busSummary,
    required this.bestPlanTitle,
    required this.bestCost,
    required this.regularCost,
    required this.savings,
    int? createdAt,
  }) : id = id ?? newId(),
       createdAt = createdAt ?? nowMillis();

  final String id;
  final String title;
  final String routeSummary;
  final double baseFare;
  final int monthlyRides;
  final String busSummary;
  final String bestPlanTitle;
  final double bestCost;
  final double regularCost;
  final double savings;
  final int createdAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'routeSummary': routeSummary,
    'baseFare': baseFare,
    'monthlyRides': monthlyRides,
    'busSummary': busSummary,
    'bestPlanTitle': bestPlanTitle,
    'bestCost': bestCost,
    'regularCost': regularCost,
    'savings': savings,
    'createdAt': encodeAppleDate(createdAt),
  };

  factory MonthlyPassSnapshot.fromJson(Object? raw) {
    final j = _map(raw);
    return MonthlyPassSnapshot(
      id: _str(j['id'], newId()),
      title: _str(j['title'], ''),
      routeSummary: _str(j['routeSummary'], ''),
      baseFare: _dbl(j['baseFare'], 0),
      monthlyRides: _int(j['monthlyRides'], 0),
      busSummary: _str(j['busSummary'], ''),
      bestPlanTitle: _str(j['bestPlanTitle'], ''),
      bestCost: _dbl(j['bestCost'], 0),
      regularCost: _dbl(j['regularCost'], 0),
      savings: _dbl(j['savings'], 0),
      createdAt: decodeAppleDate(j['createdAt']),
    );
  }
}

class MetroPersistedData {
  MetroPersistedData({
    this.calcOriginName = '人民广场',
    this.calcDestName = '张江高科',
    this.calcFareOffset = 0,
    this.passInputMode = PassInputMode.station,
    this.passOriginName = '人民广场',
    this.passDestName = '张江高科',
    this.passFareOffset = 0,
    this.manualFare = 6.0,
    this.monthlyRides = 44,
    this.overflowStrategy = OverflowStrategy.regular,
    this.busMode = BusTransferMode.none,
    this.busPerTrip = 1.0,
    this.busMonthlyCount = 44,
    this.busFare = 2.0,
    this.savedProfiles = const [],
    this.savedPlaces = const [],
    this.longTermMemory = const LongTermMobilityMemory(),
    this.pinnedRoutes = const [],
    this.recentQueries = const [],
    this.passSnapshots = const [],
    PurchasedMetroPass? purchasedPass,
    this.rideLogs = const [],
    this.needsFootprintMigration = false,
    this.checkedInSegments = const [],
    this.checkedInStations = const [],
    this.currentPassCheckedSegments = const [],
    this.archivedPasses = const [],
    this.trainCheckIns = const [],
    this.pendingAutoRides = const [],
    this.autoCaptureContext = const AutoCaptureContext(),
    this.preferences = const AppPreferences(),
    this.lastSavedAt,
  }) : purchasedPass = purchasedPass ?? PurchasedMetroPass();

  final String calcOriginName;
  final String calcDestName;
  final int calcFareOffset;
  final PassInputMode passInputMode;
  final String passOriginName;
  final String passDestName;
  final int passFareOffset;
  final double manualFare;
  final int monthlyRides;
  final OverflowStrategy overflowStrategy;
  final BusTransferMode busMode;
  final double busPerTrip;
  final int busMonthlyCount;
  final double busFare;
  final List<SavedCommuteProfile> savedProfiles;
  final List<SavedStationPlace> savedPlaces;
  final LongTermMobilityMemory longTermMemory;
  final List<RecentFareQuery> pinnedRoutes;
  final List<RecentFareQuery> recentQueries;
  final List<MonthlyPassSnapshot> passSnapshots;
  final PurchasedMetroPass purchasedPass;
  final List<PassRideRecord> rideLogs;
  final bool needsFootprintMigration;
  final List<String> checkedInSegments;
  final List<String> checkedInStations;
  final List<String> currentPassCheckedSegments;
  final List<ArchivedMetroPass> archivedPasses;
  final List<TrainCheckInRecord> trainCheckIns;
  final List<PendingAutoRide> pendingAutoRides;
  final AutoCaptureContext autoCaptureContext;
  final AppPreferences preferences;
  final int? lastSavedAt;

  MetroPersistedData copyWith({
    String? calcOriginName,
    String? calcDestName,
    int? calcFareOffset,
    PassInputMode? passInputMode,
    String? passOriginName,
    String? passDestName,
    int? passFareOffset,
    double? manualFare,
    int? monthlyRides,
    OverflowStrategy? overflowStrategy,
    BusTransferMode? busMode,
    double? busPerTrip,
    int? busMonthlyCount,
    double? busFare,
    List<SavedCommuteProfile>? savedProfiles,
    List<SavedStationPlace>? savedPlaces,
    LongTermMobilityMemory? longTermMemory,
    List<RecentFareQuery>? pinnedRoutes,
    List<RecentFareQuery>? recentQueries,
    List<MonthlyPassSnapshot>? passSnapshots,
    PurchasedMetroPass? purchasedPass,
    List<PassRideRecord>? rideLogs,
    List<String>? checkedInSegments,
    List<String>? checkedInStations,
    List<String>? currentPassCheckedSegments,
    List<ArchivedMetroPass>? archivedPasses,
    List<TrainCheckInRecord>? trainCheckIns,
    List<PendingAutoRide>? pendingAutoRides,
    AutoCaptureContext? autoCaptureContext,
    AppPreferences? preferences,
    int? lastSavedAt,
  }) => MetroPersistedData(
    calcOriginName: calcOriginName ?? this.calcOriginName,
    calcDestName: calcDestName ?? this.calcDestName,
    calcFareOffset: calcFareOffset ?? this.calcFareOffset,
    passInputMode: passInputMode ?? this.passInputMode,
    passOriginName: passOriginName ?? this.passOriginName,
    passDestName: passDestName ?? this.passDestName,
    passFareOffset: passFareOffset ?? this.passFareOffset,
    manualFare: manualFare ?? this.manualFare,
    monthlyRides: monthlyRides ?? this.monthlyRides,
    overflowStrategy: overflowStrategy ?? this.overflowStrategy,
    busMode: busMode ?? this.busMode,
    busPerTrip: busPerTrip ?? this.busPerTrip,
    busMonthlyCount: busMonthlyCount ?? this.busMonthlyCount,
    busFare: busFare ?? this.busFare,
    savedProfiles: savedProfiles ?? this.savedProfiles,
    savedPlaces: savedPlaces ?? this.savedPlaces,
    longTermMemory: longTermMemory ?? this.longTermMemory,
    pinnedRoutes: pinnedRoutes ?? this.pinnedRoutes,
    recentQueries: recentQueries ?? this.recentQueries,
    passSnapshots: passSnapshots ?? this.passSnapshots,
    purchasedPass: purchasedPass ?? this.purchasedPass,
    rideLogs: rideLogs ?? this.rideLogs,
    checkedInSegments: checkedInSegments ?? this.checkedInSegments,
    checkedInStations: checkedInStations ?? this.checkedInStations,
    currentPassCheckedSegments: currentPassCheckedSegments ?? this.currentPassCheckedSegments,
    archivedPasses: archivedPasses ?? this.archivedPasses,
    trainCheckIns: trainCheckIns ?? this.trainCheckIns,
    pendingAutoRides: pendingAutoRides ?? this.pendingAutoRides,
    autoCaptureContext: autoCaptureContext ?? this.autoCaptureContext,
    preferences: preferences ?? this.preferences,
    lastSavedAt: lastSavedAt ?? this.lastSavedAt,
  );

  Map<String, dynamic> toJson() => {
    'calcOriginName': calcOriginName,
    'calcDestName': calcDestName,
    'calcFareOffset': calcFareOffset,
    'passInputMode': passInputMode.label,
    'passOriginName': passOriginName,
    'passDestName': passDestName,
    'passFareOffset': passFareOffset,
    'manualFare': manualFare,
    'monthlyRides': monthlyRides,
    'overflowStrategy': overflowStrategy.label,
    'busMode': busMode.label,
    'busPerTrip': busPerTrip,
    'busMonthlyCount': busMonthlyCount,
    'busFare': busFare,
    'savedProfiles': savedProfiles.map((e) => e.toJson()).toList(),
    'savedPlaces': savedPlaces.map((e) => e.toJson()).toList(),
    'longTermMemory': longTermMemory.toJson(),
    'pinnedRoutes': pinnedRoutes.map((e) => e.toJson()).toList(),
    'recentQueries': recentQueries.map((e) => e.toJson()).toList(),
    'passSnapshots': passSnapshots.map((e) => e.toJson()).toList(),
    'purchasedPass': purchasedPass.toJson(),
    'rideLogs': rideLogs.map((e) => e.toJson()).toList(),
    'checkedInSegments': checkedInSegments,
    'checkedInStations': checkedInStations,
    'currentPassCheckedSegments': currentPassCheckedSegments,
    'archivedPasses': archivedPasses.map((e) => e.toJson()).toList(),
    'trainCheckIns': trainCheckIns.map((e) => e.toJson()).toList(),
    'pendingAutoRides': pendingAutoRides.map((e) => e.toJson()).toList(),
    'autoCaptureContext': autoCaptureContext.toJson(),
    'preferences': preferences.toJson(),
    'lastSavedAt': lastSavedAt == null ? null : encodeAppleDate(lastSavedAt!),
  };

  factory MetroPersistedData.fromJson(Object? raw) {
    final j = _map(raw);
    List<T> list<T>(String k, T Function(Object?) f) => j[k] is List ? (j[k] as List).map(f).toList() : <T>[];
    return MetroPersistedData(
      calcOriginName: _str(j['calcOriginName'], '人民广场'),
      calcDestName: _str(j['calcDestName'], '张江高科'),
      calcFareOffset: _int(j['calcFareOffset'], 0),
      passInputMode: _enumBy(PassInputMode.values, (e) => e.label, j['passInputMode'], PassInputMode.station),
      passOriginName: _str(j['passOriginName'], '人民广场'),
      passDestName: _str(j['passDestName'], '张江高科'),
      passFareOffset: _int(j['passFareOffset'], 0),
      manualFare: _dbl(j['manualFare'], 6.0),
      monthlyRides: _int(j['monthlyRides'], 44),
      overflowStrategy: _enumBy(OverflowStrategy.values, (e) => e.label, j['overflowStrategy'], OverflowStrategy.regular),
      busMode: _enumBy(BusTransferMode.values, (e) => e.label, j['busMode'], BusTransferMode.none),
      busPerTrip: _dbl(j['busPerTrip'], 1.0),
      busMonthlyCount: _int(j['busMonthlyCount'], 44),
      busFare: _dbl(j['busFare'], 2.0),
      savedProfiles: list('savedProfiles', SavedCommuteProfile.fromJson),
      savedPlaces: list('savedPlaces', SavedStationPlace.fromJson).where((p) => p.stationName.isNotEmpty).toList(),
      longTermMemory: LongTermMobilityMemory.fromJson(j['longTermMemory']),
      pinnedRoutes: list('pinnedRoutes', RecentFareQuery.fromJson),
      recentQueries: list('recentQueries', RecentFareQuery.fromJson),
      passSnapshots: list('passSnapshots', MonthlyPassSnapshot.fromJson),
      purchasedPass: j.containsKey('purchasedPass') ? PurchasedMetroPass.fromJson(j['purchasedPass']) : null,
      rideLogs: list('rideLogs', PassRideRecord.fromJson),
      needsFootprintMigration: !j.containsKey('checkedInSegments'),
      checkedInSegments: _strList(j['checkedInSegments']),
      checkedInStations: _strList(j['checkedInStations']),
      currentPassCheckedSegments: _strList(j['currentPassCheckedSegments']),
      archivedPasses: list('archivedPasses', ArchivedMetroPass.fromJson),
      trainCheckIns: list('trainCheckIns', TrainCheckInRecord.fromJson),
      pendingAutoRides: list('pendingAutoRides', PendingAutoRide.fromJson),
      autoCaptureContext: AutoCaptureContext.fromJson(j['autoCaptureContext']),
      preferences: AppPreferences.fromJson(j['preferences']),
      lastSavedAt: decodeAppleDateOrNull(j['lastSavedAt']),
    );
  }
}

class MetroBackup {
  MetroBackup({this.formatVersion = currentFormatVersion, int? exportedAt, required this.data}) : exportedAt = exportedAt ?? nowMillis();

  static const currentFormatVersion = 1;
  static const fileName = '申通工具箱备份.json';
  static const maxBytes = 10000000;

  final int formatVersion;
  final int exportedAt;
  final MetroPersistedData data;

  Map<String, dynamic> toJson() => {'formatVersion': formatVersion, 'exportedAt': encodeAppleDate(exportedAt), 'data': data.toJson()};

  factory MetroBackup.fromJson(Object? raw) {
    final j = _map(raw);
    if (!j.containsKey('data')) throw const FormatException('这不是有效的申通工具箱备份文件。');
    return MetroBackup(
      formatVersion: _int(j['formatVersion'], 0),
      exportedAt: decodeAppleDate(j['exportedAt']),
      data: MetroPersistedData.fromJson(j['data']),
    );
  }
}

class MetroBackupSummary {
  const MetroBackupSummary({
    required this.exportedAt,
    required this.purchasedPassText,
    required this.rideLogCount,
    required this.commuteRouteText,
    required this.monthlyRides,
    required this.busSummaryText,
    required this.savedProfileCount,
    required this.recentQueryCount,
    required this.passSnapshotCount,
    required this.checkedSegmentCount,
    this.checkedStationCount = 0,
    required this.archivedPassCount,
    required this.trainCheckInCount,
    this.fileSizeBytes,
  });

  final int exportedAt;
  final String purchasedPassText;
  final int rideLogCount;
  final String commuteRouteText;
  final int monthlyRides;
  final String busSummaryText;
  final int savedProfileCount;
  final int recentQueryCount;
  final int passSnapshotCount;
  final int checkedSegmentCount;
  final int checkedStationCount;
  final int archivedPassCount;
  final int trainCheckInCount;
  final int? fileSizeBytes;

  String get overviewText =>
      '乘车 $rideLogCount 次 · 线路打卡 $checkedSegmentCount 段${checkedStationCount > 0 ? ' / 单站 $checkedStationCount 站' : ''} · 车辆打卡 $trainCheckInCount 列 · 留存卡 $archivedPassCount 张';

  factory MetroBackupSummary.from(MetroBackup backup, [int? fileSizeBytes]) {
    final d = backup.data;
    return MetroBackupSummary(
      exportedAt: backup.exportedAt,
      purchasedPassText: d.purchasedPass.isRegistered
          ? '${d.purchasedPass.totalRides}次卡 · ¥${formatYuan(d.purchasedPass.price)}'
          : '未登记已购次卡',
      rideLogCount: d.rideLogs.length,
      commuteRouteText: d.passInputMode == PassInputMode.station
          ? '${d.passOriginName} ↔ ${d.passDestName}'
          : '自定义均价 ¥${formatYuan(d.manualFare)}',
      monthlyRides: d.monthlyRides,
      busSummaryText: switch (d.busMode) {
        BusTransferMode.none => '未启用公交接驳',
        BusTransferMode.perTrip => d.busPerTrip >= 2.0 ? '往返公交换乘（每次 2 段）' : '单程公交换乘（每次 1 段）',
        BusTransferMode.monthly => '按月公交换乘 ${d.busMonthlyCount} 次',
      },
      savedProfileCount: d.savedProfiles.length,
      recentQueryCount: d.recentQueries.length,
      passSnapshotCount: d.passSnapshots.length,
      checkedSegmentCount: d.checkedInSegments.length,
      checkedStationCount: d.checkedInStations.length,
      archivedPassCount: d.archivedPasses.length,
      trainCheckInCount: d.trainCheckIns.length,
      fileSizeBytes: fileSizeBytes,
    );
  }
}

// MARK: - 计算输出模型

class RegularCostBreakdown {
  const RegularCostBreakdown({
    required this.total,
    required this.metroCost,
    required this.busCost,
    required this.busRaw,
    required this.transferSaved,
    required this.effectiveBusTransfers,
    required this.metroAfterTransfer,
  });
  static const zero = RegularCostBreakdown(
    total: 0,
    metroCost: 0,
    busCost: 0,
    busRaw: 0,
    transferSaved: 0,
    effectiveBusTransfers: 0,
    metroAfterTransfer: 0,
  );

  final double total;
  final double metroCost;
  final double busCost;
  final double busRaw;
  final double transferSaved;
  final double effectiveBusTransfers;
  final double metroAfterTransfer;
}

class PlanEvaluation {
  const PlanEvaluation({
    required this.id,
    required this.tier,
    required this.title,
    required this.shortTitle,
    required this.subtitle,
    required this.tint,
    required this.total,
    required this.metroCost,
    required this.busCost,
    required this.transferSaved,
    required this.overflowMetroCost,
    required this.unitCost,
    required this.breakEvenRides,
    required this.detailNote,
  });

  final String id;
  final MetroPassTier? tier;
  final String title;
  final String shortTitle;
  final String subtitle;
  final int tint;
  final double total;
  final double metroCost;
  final double busCost;
  final double transferSaved;
  final double overflowMetroCost;
  final double unitCost;
  final int? breakEvenRides;
  final String detailNote;
}

class CommuteEvaluationSummary {
  const CommuteEvaluationSummary({
    required this.plans,
    required this.bestPlan,
    required this.regularPlan,
    required this.regularBreakdown,
    required this.rawTotal,
    required this.busActive,
  });

  final List<PlanEvaluation> plans;
  final PlanEvaluation bestPlan;
  final PlanEvaluation regularPlan;
  final RegularCostBreakdown regularBreakdown;
  final double rawTotal;
  final bool busActive;

  double get savingsVsRegular => math.max(0.0, regularPlan.total - bestPlan.total);
  double get annualSavingsVsRegular => savingsVsRegular * 12.0;
}

class PriceHikeComparison {
  const PriceHikeComparison({
    required this.oldTotal,
    required this.newRegularTotal,
    required this.newBestTotal,
    required this.hedgedAmount,
    required this.hedgePercent,
    required this.netDelta,
  });

  final double oldTotal;
  final double newRegularTotal;
  final double newBestTotal;
  final double hedgedAmount;
  final int hedgePercent;
  final double netDelta;
}

class PurchasedPassUsageSummary {
  const PurchasedPassUsageSummary({
    required this.totalRides,
    required this.usedRides,
    required this.remainingRides,
    required this.overflowRides,
    required this.remainingDays,
    required this.validDays,
    required this.passPrice,
    required this.passBusCashCost,
    required this.rawMetroTotal,
    required this.normalMetroTotal,
    required this.normalBusTotal,
    required this.normalTotalWithBus,
    required this.beforeTransferSaved,
    required this.afterTransferSaved,
    required this.monthDiscountSaved,
    required this.effectivePassRecovered,
    required this.perRideNormalMetro,
  });

  final int totalRides;
  final int usedRides;
  final int remainingRides;
  final int overflowRides;
  final int remainingDays;
  final int validDays;
  final double passPrice;
  final double passBusCashCost;
  final double rawMetroTotal;
  final double normalMetroTotal;
  final double normalBusTotal;
  final double normalTotalWithBus;
  final double beforeTransferSaved;
  final double afterTransferSaved;
  final double monthDiscountSaved;
  final double effectivePassRecovered;
  final Map<String, double> perRideNormalMetro;

  double get totalTransferSaved => beforeTransferSaved + afterTransferSaved;
  bool get hasBusTransfers => passBusCashCost > 0.001;
  double get passTotalWithBus => passPrice + passBusCashCost;
  double get netSavingsVsPass => effectivePassRecovered - passPrice;
  bool get isBrokenEven => effectivePassRecovered >= passPrice && passPrice > 0;
  double get breakEvenProgress => passPrice > 0 ? (effectivePassRecovered / passPrice).clamp(0.0, 1.0) : 0.0;
  double get ridesProgress => totalRides > 0 ? (usedRides / totalRides).clamp(0.0, 1.0) : 0.0;
}

class MetroFootprintSummary {
  const MetroFootprintSummary({
    required this.checkedSegmentCount,
    required this.totalSegmentCount,
    required this.checkedDistanceKm,
    required this.totalDistanceKm,
    required this.visitedStationIDs,
    this.manualStationIDs = const {},
    required this.riddenLineIDs,
    required this.completedLineIDs,
  });

  final int checkedSegmentCount;
  final int totalSegmentCount;
  final double checkedDistanceKm;
  final double totalDistanceKm;
  final Set<int> visitedStationIDs;
  final Set<int> manualStationIDs;
  final Set<int> riddenLineIDs;
  final Set<int> completedLineIDs;

  double get segmentProgress => totalSegmentCount > 0 ? (checkedSegmentCount / totalSegmentCount).clamp(0.0, 1.0) : 0.0;
}
