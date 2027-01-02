import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sh_metro_toolbox/app/app.dart';
import 'package:sh_metro_toolbox/data/engine/interaction_session.dart';
import 'package:sh_metro_toolbox/data/engine/local_destination_ranker.dart';
import 'package:sh_metro_toolbox/data/models/models.dart';
import 'package:sh_metro_toolbox/state/toolbox_controller.dart';

ToolboxController controller() => ToolboxController.inMemory(
  File('assets/data/shmetro_compact.json').readAsStringSync(),
  File('assets/data/shmetro_full_map.json').readAsStringSync(),
);

void main() {
  test('Incremental replay matches fresh fits, replacements, equal times and window eviction', () {
    final past = <Trip>[];
    var model = LocalDestinationRanker.train(past, {});
    final start = DateTime.utc(2026, 1, 5).millisecondsSinceEpoch;
    for (int i = 0; i < 100; i++) {
      final trip = (from: i % 5 == 2 ? 'D' : 'A', to: i.isEven ? 'B' : 'C', time: start + i * 86400000);
      past.insert(0, trip);
      if (i == 27) past[3] = (from: 'A', to: 'E', time: past[3].time);
      if (i == 42) past[1] = (from: 'D', to: 'B', time: trip.time);
      if (past.length > 96) past.removeLast();
      model = model.advance(past);
      if (![22, 27, 42, 55, 95, 99].contains(i)) continue;
      final fresh = LocalDestinationRanker.train(past, {});
      expect(model.optimizerBytes, i >= 95 ? 0 : 24576);
      for (final from in [null, 'A']) {
        final now = trip.time + 86400000;
        final a = model.forecast(past, from, now), b = fresh.forecast(past, from, now);
        expect(a.scores, b.scores);
        expect(a.source, b.source);
        expect(a.confidence, b.confidence);
        expect(model.rankLegacy(past, from, now), fresh.rankLegacy(past, from, now));
      }
      expect(model.endPolicy.served.learnedFirst, fresh.endPolicy.served.learnedFirst);
    }
    expect(model.forecast(past.sublist(1), 'A', past.first.time).source, RankSource.rule);
    expect(workingDay(shanghaiClock(DateTime.utc(2026, 2, 13, 16).millisecondsSinceEpoch)), isTrue);
    expect(workingDay(DateTime.utc(2027, 2, 5)), isFalse);
    expect(workingDay(DateTime.utc(2027, 2, 14)), isTrue);
  });

  test('Session predictions are causal, bounded by context, and filtered choices never create ride evidence', () {
    final session = InteractionSession();
    const key = (PickContext.fare, false, '莘庄');
    for (int i = 0; i < 4; i++) {
      session.observe(Interaction.origin);
      if (i == 3) expect(session.next, Interaction.destination);
      session.observe(Interaction.destination);
      session.select(key, '龙华', ['莘庄', '龙华'], filtered: i != 0);
    }
    expect(session.suggestion(key), '龙华');
    expect(session.suggestion((PickContext.ledger, false, '莘庄')), isNull);
    expect(session.suggestion((PickContext.fare, false, '徐家汇')), isNull);
    expect(session.hits, greaterThan(0));
    expect(session.three, 4);
    session.clear();
    expect(session.next, isNull);
    expect(session.suggestion(key), isNull);
    expect(session.selections, 0);
  });

  test('Only matching confirmed transfers count. Reset survives queued training and an old backup', () async {
    final c = controller();
    addTearDown(c.dispose);
    c.setCalcRoute('莘庄', '龙华');
    final route = c.calcRoute()!;
    final fewer = c.network.fewestTransfersRoute(route.originID, route.destinationID)!;
    final now = nowMillis();
    for (var i = 0; i < 10; i++) {
      c.addRideRecord(
        originName: '莘庄',
        destName: '龙华',
        singleFare: 4,
        hasBusBefore: false,
        hasBusAfter: false,
        busFare: 2,
        dateMillis: now - (i + 1) * 86400000,
        roundTrip: true,
        actualLineNames: [for (final s in route.segments) c.network.line(s.lineID)!.name],
        viaStationNames: [for (final id in route.transferStationIDs) c.network.station(id)!.name],
      );
    }
    expect(c.trainingTrips.length, 10);
    expect(c.routeHint(route, fewer), contains('里程最短'));
    final backup = c.inspectBackup(c.encodeBackup().$1).$1;
    c.restartLearning();
    expect(c.trainingTrips, isEmpty);
    expect(c.routeHint(route, fewer), isNull);
    c.observe(Interaction.log);
    c.deleteLearningData();
    expect(c.state.recentQueries, isEmpty);
    expect(c.state.rideLogs.length, 20);
    expect(c.session.activity, '尚未判断');
    c.restoreBackup(backup);
    await c.learningSettled;
    expect(c.learningEnabled, isFalse);
    expect(c.learningReport, isNull);
    c.setRecommendations(personalized: true, neural: true);
    await c.learningSettled;
    expect(c.trainingTrips, isEmpty);
    expect(c.learningReport, isNull);
    expect(c.suggestRouteForPending(PendingAutoRide(timestamp: now, cityId: 'SH')), isNull);
  });

  testWidgets('Fare picker measures a search selection, ignores cancellation and leaves the ledger untouched', (tester) async {
    final c = controller();
    addTearDown(c.dispose);
    await tester.pumpWidget(ToolboxApp(controller: c));
    await tester.pumpAndSettle();
    await tester.tap(find.text('票价').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('张江高科').first);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(c.session.selections, 0);
    await tester.tap(find.text('张江高科').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).last, '徐家汇');
    await tester.pumpAndSettle();
    await tester.tap(find.text('徐家汇').last);
    await tester.pumpAndSettle();
    expect(c.state.calcDestName, '徐家汇');
    expect(c.session.selections, 1);
    expect(c.trainingTrips, isEmpty);
    expect(c.state.rideLogs, isEmpty);
    final q = c.state.recentQueries.single;
    c.adjustCalcFareOffset(1);
    expect(c.state.recentQueries.single.queriedAt, q.queriedAt);
    c.clearRecentQueries();
    expect(c.session.selections, 0);
    await tester.pumpWidget(const SizedBox());
  });
}
