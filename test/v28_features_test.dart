import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sh_metro_toolbox/data/engine/amie_engine.dart';
import 'package:sh_metro_toolbox/data/engine/amie_hybrid_ranker.dart';
import 'package:sh_metro_toolbox/data/engine/local_destination_ranker.dart';
import 'package:sh_metro_toolbox/data/fleet/fleet_database.dart';
import 'package:sh_metro_toolbox/data/fleet/fleet_encyclopedia.dart';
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

    // Verify Online RSI telemetry in AmieHybridRanker
    final ranker = AmieHybridRanker.create(
      weights: weights,
      stationNames: stationNames,
      lineMasks: lineMasks,
      lineMaskMap: lineMaskMap,
      newestFirst: histA,
    );
    final info = ranker.modelInfoMap();
    expect(info['onlineRsi'], isA<Map<String, Object?>>());
  });
}
