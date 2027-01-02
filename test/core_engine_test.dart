// 核心算法回归测试：逐条移植自旧版 Android CoreEngineTest.kt，保证 Flutter 重写后数值完全一致。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sh_metro_toolbox/data/engine/commute_engine.dart';
import 'package:sh_metro_toolbox/data/fleet/fleet_database.dart';
import 'package:sh_metro_toolbox/data/models/models.dart';
import 'package:sh_metro_toolbox/data/network/metro_network.dart';

void main() {
  final compact = MetroCompactNetwork(File('assets/data/shmetro_compact.json').readAsStringSync());
  final fullMap = MetroFullMapNetwork(File('assets/data/shmetro_full_map.json').readAsStringSync());
  final engine = CommuteEngine(compact, fullMap);

  test('路网数据量', () {
    expect(compact.lines.length, 19);
    expect(compact.stations.length, greaterThanOrEqualTo(400));
    expect(fullMap.lines.length, 24);
    expect(fullMap.stations.length, greaterThanOrEqualTo(430));
    expect(fullMap.allSegments.length, greaterThanOrEqualTo(520));
  });

  test('2026 票价与最短路', () {
    expect([fare2026(3.8), fare2026(7.5), fare2026(12.0), fare2026(15.5), fare2026(20.0), fare2026(50.0), fare2026(51.0)],
        [3, 4, 5, 6, 7, 10, 11]);
    final r = compact.shortestRoute(compact.stationID('人民广场')!, compact.stationID('张江高科')!)!;
    expect(r.distanceKm, greaterThan(10.0));
    expect(r.fare2026, greaterThanOrEqualTo(5));
  });

  test('嘉定北→南京东路 线路自动排序', () {
    expect(fullMap.orderLinesForTrip(['2号线', '11号线'], '嘉定北', '南京东路'), ['11号线', '2号线']);
  });

  test('乘车登记自动点亮全路网', () {
    var d = MetroPersistedData(purchasedPass: PurchasedMetroPass(isRegistered: true, totalRides: 45, price: 210));
    d = engine.addRideRecord(d,
        originName: '嘉定北', destName: '南京东路', singleFare: 7, hasBusBefore: true, hasBusAfter: false, busFare: 2, actualLineNames: ['2号线', '11号线']);
    expect(d.rideLogs.single.actualLineNames, ['11号线', '2号线']);
    expect(d.checkedInSegments.length, greaterThanOrEqualTo(15));
    final l11 = fullMap.lineID('11号线')!;
    final pct = fullMap.explorationPercentage(l11, d.checkedInSegments.toSet());
    expect(pct, inInclusiveRange(1, 99));
    expect(fullMap.explorationPercentage(l11, fullMap.segments(l11).map((s) => s.key).toSet()), 100);
    expect(fullMap.explorationPercentage(l11, {}), 0);
  });

  test('2026 计费规则与公交换乘', () {
    final d = MetroPersistedData(passInputMode: PassInputMode.manual, manualFare: 6, monthlyRides: 45);
    expect(engine.regularBreakdown(d, 45, 6).total, closeTo(252, 0.01));
    final ev = engine.evaluate(d);
    expect(ev.bestPlan.tier, MetroPassTier.p45);
    expect(ev.bestPlan.total, closeTo(210, 0.01));
    expect(ev.savingsVsRegular, closeTo(42, 0.01));
    var rd = MetroPersistedData(purchasedPass: PurchasedMetroPass(isRegistered: true, totalRides: 45, price: 210));
    rd = engine.addRideRecord(rd, originName: '人民广场', destName: '张江高科', singleFare: 6, hasBusBefore: true, hasBusAfter: true, busFare: 2);
    final s = engine.purchasedPassSummary(rd);
    expect(s.passBusCashCost, closeTo(4, 0.001));
    expect(s.passTotalWithBus, closeTo(214, 0.001));
    expect(s.normalMetroTotal, closeTo(5, 0.001));
    expect(s.normalBusTotal, closeTo(3, 0.001));
  });

  test('在役车型库与车厢号识别', () {
    expect(MetroFleetDatabase.allSeries.length, 57);
    expect(MetroFleetDatabase.totalTrainCount, 1315);
    expect(MetroFleetDatabase.series('01A01'), isNull);
    final hit = MetroFleetDatabase.lookup('1152')!;
    expect(hit.series.modelCode, '11A01');
    final car = MetroFleetDatabase.lookup('110521')!;
    expect([car.trainNumber, car.series.modelCode, car.matchedCarriageNumber], ['1152', '11A01', '110521']);
    final air = MetroFleetDatabase.lookup('JC40011')!;
    expect([air.trainNumber, air.headAssetName], ['JC4001', 'JC4001']);
    expect(MetroFleetDatabase.series('03A02')!.headAssetName, '03A02_04A02');
    expect(MetroFleetDatabase.series('APM300')!.headAssetName, 'T01');
  });

  test('备份往返', () {
    var d = MetroPersistedData(purchasedPass: PurchasedMetroPass(isRegistered: true));
    d = engine.addRideRecord(d, originName: '莘庄', destName: '人民广场', singleFare: 5, hasBusBefore: false, hasBusAfter: false, busFare: 2);
    final (json, _) = engine.encodeBackup(d);
    final (back, sum) = engine.decodeBackup(json);
    expect(sum.rideLogCount, 1);
    expect(back.data.rideLogs.single.date ~/ 1000, d.rideLogs.single.date ~/ 1000);
    expect(back.data.checkedInSegments, d.checkedInSegments);
  });
}
