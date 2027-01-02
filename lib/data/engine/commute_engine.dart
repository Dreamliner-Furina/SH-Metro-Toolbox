// 计费 / 次卡追踪 / 全路网打卡 / 备份序列化引擎。
// 与旧版 Kotlin CommuteEngine.kt（及 iOS CommuteStore）数学与行为逐行一致，任何改动都必须同步单测。

import 'dart:convert';
import 'dart:math' as math;

import '../fleet/fleet_database.dart';
import '../models/models.dart';
import '../network/metro_network.dart';

class RideMilestoneSummary {
  const RideMilestoneSummary({
    required this.totalRides,
    required this.totalDistanceKm,
    required this.visitedStationCount,
    required this.riddenLineNames,
    required this.currentMonthSpend,
  });
  final int totalRides;
  final double totalDistanceKm;
  final int visitedStationCount;
  final List<String> riddenLineNames;
  final double currentMonthSpend;

  double get monthDiscountProgress => (currentMonthSpend / 90.0).clamp(0.0, 1.0);
  bool get monthDiscountTriggered => currentMonthSpend >= 90.0;
}

class PassCostResult {
  const PassCostResult(this.total, this.metroCost, this.busCost, this.overflowMetroCost);
  final double total;
  final double metroCost;
  final double busCost;
  final double overflowMetroCost;
}

String _f1(double v) => v.toStringAsFixed(1);
String _f0(double v) => v.toStringAsFixed(0);

class CommuteEngine {
  CommuteEngine(this.network, this.fullMap);

  final MetroCompactNetwork network;
  final MetroFullMapNetwork fullMap;

  // MARK: - 路线与票价

  MetroRouteResult? calcRoute(MetroPersistedData d) {
    final o = network.stationID(d.calcOriginName);
    final t = network.stationID(d.calcDestName);
    if (o == null || t == null) return null;
    return network.shortestRoute(o, t);
  }

  int calcEffectiveFare(MetroPersistedData d) => _adjustedFare(calcRoute(d), d.calcFareOffset);

  int _adjustedFare(MetroRouteResult? route, int offset) => route == null || route.stops == 0 ? 0 : math.max(3, route.fare2026 + offset);

  MetroRouteResult? passRoute(MetroPersistedData d) {
    final o = network.stationID(d.passOriginName);
    final t = network.stationID(d.passDestName);
    if (o == null || t == null || o == t) return null;
    return network.shortestRoute(o, t);
  }

  double passEffectiveFare(MetroPersistedData d) =>
      d.passInputMode == PassInputMode.station ? _adjustedFare(passRoute(d), d.passFareOffset).toDouble() : d.manualFare.clamp(3.0, 20.0);

  bool isBusActive(MetroPersistedData d) => switch (d.busMode) {
    BusTransferMode.none => false,
    BusTransferMode.perTrip => d.busPerTrip > 0.0,
    BusTransferMode.monthly => d.busMonthlyCount > 0,
  };

  String passRouteTitle(MetroPersistedData d) =>
      d.passInputMode == PassInputMode.station ? '${d.passOriginName} ↔ ${d.passDestName}' : '自定义均价 ¥${formatYuan(passEffectiveFare(d))}/次';

  String busModeSummary(MetroPersistedData d) {
    if (!isBusActive(d)) return '无公交接驳';
    final fare = d.busFare.toInt();
    switch (d.busMode) {
      case BusTransferMode.none:
        return '无公交接驳';
      case BusTransferMode.perTrip:
        if (d.busPerTrip == 0.5) return '单程接驳 0.5次/趟 · ¥$fare公交';
        if (d.busPerTrip == 1.0) return '单端往返 1次/趟 · ¥$fare公交';
        if (d.busPerTrip == 2.0) return '两端接驳 2次/趟 · ¥$fare公交';
        return '每趟 ${formatYuan(d.busPerTrip)} 次 · ¥$fare公交';
      case BusTransferMode.monthly:
        return '每月 ${d.busMonthlyCount} 次换乘 · ¥$fare公交';
    }
  }

  // MARK: - 2026.12.01 官方计费公式

