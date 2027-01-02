// TZ=Asia/Shanghai dart tool/intent_replay.dart. No ledger or network IO.
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:sh_metro_toolbox/data/engine/amie_engine.dart';
import 'package:sh_metro_toolbox/data/engine/amie_hybrid_ranker.dart';
import 'package:sh_metro_toolbox/data/engine/local_destination_ranker.dart';

import 'evaluate.dart' show stress, lines;

class _Metric {
  int count = 0, top = 0, shortlist = 0;
  double nll = 0, brier = 0;

  void record(int rank, double probability, double novelError) {
    count++;
    if (rank == 0) top++;
    if (rank >= 0 && rank < 5) shortlist++;
    nll -= log(max(1e-9, probability));
    brier += novelError * novelError;
  }

  @override
  String toString() =>
      'n=$count top1=$top top5=$shortlist NLL=${(nll / count).toStringAsFixed(4)} noveltyBrier=${(brier / count).toStringAsFixed(5)}';
}

void main(List<String> args) {
  final w = AmieFoundationWeights.fromBytes(File('assets/models/amie_foundation.bin').readAsBytesSync());
  final names = lines.keys.toList();
  final metrics = <String, _Metric>{};
  for (final scenario in ['shift', 'move', 'calendar', 'wander', 'errands', 'sparse']) {
    for (final seed in args.isEmpty ? [11, 47, 89, 101, 307] : args.map(int.parse)) {
      final model = AmieHybridRanker.create(
        weights: w,
        stationNames: names,
        lineMasks: Int64List.fromList(lines.values.toList()),
        lineMaskMap: lines,
        newestFirst: const [],
      );
      final history = <Trip>[];
      final seen = <String>{};
      final seq = stress(seed, scenario == 'sparse' ? 'wander' : scenario);
      for (final (i, trip) in seq.indexed) {
        if (scenario == 'sparse' && i % 4 != 0) continue;
        if (history.length >= 96) break;
        final result = model.predictWithObservation(history, trip.from, trip.time);
        final probs = result.observation.trace!.probabilities;
        double total = 0, novel = 0;
        for (final (j, p) in probs.indexed) {
          if (!p.isFinite || p < 0) throw StateError('invalid probability');
          total += p;
          if (!seen.contains(names[j])) novel += p;
        }
        if ((total - 1).abs() > 1e-4 || probs[names.indexOf(trip.from)] > 1e-5) throw StateError('invalid mass $total');
        final unseen = !seen.contains(trip.to);
        final rank = stationOrder(result.scores).indexOf(trip.to);
        for (final key in [scenario, 'all', if (unseen) 'unseen', if (history.length < 5) 'cold']) {
          (metrics[key] ??= _Metric()).record(rank, probs[names.indexOf(trip.to)], novel - (unseen ? 1 : 0));
        }
        seen.addAll([trip.from, trip.to]);
        history.insert(0, trip);
        model.advance(history);
      }
    }
  }
  metrics.forEach((k, v) => stdout.writeln('$k $v'));
}
