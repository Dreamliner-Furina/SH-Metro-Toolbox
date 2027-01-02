// TZ=Asia/Shanghai dart compile exe tool/benchmark_v3.dart -o build/benchmark_v3 && build/benchmark_v3
// AOT CPU latency, memory, dynamic-routing speedup, and repo stress accuracy benchmark for AMIE.
import 'dart:io';
import 'dart:typed_data';

import 'package:sh_metro_toolbox/data/engine/amie_engine.dart';
import 'package:sh_metro_toolbox/data/engine/amie_fast_path.dart';
import 'package:sh_metro_toolbox/data/engine/amie_hybrid_ranker.dart';
import 'package:sh_metro_toolbox/data/engine/local_destination_ranker.dart';
import 'package:sh_metro_toolbox/data/network/metro_network.dart';

import 'evaluate.dart' show stress;

void printStat(String name, List<int> samples) {
  samples.sort();
  final p50 = samples[(samples.length - 1) ~/ 2];
  final p95 = samples[(samples.length * 0.95).ceil() - 1];
  final avg = samples.reduce((a, b) => a + b) / samples.length;
  stdout.writeln('$name n=${samples.length} avg=${avg.toStringAsFixed(1)}us p50=${p50}us p95=${p95}us');
}

int micros(void Function() f) {
  final w = Stopwatch()..start();
  f();
  return w.elapsedMicroseconds;
}

void main() {
  if (DateTime(2026).timeZoneOffset.inHours != 8) throw StateError('Use TZ=Asia/Shanghai');
  final net = MetroCompactNetwork(File('assets/data/shmetro_compact.json').readAsStringSync());
  final names = [for (final s in net.stations) s.name];
  final maskMap = {for (final s in net.stations) s.name: s.lineIDs.fold<int>(0, (m, i) => m | (1 << i))};
  final maskList = Int64List.fromList([for (final s in net.stations) maskMap[s.name] ?? 0]);

  final bytes = File('assets/models/amie_foundation.bin').readAsBytesSync();
  final loadUs = micros(() => AmieFoundationWeights.fromBytes(bytes));
  final weights = AmieFoundationWeights.fromBytes(bytes);
  stdout.writeln(
    'amie_load ${loadUs}us bytes=${bytes.length} (${(bytes.length / 1024).toStringAsFixed(1)} KiB) '
    'deploy_params=${weights.totalParams} d=${weights.dModel} heads=${weights.nHeads} loops=${weights.nLoops}',
  );

  final seq = stress(503, 'shift');
  final past96 = seq.take(96).toList().reversed.toList();
  final past20 = seq.take(20).toList().reversed.toList();
  final nextTrip = seq[96];

  final samples = <String, List<int>>{};
  var witness = 0;

  for (var i = 0; i < 25; i++) {
    void rec(String k, void Function() fn) {
      final us = micros(fn);
      if (i >= 5) (samples[k] ??= []).add(us);
    }

    late AmieHybridRanker r96;
    rec('amie_adapt20', () {
      witness += AmieHybridRanker.create(
        weights: weights,
        stationNames: names,
        lineMasks: maskList,
        lineMaskMap: maskMap,
        newestFirst: past20,
      ).bayes.bayesUpdates;
    });
    rec('amie_adapt96', () {
      r96 = AmieHybridRanker.create(
        weights: weights,
        stationNames: names,
        lineMasks: maskList,
        lineMaskMap: maskMap,
        newestFirst: past96,
      );
      witness += r96.bayes.bayesUpdates;
    });
    final seed = AmieHybridRanker.create(
      weights: weights,
      stationNames: names,
      lineMasks: maskList,
      lineMaskMap: maskMap,
      newestFirst: past96.skip(1).toList(),
    );
    rec('amie_append96', () {
      witness += seed.advance(past96).bayes.bayesUpdates;
    });
    for (var j = 0; j < 20; j++) {
      rec('rule_baseline', () {
        witness += historyPolicy(past96, nextTrip.from, nextTrip.time).length;
      });
      rec('amie_fast_path', () {
        witness += r96.bayes.predict(past96, nextTrip.from, nextTrip.time).pFast.length;
      });
      rec('amie_neural_zero', () {
        witness += r96.neural.infer(const [], nextTrip.from, nextTrip.time, captureAttention: false).probs.length;
      });
      rec('amie_neural_32', () {
        witness += r96.neural.infer(past96, nextTrip.from, nextTrip.time, captureAttention: false).probs.length;
      });
      rec('amie_routed_full', () {
        witness += r96.predictWithObservation(past96, nextTrip.from, nextTrip.time).observation.candidates.length;
      });
    }
  }

  samples.forEach(printStat);
  stdout.writeln('witness=$witness processMaxRSS=${ProcessInfo.maxRss}');

  // Compare cold-start (0..19) and mature (96..123) on repo held-out stress seeds
  var coldN = 0, coldRule = 0, coldV2 = 0, coldAmie = 0;
  var futN = 0, futRule = 0, futV2 = 0, futAmie = 0, futFastExits = 0;
  for (final seed in [503, 617, 733, 839, 947]) {
    for (final name in ['shift', 'move', 'wander', 'calendar', 'errands']) {
      final traj = stress(seed, name);
      final past = <Trip>[];
      LocalDestinationRanker? v2;
      var amie = AmieHybridRanker.create(
        weights: weights,
        stationNames: names,
        lineMasks: maskList,
        lineMaskMap: maskMap,
        newestFirst: const [],
      );
      for (final trip in traj) {
        final n = past.length;
        if (n < 20 || n >= 96) {
          final base = historyPolicy(past, trip.from, trip.time);
          final rTop = stationOrder(base).firstOrNull;
          v2 = v2?.advance(past) ?? LocalDestinationRanker.train(past, maskMap);
          final v2Top = stationOrder(v2.rank(past, trip.from, trip.time)).firstOrNull;
          amie = amie.advance(past);
          final aOut = amie.predictWithObservation(past, trip.from, trip.time);
          final aTop = stationOrder(aOut.scores).firstOrNull;
          if (n < 20) {
            coldN++;
            if (rTop == trip.to) coldRule++;
            if (v2Top == trip.to) coldV2++;
            if (aTop == trip.to) coldAmie++;
          } else {
            futN++;
            if (rTop == trip.to) futRule++;
            if (v2Top == trip.to) futV2++;
            if (aTop == trip.to) futAmie++;
            if (aOut.observation.computePath == AmieComputePath.fastExit) futFastExits++;
          }
        }
        past.insert(0, trip);
        if (past.length > 96) past.removeLast();
      }
    }
  }
  stdout.writeln('repo_heldout_dest cold(0..19) n=$coldN rule=$coldRule v2=$coldV2 amie=$coldAmie');
  stdout.writeln('repo_heldout_dest future(96..123) n=$futN rule=$futRule v2=$futV2 amie=$futAmie fastExits=$futFastExits');
}