  double effectiveBusTransfers(MetroPersistedData d, int rides) {
    if (rides <= 0) return 0;
    return switch (d.busMode) {
      BusTransferMode.none => 0.0,
      BusTransferMode.perTrip => math.min(2.0 * rides, math.max(0.0, d.busPerTrip * rides)),
      BusTransferMode.monthly => math.min(2.0 * rides, math.max(0.0, d.busMonthlyCount.toDouble())),
    };
  }

  RegularCostBreakdown regularBreakdown(MetroPersistedData d, int rides, double fare, [double? busTransfers]) {
    if (rides <= 0) return RegularCostBreakdown.zero;
    final effBus = math.min(2.0 * rides, math.max(0.0, busTransfers ?? effectiveBusTransfers(d, rides)));
    final mBefore = effBus / 2.0;
    final mAfter = effBus / 2.0;
    final metroRaw = rides * fare;
    final metroAfterTransfer = math.max(0.0, metroRaw - mBefore * math.min(1.0, fare));
    final metroCost = metroAfterTransfer <= 90.0 ? metroAfterTransfer : 90.0 + (metroAfterTransfer - 90.0) * 0.9;
    final busRaw = effBus * d.busFare;
    final busCost = math.max(0.0, busRaw - mAfter * math.min(1.0, d.busFare));
    final noTransferMetro = metroRaw <= 90.0 ? metroRaw : 90.0 + (metroRaw - 90.0) * 0.9;
    final transferSaved = math.max(0.0, (noTransferMetro + busRaw) - (metroCost + busCost));
    return RegularCostBreakdown(
      total: metroCost + busCost,
      metroCost: metroCost,
      busCost: busCost,
      busRaw: busRaw,
      transferSaved: transferSaved,
      effectiveBusTransfers: effBus,
      metroAfterTransfer: metroAfterTransfer,
    );
  }

  PassCostResult passCostBreakdown(MetroPersistedData d, MetroPassTier tier, int rides, double fare, [OverflowStrategy? strategy]) {
    final strat = strategy ?? d.overflowStrategy;
    final mBus = effectiveBusTransfers(d, rides);
    if (rides <= 0) return PassCostResult(tier.price, tier.price, 0, 0);
    if (rides <= tier.rides) {
      final busCost = mBus * d.busFare;
      return PassCostResult(tier.price + busCost, tier.price, busCost, 0);
    }
    final excess = rides - tier.rides;
    final mBusCovered = mBus * (tier.rides / rides);
    final mBusExcess = mBus - mBusCovered;
    final coveredBusCost = mBusCovered * d.busFare;
    if (strat == OverflowStrategy.rebuy) {
      final rem = _optimalRemainderDP(d, excess, fare, mBus / rides);
      return PassCostResult(tier.price + coveredBusCost + rem.$1, tier.price + rem.$2, coveredBusCost + rem.$3, rem.$2);
    }
    final ov = regularBreakdown(d, excess, fare, mBusExcess);
    return PassCostResult(tier.price + coveredBusCost + ov.total, tier.price + ov.metroCost, coveredBusCost + ov.busCost, ov.metroCost);
  }

  (double, double, double) _optimalRemainderDP(MetroPersistedData d, int excess, double fare, double busPerRide) {
    if (excess <= 0) return (0, 0, 0);
    final dp = List<(double, double, double)>.filled(excess + 1, (0, 0, 0));
    for (var i = 1; i <= excess; i++) {
      final reg = regularBreakdown(d, i, fare, i * busPerRide);
      var best = (reg.total, reg.metroCost, reg.busCost);
      for (final tier in MetroPassTier.values) {
        final covered = math.min(i, tier.rides);
        final prev = i <= tier.rides ? dp[0] : dp[i - tier.rides];
        final covBus = covered * busPerRide * d.busFare;
        final tot = tier.price + covBus + prev.$1;
        if (tot < best.$1 - 1e-6) best = (tot, tier.price + prev.$2, covBus + prev.$3);
      }
      dp[i] = best;
    }
    return dp[excess];
  }

  int? breakEvenRides(MetroPersistedData d, MetroPassTier tier, double fare) {
    for (var n = 1; n <= tier.rides; n++) {
      final passTot = passCostBreakdown(d, tier, n, fare, OverflowStrategy.regular).total;
      final regTot = regularBreakdown(d, n, fare).total;
      if (passTot < regTot - 1e-6) return n;
    }
    return null;
  }

