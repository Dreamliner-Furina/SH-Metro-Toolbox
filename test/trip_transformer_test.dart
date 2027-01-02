import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:sh_metro_toolbox/data/engine/trip_transformer.dart';
import 'package:sh_metro_toolbox/data/engine/local_destination_ranker.dart';
import 'package:sh_metro_toolbox/data/engine/session_navigation.dart';

void main() {
  test('Repeated station mass has the right derivative in all seven projections', () {
    final m = TripTransformer();
    final random = math.Random(42);
    Vector input() => Vector.fromList(List.generate(16, (_) => random.nextDouble() * 2 - 1));
    final memory = List.generate(5, (_) => input()), query = input();
    final gradient = Vector(TripTransformer.parameters);
    final p = m.run(memory, query, target: [true, false, true, false, false], gradient: gradient);
    expect(p.reduce((a, b) => a + b), closeTo(1, 1e-6));
    double loss() {
      final y = m.run(memory, query);
      return -math.log(y[0] + y[2]);
    }

    var start = 0;
    for (final end in [256, 512, 768, 1024, 1408, 1792, 2048]) {
      var i = start;
      for (var j = start + 1; j < end; j++) {
        if (gradient[j].abs() > gradient[i].abs()) i = j;
      }
      expect(gradient[i].abs(), greaterThan(1e-6));
      final original = m.weights[i];
      const step = .002;
      m.weights[i] = original + step;
      final plus = loss();
      m.weights[i] = original - step;
      final minus = loss();
      m.weights[i] = original;
      expect(gradient[i], closeTo((plus - minus) / (2 * step), .00025), reason: 'projection at $start');
      start = end;
    }
  });

  test('Repeated trips and ambiguous timestamps do not enable a model', () {
    final history = [for (var i = 35; i >= 0; i--) (from: 'A', to: 'B', time: DateTime(2026, 1, 1 + i).millisecondsSinceEpoch)];
    final model = LocalDestinationRanker.train([history.first, ...history], {});
    expect(model.destinations.samples, 27);
    expect(model.destinations.ruleFirst, 27);
    expect(model.ready, isFalse);
  });

  test('Recent reversals veto a long-run gain', () {
    final s = ReplayScore()..updates = 20;
    for (var i = 0; i < 12; i++) {
      s.observe(['A', 'B'], ['B', 'A'], 'B');
    }
    expect(s.enabled, isTrue);
    for (var i = 0; i < 5; i++) {
      s.observe(['A', 'B'], ['B', 'A'], 'A');
    }
    expect(s.learnedFirst, greaterThan(s.ruleFirst + 2));
    expect(s.enabled, isFalse);
  });

  test('Tab prefetch needs repeated transitions and forgets after a session', () {
    final nav = SessionNavigation();
    for (var i = 0; i < 2; i++) {
      expect(nav.visit(0, 1), isNull);
      nav.visit(1, 0);
    }
    expect(nav.visit(0, 1), isNull);
    expect(nav.visit(1, 0), 1);
    nav.visit(0, 1);
    expect(nav.hits, 1);
    nav.clear();
    expect(nav.trials, 0);
    expect(nav.visit(1, 0), isNull);
  });
}
