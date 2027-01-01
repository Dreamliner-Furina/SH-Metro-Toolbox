// Reproducible toy sequences. These are diagnostics, not passenger accuracy.
import 'dart:math';
import 'dart:io';
import 'package:sh_metro_toolbox/data/engine/local_destination_ranker.dart';

List<Trip> scenario(int type) {
  final random = Random(73);
  final trips = <Trip>[];
  for (int i = 0; i < 124; i++) {
    final date = DateTime(2026, 1, 5 + i, 8);
    final (from, to) = switch (type) {
      0 => ('A', 'B'),
      1 => ('A', date.weekday <= 5 ? 'B' : 'C'),
      2 => ('A', i % 2 == 0 ? 'B' : 'C'),
      3 => (date.weekday <= 5 ? 'A' : 'B', 'C'),
      4 => ('A', i < 60 ? 'B' : 'C'),
      5 => ('A', ['B', 'C', 'D', 'E'][random.nextInt(4)]),
      7 => (
        'A',
        random.nextDouble() < .25
            ? ['D', 'E'][random.nextInt(2)]
            : date.weekday <= 5
            ? 'B'
            : 'C',
      ),
      8 => ('A', (date.weekday <= 5) == (i < 96) ? 'B' : 'C'),
      _ => ('A', 'new$i'),
    };
    trips.add((from: from, to: to, time: date.millisecondsSinceEpoch));
  }
  return trips.reversed.toList();
}

void main() {
  const lines = {'A': 1, 'B': 2, 'C': 3, 'D': 4, 'E': 5};
  for (final (i, name) in ['fixed', 'weekend', 'alternating', 'origin', 'drift', 'random', 'novel', 'noisy', 'reversal'].indexed) {
    final all = scenario(i);
    final history = all.skip(28).toList();
    final watch = Stopwatch()..start();
    final ranker = LocalDestinationRanker.train(history, lines);
    watch.stop();
    final times = <int>[];
    for (int n = 0; n < 120; n++) {
      final timer = Stopwatch()..start();
      ranker.rankLegacy(history, i == 3 ? null : 'A', history.first.time + 86400000);
      times.add(timer.elapsedMicroseconds);
    }
    times.sort();
    final s = i == 3 ? ranker.origins : ranker.destinations;
    // Lock both weights and activation decision before looking at four new
    // weeks. Only the list of observed trips advances after each prediction.
    final past = [...history];
    var rule = 0, deployed = 0;
    for (final t in all.take(28).toList().reversed) {
      final origin = i == 3 ? null : t.from;
      final actual = i == 3 ? t.from : t.to;
      if (stationOrder(historyPolicy(past, origin, t.time)).firstOrNull == actual) rule++;
      if (stationOrder(ranker.rankLegacy(past, origin, t.time)).firstOrNull == actual) deployed++;
      past.insert(0, t);
      past.removeLast();
    }
    stdout.writeln(
      '$name n=${s.samples} Top1 ${s.ruleFirst} -> ${s.learnedFirst}, Top3 ${s.ruleThree} -> ${s.learnedThree}, enabled=${s.enabled}, future(28) $rule -> $deployed, fit=${watch.elapsedMilliseconds}ms rank(p95)=${times[113]}us',
    );
  }
}
