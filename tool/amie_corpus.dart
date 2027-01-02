// CPU benchmark adapter. Copied into a private build tree by amie_replay.py.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:sh_metro_toolbox/data/engine/amie_engine.dart';
import 'package:sh_metro_toolbox/data/engine/amie_hybrid_ranker.dart';
import 'package:sh_metro_toolbox/data/engine/local_destination_ranker.dart';

void main(List<String> args) {
  final data = jsonDecode(File(args[0]).readAsStringSync());
  final names = (data['names'] as List).cast<String>();
  final masks = Int64List.fromList((data['masks'] as List).cast<int>());
  final map = {for (final (i, n) in names.indexed) n: masks[i]};
  final weights = AmieFoundationWeights.fromBytes(File(args[1]).readAsBytesSync());
  final sink = File(args[2]).openSync(mode: FileMode.write);
  for (final item in data['users']) {
    var r = AmieHybridRanker.create(weights: weights, stationNames: names, lineMasks: masks, lineMaskMap: map, newestFirst: const []);
    final past = <Trip>[];
    for (final e in item[2]) {
      final String origin = names[e[0]];
      final int now = e[2];
      if (past.isNotEmpty && past.first.time >= now) throw StateError('Unordered history');
      if (past.isNotEmpty) r = r.advance(past);
      final out = r.predictWithObservation(past, origin, now);
      final order = stationOrder(out.scores);
      final dest = names[e[1]];
      final row = Float32List.fromList([
        ...out.observation.trace!.probabilities,
        order.indexOf(dest).toDouble(),
        r.wBayes,
        out.observation.neuralPathMicros == 0 ? 1 : 0,
      ]);
      sink.writeFromSync(row.buffer.asUint8List());
      past.insert(0, (from: origin, to: dest, time: now));
      if (past.length > 96) past.removeLast();
    }
  }
  sink.closeSync();
}