  CommuteEvaluationSummary evaluate(MetroPersistedData d, {int? rides, double? fare}) {
    final n = math.max(1, rides ?? d.monthlyRides);
    final f = fare ?? passEffectiveFare(d);
    final busOn = isBusActive(d);
    final reg = regularBreakdown(d, n, f);
    final rawTotal = n * f + reg.busRaw;
    final avgPre = reg.metroAfterTransfer / n;
    final discN = avgPre > 0 ? (90.0 / avgPre).ceil() : 999;
    final regNote = busOn
        ? '地铁 ¥${_f1(reg.metroCost)} + 公交 ¥${_f1(reg.busCost)}（换乘省 ¥${_f1(reg.transferSaved)}）'
        : reg.metroAfterTransfer > 90.0
        ? '已触发满 90 元 9 折（约第 $discN 次起）'
        : '未满 90 元，距 9 折还差 ¥${_f1(90.0 - reg.metroAfterTransfer)}';

    final regEval = PlanEvaluation(
      id: 'regular',
      tier: null,
      title: busOn ? '不买次卡（9折+换乘）' : '不买次卡（满90元9折）',
      shortTitle: busOn ? '常规联乘' : '常规9折',
      subtitle: busOn ? '交通卡/随申码 · 享换乘-1元' : '按次扣费 · 满90元后9折',
      tint: 0xFF1B558A,
      total: reg.total,
      metroCost: reg.metroCost,
      busCost: reg.busCost,
      transferSaved: reg.transferSaved,
      overflowMetroCost: 0,
      unitCost: reg.total / n,
      breakEvenRides: null,
      detailNote: regNote,
    );

    final passEvals = MetroPassTier.values.map((tier) {
      final bd = passCostBreakdown(d, tier, n, f);
      final be = breakEvenRides(d, tier, f);
      final busSuffix = busOn ? ' · 公交全价 ¥${_f0(bd.busCost)}' : '';
      final note = n < tier.rides
          ? '余 ${tier.rides - n} 次未用$busSuffix'
          : n == tier.rides
          ? '恰好用满套餐最低单价$busSuffix'
          : '超出 ${n - tier.rides} 次，地铁补差 ¥${_f1(bd.overflowMetroCost)}$busSuffix';
      return PlanEvaluation(
        id: tier.raw,
        tier: tier,
        title: '${tier.displayName}（¥${tier.price.toInt()}）',
        shortTitle: tier.displayName,
        subtitle: '满用 ¥${tier.fullUnitPrice.toStringAsFixed(2)}/次 · 30自然日有效',
        tint: tier.tint,
        total: bd.total,
        metroCost: bd.metroCost,
        busCost: bd.busCost,
        transferSaved: 0,
        overflowMetroCost: bd.overflowMetroCost,
        unitCost: bd.total / n,
        breakEvenRides: be,
        detailNote: note,
      );
    }).toList();

    final all = [regEval, ...passEvals];
    var best = all.first;
    for (final p in all.skip(1)) {
      if (p.total < best.total - 1e-6) best = p;
    }
    return CommuteEvaluationSummary(
      plans: all,
      bestPlan: best,
      regularPlan: regEval,
      regularBreakdown: reg,
      rawTotal: rawTotal,
      busActive: busOn,
    );
  }

  PriceHikeComparison? priceHikeComparison(MetroPersistedData d) {
    if (d.passInputMode != PassInputMode.station) return null;
    final route = passRoute(d);
    if (route == null) return null;
    final n = math.max(1, d.monthlyRides);
    final effBus = effectiveBusTransfers(d, n);
    final mBefore = effBus / 2.0;
    final mAfter = effBus / 2.0;
    final oldFare = route.fareOld.toDouble();
    final oldMetroPre = math.max(0.0, n * oldFare - mBefore * math.min(1.0, oldFare));
    final oldMetro = oldMetroPre <= 70.0 ? oldMetroPre : 70.0 + (oldMetroPre - 70.0) * 0.9;
    final oldBus = math.max(0.0, effBus * d.busFare - mAfter * math.min(1.0, d.busFare));
    final oldTotal = oldMetro + oldBus;
    final ev = evaluate(d);
    final rawHike = ev.regularPlan.total - oldTotal;
    final netDelta = ev.bestPlan.total - oldTotal;
    final hedged = math.max(0.0, rawHike - netDelta);
    final pct = rawHike > 0.1 ? math.min(100, ((hedged / rawHike) * 100.0).round()) : 0;
    return PriceHikeComparison(
      oldTotal: oldTotal,
      newRegularTotal: ev.regularPlan.total,
      newBestTotal: ev.bestPlan.total,
      hedgedAmount: hedged,
      hedgePercent: pct,
      netDelta: netDelta,
    );
  }

