import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sh_metro_toolbox/app/app.dart';
import 'package:sh_metro_toolbox/data/engine/amie_engine.dart';
import 'package:sh_metro_toolbox/data/engine/amie_hybrid_ranker.dart';
import 'package:sh_metro_toolbox/data/engine/commute_mental_model.dart';
import 'package:sh_metro_toolbox/data/engine/local_destination_ranker.dart';
import 'package:sh_metro_toolbox/data/engine/shanghai_station_semantics.dart';
import 'package:sh_metro_toolbox/data/fleet/fleet_database.dart';
import 'package:sh_metro_toolbox/data/fleet/fleet_encyclopedia.dart';
import 'package:sh_metro_toolbox/data/models/models.dart';
import 'package:sh_metro_toolbox/data/network/metro_network.dart';
import 'package:sh_metro_toolbox/state/toolbox_controller.dart';

void main() {
  final compactJson = File('assets/data/shmetro_compact.json').readAsStringSync();
  final fullJson = File('assets/data/shmetro_full_map.json').readAsStringSync();
  final amieBytes = File('assets/models/amie_foundation.bin').readAsBytesSync();

  ToolboxController makeCtl() => ToolboxController.inMemory(compactJson, fullJson, amieWeightsBytes: amieBytes);

  test('Single-station check-in integrates with footprint summary, backup/restore & clearAllMapCheckIns', () {
    final ctl = makeCtl();
    addTearDown(ctl.dispose);

    expect(ctl.state.checkedInStations, isEmpty);
    ctl.toggleStationCheckIn('人民广场');
    ctl.toggleStationCheckIn('陆家嘴');
    expect(ctl.state.checkedInStations, containsAll(['人民广场', '陆家嘴']));

    final fp = ctl.footprintSummary();
    final rgId = ctl.fullMap.stationID('人民广场')!;
    final ljzId = ctl.fullMap.stationID('陆家嘴')!;
    expect(fp.visitedStationIDs, containsAll([rgId, ljzId]));
    expect(fp.manualStationIDs, containsAll([rgId, ljzId]));
    expect(fp.checkedSegmentCount, 0);

    // Backup roundtrip preserves checkedInStations
    final (jsonStr, summary) = ctl.encodeBackup();
    expect(summary.checkedStationCount, 2);
    expect(summary.overviewText, contains('单站 2 站'));

    ctl.clearAllMapCheckIns();
    expect(ctl.state.checkedInStations, isEmpty);
    expect(ctl.footprintSummary().visitedStationIDs, isEmpty);

    final (restored, _) = ctl.inspectBackup(jsonStr);
    ctl.restoreBackup(restored);
    expect(ctl.state.checkedInStations, containsAll(['人民广场', '陆家嘴']));
  });

  test('Model training dataset export sanitizes PII, includes archived passes, and supports week-aligned date anonymization', () {
    final ctl = makeCtl();
    addTearDown(ctl.dispose);

    final t1 = DateTime.utc(2026, 5, 11, 0, 30).millisecondsSinceEpoch; // Monday 08:30 CST
    final t2 = DateTime.utc(2026, 5, 11, 10, 15).millisecondsSinceEpoch; // Monday 18:15 CST
    ctl.addRideRecord(
      originName: '人民广场',
      destName: '张江高科',
      singleFare: 4,
      hasBusBefore: false,
      hasBusAfter: false,
      busFare: 2.0,
      dateMillis: t1,
    );
    ctl.addRideRecord(
      originName: '张江高科',
      destName: '人民广场',
      singleFare: 4,
      hasBusBefore: false,
      hasBusAfter: false,
      busFare: 2.0,
      dateMillis: t2,
    );

    final ds = ctl.encodeModelTrainingDataset(includeArchivedPasses: true, anonymizeDates: false);
    expect(ds.tripCount, 2);
    expect(ds.shanghaiTripCount, 2);
    expect(ds.uniqueStations, 2);
    expect(ds.json.contains('singleFare'), isFalse);

    final doc = jsonDecode(ds.json) as Map<String, dynamic>;
    expect(doc['schema'], 'amie_trip_dataset_v1');
    final trips = (doc['trips'] as List).cast<Map<String, dynamic>>();
    expect(trips.length, 2);
    expect(trips[0]['from'], '人民广场');
    expect(trips[0]['to'], '张江高科');
    expect(trips[0]['hour'], 8);
    expect(trips[0]['minute'], 30);
    expect(trips[1]['gapMin'], 585);

    // Anonymized dates shift by whole weeks: weekday & hour/minute stay identical!
    final anon = ctl.encodeModelTrainingDataset(includeArchivedPasses: true, anonymizeDates: true);
    final anonDoc = jsonDecode(anon.json) as Map<String, dynamic>;
    final anonTrips = (anonDoc['trips'] as List).cast<Map<String, dynamic>>();
    expect((anonDoc['privacy'] as Map)['anonymizedDates'], isTrue);
    expect(anonTrips[0]['weekday'], trips[0]['weekday']);
    expect(anonTrips[0]['hour'], trips[0]['hour']);
    expect(anonTrips[0]['minute'], trips[0]['minute']);
    expect(anonTrips[0]['t'], isNot(equals(trips[0]['t'])));
  });

  test('All 57 Shanghai Metro rolling stock series have rich encyclopedia dossiers and deep keyword search works', () {
    expect(MetroFleetDatabase.allSeries.length, 57);
    for (final s in MetroFleetDatabase.allSeries) {
      final enc = FleetEncyclopedia.of(s.id);
      expect(enc, isNotNull, reason: 'Missing FleetEncyclopedia entry for ${s.id}');
      expect(enc!.tags, isNotEmpty, reason: 'Empty tags for ${s.id}');
      expect(enc.traction.length, greaterThan(8));
      expect(enc.doorsAndInterior.length, greaterThan(12));
      expect(enc.acoustics.length, greaterThan(10));
      expect(enc.history.length, greaterThan(15));
      expect(enc.spotting.length, greaterThan(12));
    }

    // Deep keyword search across encyclopedia fields
    expect(MetroFleetDatabase.search('鼓型').$2.map((s) => s.id), contains('09A01'));
    expect(MetroFleetDatabase.search('第三轨').$2.map((s) => s.id), containsAll(['16A01', '17A01']));
    expect(MetroFleetDatabase.search('木纹').$2.map((s) => s.id), contains('18A01'));
    expect(MetroFleetDatabase.search('胶轮').$2.map((s) => s.id), contains('APM300'));
    expect(MetroFleetDatabase.search('复兴号').$2.map((s) => s.id), contains('CCD2031-4'));
  });

  test('ApexEngine scratch-workspace reuse has zero cross-call leakage and Online RSI telemetry stays valid', () {
    final net = MetroCompactNetwork(compactJson);
    final stationNames = [for (final s in net.stations) s.name];
    final lineMaskMap = {for (final s in net.stations) s.name: s.lineIDs.fold<int>(0, (m, id) => m | (1 << id))};
    final lineMasks = Int64List.fromList([for (final s in net.stations) lineMaskMap[s.name] ?? 0]);
    final nameToId = {for (var i = 0; i < stationNames.length; i++) stationNames[i]: i};

    final weights = AmieFoundationWeights.fromBytes(amieBytes);
    final apex = weights.apex!;
    final nowA = DateTime.utc(2026, 4, 6, 0, 30).millisecondsSinceEpoch;
    final nowB = DateTime.utc(2026, 4, 6, 10, 0).millisecondsSinceEpoch;
    final histA = <Trip>[
      (from: '人民广场', to: '张江高科', time: nowA - 86400000),
      (from: '张江高科', to: '人民广场', time: nowA - 50000000),
    ];

    final r1 = apex.predict(histA, nameToId['人民广场']!, nowA, nameToId, lineMasks);
    // Interleave a completely different zero-history call from Dishui Lake
    apex.predict(const [], nameToId['滴水湖']!, nowB, nameToId, lineMasks);
    final r2 = apex.predict(histA, nameToId['人民广场']!, nowA, nameToId, lineMasks);

    for (var i = 0; i < r1.probs.length; i++) {
      expect(r2.probs[i], closeTo(r1.probs[i], 1e-7), reason: 'Scratch buffer leakage at station $i');
    }

    // Verify Online RSI v2 telemetry in AmieHybridRanker
    final ranker = AmieHybridRanker.create(
      weights: weights,
      stationNames: stationNames,
      lineMasks: lineMasks,
      lineMaskMap: lineMaskMap,
      newestFirst: histA,
    );
    final info = ranker.modelInfoMap();
    final rsi = info['onlineRsi'] as Map<String, Object?>;
    expect(rsi.containsKey('odResidualCount'), isTrue);
  });

  test('2028 holiday calendar, Holiday Eve/Return detection & ShanghaiStationSemantics preserve visited probability mass', () {
    // 2026-04-30 17:30 CST is Labor Day Eve (working day before 5/1..5/5 break)
    final laborEve = DateTime.utc(2026, 4, 30, 17, 30);
    expect(workingDay(laborEve), isTrue);
    expect(isHolidayEve(laborEve), isTrue);
    expect(isHolidayReturnDay(laborEve), isFalse);

    // 2026-05-05 15:00 CST is Labor Day return day (last day of 5-day break, 5/6 is workday)
    final laborRet = DateTime.utc(2026, 5, 5, 15, 0);
    expect(workingDay(laborRet), isFalse);
    expect(isHolidayReturnDay(laborRet), isTrue);

    // 2028 Spring Festival holiday check
    expect(workingDay(DateTime.utc(2028, 1, 26, 10, 0)), isFalse);
    expect(workingDay(DateTime.utc(2028, 1, 22, 10, 0)), isTrue);

    final net = MetroCompactNetwork(compactJson);
    final names = [for (final s in net.stations) s.name];
    final originId = net.stationID('人民广场')!;
    final hubId = net.stationID('虹桥火车站')!;
    final visitedId = net.stationID('张江高科')!;
    final base = Float32List(names.length);
    for (var i = 0; i < names.length; i++) {
      if (i != originId) base[i] = 1.0 / (names.length - 1);
    }
    base[visitedId] = 0.60;
    final rem = 0.40 / (names.length - 2);
    for (var i = 0; i < names.length; i++) {
      if (i != originId && i != visitedId) base[i] = rem;
    }

    final eveMs = DateTime.utc(2026, 4, 30, 9, 30).millisecondsSinceEpoch; // 17:30 CST
    final modulated = ShanghaiStationSemantics.modulateExploration(
      probs: base,
      stationNames: names,
      originId: originId,
      nowMs: eveMs,
      visitedStations: const {'张江高科'},
      isColdStart: false,
    );
    // Visited station mass is strictly preserved; intercity hub gets boosted among unseen stations
    expect(modulated[visitedId], closeTo(0.60, 1e-5));
    expect(modulated[hubId], greaterThan(base[hubId]));
    expect(modulated[originId], 0.0);
    final sum = modulated.fold<double>(0.0, (a, b) => a + b);
    expect(sum, closeTo(1.0, 1e-4));
  });

  testWidgets('First-run defaults AI ON, shows dismissible onboarding card, and unified PermissionsPage works', (tester) async {
    final ctl = makeCtl();
    addTearDown(ctl.dispose);
    expect(ctl.state.preferences.personalized, isTrue);
    expect(ctl.state.preferences.neuralRanking, isTrue);
    expect(ctl.state.preferences.autoRecordEnabled, isFalse);
    expect(ctl.state.preferences.onboardingHintDismissed, isFalse);

    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(393, 852), disableAnimations: true),
        child: ToolboxApp(controller: ctl),
      ),
    );
    await tester.pumpAndSettle();

    // Home shows first-use guide card explaining AI is ON & permissions/auto-record are user opt-in
    await tester.scrollUntilVisible(find.text('欢迎使用 · 权限与 AI 说明'), 220, scrollable: find.byType(Scrollable).first);
    expect(find.text('欢迎使用 · 权限与 AI 说明'), findsOneWidget);
    await tester.tap(find.text('前往权限管理'));
    await tester.pumpAndSettle();

    // Unified PermissionsPage renders all sections
    expect(find.text('权限管理'), findsAtLeastNWidgets(1));
    expect(find.text('系统权限总览'), findsOneWidget);
    expect(find.text('端侧离线 AI 模型（AMIE-Apex）'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('返回'));
    await tester.pumpAndSettle();

    // Dismissing onboarding hint hides it permanently
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    expect(ctl.state.preferences.onboardingHintDismissed, isTrue);
    expect(find.text('欢迎使用 · 权限与 AI 说明'), findsNothing);
  });

  test('Saved places (home/work/school), persistent long-term memory & explicit station semantic search integrate with predictions', () {
    final ctl = makeCtl();
    addTearDown(ctl.dispose);

    // 1) Explicit station semantic search
    expect(ShanghaiStationSemantics.of('南京东路')?.primary, StationSemanticKind.commercial);
    expect(ShanghaiStationSemantics.of('虹桥火车站')?.primary, StationSemanticKind.hub);
    expect(ShanghaiStationSemantics.searchBySemantics('商业街'), contains('南京东路'));
    expect(ShanghaiStationSemantics.searchBySemantics('火车站'), contains('虹桥火车站'));
    expect(ShanghaiStationSemantics.searchBySemantics('乐园'), contains('迪士尼'));

    // 2) Saved places boost zero-history cold-start prediction cleanly
    ctl.setSavedPlace(kind: SavedPlaceKind.home, stationName: '莘庄');
    ctl.setSavedPlace(kind: SavedPlaceKind.work, stationName: '张江高科');
    ctl.setSavedPlace(kind: SavedPlaceKind.school, stationName: '同济大学');
    expect(ctl.savedPlaceByKind(SavedPlaceKind.home)?.stationName, '莘庄');
    expect(ctl.savedPlaceByKind(SavedPlaceKind.work)?.stationName, '张江高科');

    // Workday morning 08:30 CST from home -> predicts work/school at the top even with 0 trips!
    final morning = DateTime.utc(2026, 5, 11, 0, 30); // Monday 08:30 CST
    final morningPreds = ctl.predictDestinations(origin: '莘庄', now: morning, limit: 3);
    expect(morningPreds.first.stationName, anyOf('张江高科', '同济大学'));

    // Workday evening 18:30 CST from work -> predicts home at the top!
    final evening = DateTime.utc(2026, 5, 11, 10, 30); // Monday 18:30 CST
    final eveningPreds = ctl.predictDestinations(origin: '张江高科', now: evening, limit: 3);
    expect(eveningPreds.first.stationName, '莘庄');

    // 3) Persistent long-term memory absorbs rides & survives archiving / backup roundtrip
    final t1 = DateTime.utc(2026, 5, 11, 0, 30).millisecondsSinceEpoch;
    ctl.addRideRecord(
      originName: '人民广场',
      destName: '南京东路',
      singleFare: 3,
      hasBusBefore: false,
      hasBusAfter: false,
      busFare: 2.0,
      dateMillis: t1,
    );
    expect(ctl.state.longTermMemory.totalAbsorbedTrips, greaterThanOrEqualTo(1));
    expect(ctl.state.longTermMemory.odWeights.containsKey('人民广场|南京东路'), isTrue);
    expect(ctl.state.longTermMemory.semanticKindWeights.containsKey(StationSemanticKind.commercial.raw), isTrue);

    final (backupJson, _) = ctl.encodeBackup();
    final (restored, _) = ctl.inspectBackup(backupJson);
    expect(restored.data.savedPlaces.length, 3);
    expect(restored.data.longTermMemory.odWeights.containsKey('人民广场|南京东路'), isTrue);

    // Direct distill sanity check
    final lt = CommuteMentalModel.distillLongTermMemory(ctl.state, ctl.network);
    expect(lt.normalizedSemanticAffinity.values.fold<double>(0, (a, b) => a + b), closeTo(1.0, 1e-4));
  });
}
