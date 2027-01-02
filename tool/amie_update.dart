// Same harness on both revisions. Runs with the project root as cwd.
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:sh_metro_toolbox/data/engine/amie_engine.dart';
import 'package:sh_metro_toolbox/data/engine/amie_hybrid_ranker.dart';
import 'package:sh_metro_toolbox/data/engine/local_destination_ranker.dart';
import 'package:sh_metro_toolbox/data/network/metro_network.dart';

import 'benchmark_v3.dart' show printStat;
import 'evaluate.dart' show stress;

Future<AmieHybridRanker> fit(
  AmieFoundationWeights w,
  List<String> names,
  Int64List masks,
  Map<String, int> lines,
  List<Trip> history,
  AmieHybridRanker? seed,
) => Isolate.run(
  () =>
      seed?.advance(history) ??
      AmieHybridRanker.create(weights: w, stationNames: names, lineMasks: masks, lineMaskMap: lines, newestFirst: history),
);

Future<void> main(List<String> args) async {
  if (DateTime(2026).timeZoneOffset.inHours != 8) throw StateError('TZ=Asia/Shanghai');
  final network = MetroCompactNetwork(File('assets/data/shmetro_compact.json').readAsStringSync());
  final names = [for (final s in network.stations) s.name];
  final lines = {for (final s in network.stations) s.name: s.lineIDs.fold<int>(0, (m, i) => m | (1 << i))};
  final masks = Int64List.fromList(lines.values.toList());
  final bytes = File(args.firstOrNull ?? 'assets/models/amie_foundation.bin').readAsBytesSync();
  final w = AmieFoundationWeights.fromBytes(bytes);
  final samples = <String, List<int>>{};
  var witness = 0;
  for (final scenario in ['shift', 'move', 'calendar', 'errands', 'wander']) {
    final seq = stress(47, scenario);
    final trips = seq.take(96).toList().reversed.toList();
    final ranker = await fit(w, names, masks, lines, trips, null);
    final prefix = trips.skip(1).toList();
    final seed = await fit(w, names, masks, lines, prefix, null);
    for (var i = -1; i < 5; i++) {
      final timer = Stopwatch()..start();
      final next = await fit(w, names, masks, lines, trips, seed);
      final us = timer.elapsedMicroseconds;
      if (i >= 0) (samples['append95'] ??= []).add(us);
      witness += next.bayes.bayesUpdates;
    }
    for (final offset in [0, 47, -1]) {
      final key = offset == 0
          ? 'edit_latest'
          : offset < 0
          ? 'rebuild96'
          : 'edit_middle';
      for (var i = -1; i < 5; i++) {
        final past = List<Trip>.of(trips);
        if (offset >= 0) {
          final t = past[offset];
          final to = names.where((s) => s != t.from && s != t.to).elementAt(i + 1);
          past[offset] = (from: t.from, to: to, time: t.time);
        }
        // Same edit via public advance. Stable detects replacement and rebuilds.
        final timer = Stopwatch()..start();
        final r = await fit(w, names, masks, lines, past, offset < 0 ? null : ranker);
        final us = timer.elapsedMicroseconds;
        if (i >= 0) (samples[key] ??= []).add(us);
        witness += r.bayes.bayesUpdates;
      }
    }
    for (var i = 0; i < names.length; i++) {
      final timer = Stopwatch()..start();
      witness += ranker.rank(trips, names[i], seq[96].time + i * 60000).length;
      (samples['variable_query'] ??= []).add(timer.elapsedMicroseconds);
      timer.reset();
      witness += ranker.predictWithObservation(trips, names[i], seq[96].time + i * 60000).scores.length;
      (samples['full_trace'] ??= []).add(timer.elapsedMicroseconds);
    }
  }
  samples.forEach(printStat);
  stdout.writeln('bytes=${bytes.length} maxRSS=${ProcessInfo.maxRss} witness=$witness');
}