  // MARK: - 已购次卡使用汇总（按时间顺序逐笔记账；跨城非上海行程不扣减上海电子计次票）

  bool belongsToPass(PassRideRecord ride, PurchasedMetroPass pass) {
    if (ride.cityId != 'SH') return false;
    if (!pass.isRegistered) return true;
    final day = localDate(ride.date);
    return !day.isBefore(pass.activationLocalDate) && !day.isAfter(pass.expirationLocalDate);
  }

  PurchasedPassUsageSummary purchasedPassSummary(MetroPersistedData d, [int? now]) {
    final shRides = d.rideLogs.where((r) => belongsToPass(r, d.purchasedPass)).toList();
    final chronological = [...shRides]..sort((a, b) => a.date.compareTo(b.date));
    final pool = <int, double>{};
    var rawMetroTotal = 0.0, normalMetroTotal = 0.0, normalBusTotal = 0.0, passBusCashCost = 0.0;
    var beforeSaved = 0.0, afterSaved = 0.0, monthDiscountSaved = 0.0;
    final perRide = <String, double>{};

    for (final ride in chronological) {
      final rawMetro = math.max(3, ride.singleFare).toDouble();
      rawMetroTotal += rawMetro;
      final bSaved = ride.hasBusBefore ? math.min(1.0, rawMetro) : 0.0;
      beforeSaved += bSaved;
      final intoPool = math.max(0.0, rawMetro - bSaved);
      final ld = localDate(ride.date);
      final key = ld.year * 100 + ld.month;
      final prev = pool[key] ?? 0.0;
      final next = prev + intoPool;
      pool[key] = next;
      final paid = next <= 90.0
          ? intoPool
          : prev >= 90.0
          ? intoPool * 0.9
          : (90.0 - prev) + (next - 90.0) * 0.9;
      monthDiscountSaved += math.max(0.0, intoPool - paid);
      normalMetroTotal += paid;
      perRide[ride.id] = paid;
      final aSaved = ride.hasBusAfter ? math.min(1.0, ride.busFare) : 0.0;
      afterSaved += aSaved;
      final normalBus = (ride.hasBusBefore ? ride.busFare : 0.0) + (ride.hasBusAfter ? math.max(0.0, ride.busFare - aSaved) : 0.0);
      normalBusTotal += normalBus;
      passBusCashCost += ride.busSegmentCount * ride.busFare;
    }
    final normalWithBus = normalMetroTotal + normalBusTotal;
    final recovered = math.max(0.0, normalWithBus - passBusCashCost);
    final used = shRides.length;
    final total = math.max(1, d.purchasedPass.totalRides);
    return PurchasedPassUsageSummary(
      totalRides: total,
      usedRides: used,
      remainingRides: math.max(0, total - used),
      overflowRides: math.max(0, used - total),
      remainingDays: d.purchasedPass.remainingDays(now),
      validDays: d.purchasedPass.validDays,
      passPrice: d.purchasedPass.price,
      passBusCashCost: passBusCashCost,
      rawMetroTotal: rawMetroTotal,
      normalMetroTotal: normalMetroTotal,
      normalBusTotal: normalBusTotal,
      normalTotalWithBus: normalWithBus,
      beforeTransferSaved: beforeSaved,
      afterTransferSaved: afterSaved,
      monthDiscountSaved: monthDiscountSaved,
      effectivePassRecovered: recovered,
      perRideNormalMetro: perRide,
    );
  }

  /// 无次卡状态下的乘车里程碑汇总（总次数、总里程、覆盖站/线、当月满 90 元 9 折累计进度）。
  RideMilestoneSummary rideMilestoneSummary(MetroPersistedData d, [int? now]) {
    final (stations, lines) = footprintFromRides(d.rideLogs);
    final refDate = localDate(now ?? nowMillis());
    final monthKey = refDate.year * 100 + refDate.month;
    var totalKm = 0.0;
    var monthSpend = 0.0;
    for (final ride in d.rideLogs) {
      if (ride.cityId == 'SH') {
        final segs = fullMap.segmentsForRide(
          originName: ride.originName,
          destName: ride.destName,
          actualLineNames: ride.actualLineNames,
          viaStationNames: ride.viaStationNames,
        );
        if (segs.isNotEmpty) {
          for (final s in segs) {
            totalKm += s.distanceKm;
          }
        } else {
          final o = network.stationID(ride.originName);
          final t = network.stationID(ride.destName);
          if (o != null && t != null) {
            totalKm += network.shortestRoute(o, t)?.distanceKm ?? 0.0;
          }
        }
        final ld = localDate(ride.date);
        if (ld.year * 100 + ld.month == monthKey) {
          final rawMetro = math.max(3, ride.singleFare).toDouble();
          final bSaved = ride.hasBusBefore ? math.min(1.0, rawMetro) : 0.0;
          monthSpend += math.max(0.0, rawMetro - bSaved);
        }
      }
    }
    return RideMilestoneSummary(
      totalRides: d.rideLogs.length,
      totalDistanceKm: totalKm,
      visitedStationCount: stations.length,
      riddenLineNames: lines,
      currentMonthSpend: monthSpend,
    );
  }

  // MARK: - 全路网足迹与乘车同步

  MetroFootprintSummary footprintSummary(Set<String> checked, {Set<String> checkedStations = const {}}) {
    var km = 0.0;
    final stationIDs = <int>{};
    final manualIDs = <int>{};
    final lineCounts = <int, int>{};
    for (final key in checked) {
      final seg = fullMap.segmentByKey[key];
      if (seg == null) continue;
      km += seg.distanceKm;
      stationIDs
        ..add(seg.fromID)
        ..add(seg.toID);
      lineCounts[seg.lineID] = (lineCounts[seg.lineID] ?? 0) + 1;
    }
    for (final name in checkedStations) {
      final sid = fullMap.stationID(name);
      if (sid != null) {
        manualIDs.add(sid);
        stationIDs.add(sid);
      }
    }
    final completed = <int>{};
    for (final line in fullMap.lines) {
      final total = fullMap.segments(line.id).length;
      if (total > 0 && (lineCounts[line.id] ?? 0) >= total) completed.add(line.id);
    }
    return MetroFootprintSummary(
      checkedSegmentCount: checked.length,
      totalSegmentCount: fullMap.allSegments.length,
      checkedDistanceKm: km,
      totalDistanceKm: fullMap.totalNetworkDistanceKm,
      visitedStationIDs: stationIDs,
      manualStationIDs: manualIDs,
      riddenLineIDs: lineCounts.keys.toSet(),
      completedLineIDs: completed,
    );
  }

  (List<String>, List<String>) footprintFromRides(List<PassRideRecord> rides) {
    final stationSet = <int>{};
    final fallbackStations = <String>[];
    final lineSet = <int>{};
    final fallbackLines = <String>[];
    void addStation(String name) {
      final c = name.trim();
      if (c.isEmpty) return;
      final sid = fullMap.stationID(c);
      if (sid != null) {
        stationSet.add(sid);
      } else if (!fallbackStations.contains(c)) {
        fallbackStations.add(c);
      }
    }

    void addLine(String name) {
      final c = name.trim();
      if (c.isEmpty) return;
      final lid = fullMap.lineID(c);
      if (lid != null) {
        lineSet.add(lid);
      } else if (!fallbackLines.contains(c)) {
        fallbackLines.add(c);
      }
    }

    for (final ride in rides) {
      if (ride.cityId != "SH") continue;
      addStation(ride.originName);
      addStation(ride.destName);
      ride.viaStationNames.forEach(addStation);
      if (ride.actualLineNames.isNotEmpty) {
        ride.actualLineNames.forEach(addLine);
      } else {
        final o = fullMap.stationID(ride.originName);
        final t = fullMap.stationID(ride.destName);
        final os = o == null ? null : fullMap.station(o);
        final ts = t == null ? null : fullMap.station(t);
        if (os != null && ts != null) {
          final common = os.lineIDs.toSet().intersection(ts.lineIDs.toSet());
          if (common.length == 1) lineSet.add(common.first);
        }
      }
    }
    final orderedLines = [...fullMap.lines.where((l) => lineSet.contains(l.id)).map((l) => l.name), ...fallbackLines];
    final orderedStations = [
      ...(stationSet.toList()..sort()).map((id) => fullMap.station(id)?.name).whereType<String>(),
      ...fallbackStations,
    ];
    return (orderedStations, orderedLines);
  }

  Set<String> rideSegmentKeys(PassRideRecord ride) => ride.cityId != 'SH'
      ? <String>{}
      : fullMap
            .segmentsForRide(
              originName: ride.originName,
              destName: ride.destName,
              actualLineNames: ride.actualLineNames,
              viaStationNames: ride.viaStationNames,
            )
            .map((s) => s.key)
            .toSet();

  List<TrainCheckInRecord> sortTrainCheckIns(List<TrainCheckInRecord> records) {
    MetroFleetDatabase.ensureIndexed();
    final order = MetroFleetDatabase.lineNamesOrdered;
    final sorted = [...records];
    sorted.sort((l, r) {
      var li = order.indexOf(l.lineName);
      var ri = order.indexOf(r.lineName);
      if (li == -1) li = 999;
      if (ri == -1) ri = 999;
      if (li != ri) return li.compareTo(ri);
      if (l.lineName != r.lineName) return l.lineName.compareTo(r.lineName);
      return MetroFleetDatabase.naturalCompare(l.trainNumber, r.trainNumber);
    });
    return sorted;
  }

  List<String> _sortedKeys(Set<String> s) => s.toList()..sort();
  List<PassRideRecord> _byDateDesc(List<PassRideRecord> l) => [...l]..sort((a, b) => b.date.compareTo(a.date));

  // MARK: - 纯函数状态变更

  MetroPersistedData addRideRecord(
    MetroPersistedData d, {
    String cityId = 'SH',
    String? recordId,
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
  }) {
    final date = dateMillis ?? nowMillis();
    final cleanFare = singleFare.clamp(2, 40);
    final cleanBus = busFare.clamp(1.0, 10.0);
    final isShanghai = cityId == 'SH';
    var resolved = isShanghai ? fullMap.orderLinesForTrip(actualLineNames, originName, destName, viaStationNames) : actualLineNames;
    if (isShanghai && resolved.isEmpty) {
      final o = network.stationID(originName);
      final t = network.stationID(destName);
      final os = o == null ? null : network.station(o);
      final ts = t == null ? null : network.station(t);
      if (os != null && ts != null) {
        final common = os.lineIDs.toSet().intersection(ts.lineIDs.toSet());
        if (common.length == 1) {
          final name = network.line(common.first)?.name;
          if (name != null) resolved = [name];
        }
      }
    }
    final outbound = PassRideRecord(
      id: recordId,
      date: date,
      cityId: cityId,
      originName: originName,
      destName: destName,
      singleFare: cleanFare,
      hasBusBefore: hasBusBefore,
      hasBusAfter: hasBusAfter,
      busFare: cleanBus,
      actualLineNames: resolved,
      viaStationNames: viaStationNames,
    );
    final rides = [outbound, ...d.rideLogs];
    final checked = {...d.checkedInSegments, ...rideSegmentKeys(outbound)};
    if (roundTrip) {
      final revVia = viaStationNames.reversed.toList();
      final revLines = isShanghai
          ? fullMap.orderLinesForTrip(resolved.reversed.toList(), destName, originName, revVia)
          : resolved.reversed.toList();
      final inbound = PassRideRecord(
        syntheticReturn: true,
        cityId: cityId,
        date: date + 60000,
        originName: destName,
        destName: originName,
        singleFare: cleanFare,
        hasBusBefore: hasBusAfter,
        hasBusAfter: hasBusBefore,
        busFare: cleanBus,
        actualLineNames: revLines,
        viaStationNames: revVia,
      );
      rides.insert(0, inbound);
      checked.addAll(rideSegmentKeys(inbound));
    }
    return d.copyWith(rideLogs: _byDateDesc(rides), checkedInSegments: _sortedKeys(checked));
  }

  (MetroPersistedData, PassRideRecord) quickRepeatRide(MetroPersistedData d, PassRideRecord source, {required bool reverse, int? now}) {
    final o = reverse ? source.destName : source.originName;
    final t = reverse ? source.originName : source.destName;
    final via = reverse ? source.viaStationNames.reversed.toList() : source.viaStationNames;
    final routeLines = reverse ? source.actualLineNames.reversed.toList() : source.actualLineNames;
    final lines = source.cityId == 'SH' ? fullMap.orderLinesForTrip(routeLines, o, t, via) : routeLines;
    final next = PassRideRecord(
      cityId: source.cityId,
      date: now ?? nowMillis(),
      originName: o,
      destName: t,
      singleFare: source.singleFare.clamp(2, 40),
      hasBusBefore: reverse ? source.hasBusAfter : source.hasBusBefore,
      hasBusAfter: reverse ? source.hasBusBefore : source.hasBusAfter,
      busFare: source.busFare.clamp(1.0, 10.0),
      actualLineNames: lines,
      viaStationNames: via,
    );
    final checked = {...d.checkedInSegments, ...rideSegmentKeys(next)};
    return (d.copyWith(rideLogs: _byDateDesc([next, ...d.rideLogs]), checkedInSegments: _sortedKeys(checked)), next);
  }

  MetroPersistedData updateRideRecord(MetroPersistedData d, PassRideRecord updated) {
    final idx = d.rideLogs.indexWhere((r) => r.id == updated.id);
    if (idx == -1) return d;
    final previous = d.rideLogs[idx];
    final clean = updated.copyWith(
      singleFare: updated.singleFare.clamp(2, 40),
      busFare: updated.busFare.clamp(1.0, 10.0),
      actualLineNames: updated.cityId != 'SH'
          ? updated.actualLineNames
          : fullMap.orderLinesForTrip(updated.actualLineNames, updated.originName, updated.destName, updated.viaStationNames),
    );
    final rides = [...d.rideLogs];
    rides[idx] = clean;
    final oldKeys = rideSegmentKeys(previous);
    final newKeys = rideSegmentKeys(clean);
    final removed = oldKeys.difference(newKeys);
    final checked = {...d.checkedInSegments};
    if (removed.isNotEmpty) {
      final still = <String>{};
      for (final o in rides) {
        if (o.id != clean.id) still.addAll(rideSegmentKeys(o));
      }
      for (final a in d.archivedPasses) {
        for (final o in a.rideLogs) {
          still.addAll(rideSegmentKeys(o));
        }
      }
      checked.removeAll(removed.difference(still));
    }
    checked.addAll(newKeys);
    return d.copyWith(rideLogs: _byDateDesc(rides), checkedInSegments: _sortedKeys(checked));
  }

  (MetroPersistedData, int) syncAllPassRidesToFullMap(MetroPersistedData d) {
    final checked = {...d.checkedInSegments};
    final before = checked.length;
    for (final r in d.rideLogs) {
      checked.addAll(rideSegmentKeys(r));
    }
    for (final p in d.archivedPasses) {
      for (final r in p.rideLogs) {
        checked.addAll(rideSegmentKeys(r));
      }
    }
    final added = checked.length - before;
    return added > 0 ? (d.copyWith(checkedInSegments: _sortedKeys(checked)), added) : (d, 0);
  }

  (MetroPersistedData, ArchivedMetroPass?) archiveCurrentPass(
    MetroPersistedData d, {
    String? customTitle,
    String note = '',
    bool resetForNewPass = true,
    int? now,
  }) {
    if (!d.purchasedPass.isRegistered && d.rideLogs.isEmpty) return (d, null);
    final summary = purchasedPassSummary(d, now);
    final included = d.rideLogs.where((r) => belongsToPass(r, d.purchasedPass)).toList();
    if (!d.purchasedPass.isRegistered && included.isEmpty) return (d, null);
    final (stations, lines) = footprintFromRides(included);
    final act = d.purchasedPass.activationLocalDate;
    final defaultTitle = '${act.year}年${act.month}月 · ${d.purchasedPass.totalRides}次卡';
    final trimmed = customTitle?.trim();
    final archived = ArchivedMetroPass(
      title: (trimmed == null || trimmed.isEmpty) ? defaultTitle : trimmed,
      note: note.trim(),
      totalRides: d.purchasedPass.totalRides,
      usedRides: summary.usedRides,
      price: d.purchasedPass.price,
      activationDate: d.purchasedPass.activationDate,
      expirationDate: d.purchasedPass.expirationDateMillis,
      validDays: d.purchasedPass.validDays,
      archivedAt: now ?? nowMillis(),
      passBusCashCost: summary.passBusCashCost,
      normalMetroTotal: summary.normalMetroTotal,
      normalTotalWithBus: summary.normalTotalWithBus,
      netSavingsVsPass: summary.netSavingsVsPass,
      isBrokenEven: summary.isBrokenEven,
      visitedStationNames: stations,
      riddenLineNames: lines,
      checkedSegmentKeys: _sortedKeys(included.expand(rideSegmentKeys).toSet()),
      rideLogs: included,
    );
    final nextArchived = [archived, ...d.archivedPasses];
    final updated = resetForNewPass
        ? d.copyWith(
            purchasedPass: PurchasedMetroPass(),
            rideLogs: d.rideLogs.where((r) => !belongsToPass(r, d.purchasedPass)).toList(),
            currentPassCheckedSegments: const [],
            archivedPasses: nextArchived,
          )
        : d.copyWith(archivedPasses: nextArchived);
    return (updated, archived);
  }

  MetroPersistedData normalizeLoadedData(MetroPersistedData raw) {
    final fixed = raw.rideLogs
        .map(
          (r) => r.cityId != 'SH' || r.actualLineNames.length <= 1
              ? r
              : r.copyWith(actualLineNames: fullMap.orderLinesForTrip(r.actualLineNames, r.originName, r.destName, r.viaStationNames)),
        )
        .toList();
    final valid = raw.checkedInSegments.where(fullMap.segmentByKey.containsKey).toSet();
    if (raw.needsFootprintMigration && (fixed.isNotEmpty || raw.archivedPasses.isNotEmpty)) {
      for (final r in fixed) {
        valid.addAll(rideSegmentKeys(r));
      }
      for (final p in raw.archivedPasses) {
        for (final r in p.rideLogs) {
          valid.addAll(rideSegmentKeys(r));
        }
      }
    }
    return raw.copyWith(
      calcFareOffset: raw.calcFareOffset.clamp(-5, 5),
      passFareOffset: raw.passFareOffset.clamp(-5, 5),
      manualFare: raw.manualFare.clamp(3.0, 20.0),
      monthlyRides: raw.monthlyRides.clamp(1, 150),
      busMonthlyCount: raw.busMonthlyCount.clamp(0, 200),
      busFare: raw.busFare.clamp(1.0, 4.0),
      rideLogs: _byDateDesc(fixed),
      checkedInSegments: _sortedKeys(valid),
      trainCheckIns: sortTrainCheckIns(raw.trainCheckIns),
    );
  }

  static const _encoder = JsonEncoder.withIndent('  ');

  (String, MetroBackupSummary) encodeBackup(MetroPersistedData d, [int? exportedAt]) {
    final at = exportedAt ?? nowMillis();
    final backup = MetroBackup(
      exportedAt: at,
      data: d.copyWith(lastSavedAt: at),
    );
    final encoded = _encoder.convert(backup.toJson());
    return (encoded, MetroBackupSummary.from(backup, utf8.encode(encoded).length));
  }

  (MetroBackup, MetroBackupSummary) decodeBackup(String rawJson) {
    final bytes = utf8.encode(rawJson).length;
    if (bytes > MetroBackup.maxBytes) throw const FormatException('备份文件超过 10 MB，无法导入。');
    final Object? parsed;
    try {
      parsed = jsonDecode(rawJson);
    } catch (_) {
      throw const FormatException('这不是有效的申通工具箱备份文件。');
    }
    final backup = MetroBackup.fromJson(parsed);
    if (backup.formatVersion < 1) throw const FormatException('这不是有效的申通工具箱备份文件。');
    if (backup.formatVersion > MetroBackup.currentFormatVersion) {
      throw const FormatException('这份备份由更新版本的 App 导出，请先更新应用后再恢复。');
    }
    return (backup, MetroBackupSummary.from(backup, bytes));
  }
}
