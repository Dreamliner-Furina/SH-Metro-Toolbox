// Shared destination head trained on causal, out-of-sample Dart distributions.
// Feature order and units must match ml/train_residual.py.
import 'dart:math' as math;
import 'dart:typed_data';

import 'local_destination_ranker.dart' show Trip, shanghaiClock, workingDay;

class AmieResidual {
  AmieResidual(this.station, this.inputWeights, this.bias, this.outputWeights, this.phaseEvidence);
  final bool phaseEvidence;

  final Float32List station, inputWeights, bias, outputWeights;
  int get hidden => bias.length;
  static const features = 20;

  // Reuse only the contribution of public station metadata. Never cache trips.
  late final _static = _projectStations();
  Float32List _projectStations() {
    final values = Float32List(station.length ~/ 7 * hidden);
    for (var s = 0; s < station.length ~/ 7; s++) {
      for (var j = 0; j < hidden; j++) {
        var v = bias[j];
        for (var k = 0; k < 5; k++) {
          v += inputWeights[j * features + 8 + k] * station[s * 7 + 2 + k];
        }
        values[s * hidden + j] = v;
      }
    }
    return values;
  }

  // Compare a stationary origin marginal to six independent partitions of
  // Shanghai calendar days. Back off to the running marginal in empty phases.
  void _phase(Float32List stats, List<(int, int)> events, int today, List<double>? trace) {
    if (events.isEmpty) return;
    final totals = <int, int>{};
    final bins = List.generate(6, (_) => <int, Map<int, int>>{});
    final scores = [0.0, ...List.filled(6, -math.log(6))];
    var count = 0;
    for (final (day, b) in events.reversed) {
      final prior = ((totals[b] ?? 0) + 1 / 414) / (count + 1);
      for (var i = 0; i < 6; i++) {
        final row = bins[i].putIfAbsent(day % (i + 2), () => {-1: 0});
        final hits = row[b] ?? 0;
        scores[i + 1] += math.log((1 + hits / prior) / (1 + row[-1]!));
        row[b] = hits + 1;
        row[-1] = row[-1]! + 1;
      }
      totals[b] = (totals[b] ?? 0) + 1;
      count++;
    }
    final maxScore = scores.reduce(math.max);
    var den = 0.0;
    for (var j = 0; j < scores.length; j++) {
      scores[j] = math.exp(scores[j] - maxScore);
      den += scores[j];
    }
    for (var j = 0; j < scores.length; j++) {
      scores[j] /= den;
    }
    trace?.addAll(scores);
    for (final e in totals.entries) {
      final base = (e.value + 1 / 414) / (count + 1);
      var prob = scores[0] * base;
      for (var i = 0; i < 6; i++) {
        final row = bins[i][today % (i + 2)];
        prob += scores[i + 1] * ((row?[e.key] ?? 0) + base) / (1 + (row?[-1] ?? 0));
      }
      final off = 7 * e.key;
      stats[off + 4] = prob;
      stats[off + 5] = math.log(prob / base);
      stats[off + 6] = 1 - scores[0];
    }
  }

  Float32List predict(
    Float32List raw,
    List<Trip> recent,
    int origin,
    int now,
    Map<String, int> index,
    Int64List masks, {
    List<double>? phaseTrace,
    Float32List? buffer,
  }) {
    final direct = <(int, int)>[];
    final n = raw.length;
    final dt = shanghaiClock(now);
    final stats = buffer ?? Float32List(n * 7);
    final touched = <int>{};
    int day(int t) => (t + 28800000) ~/ 86400000;
    for (final (i, trip) in recent.indexed) {
      final a = index[trip.from], b = index[trip.to];
      if (trip.time >= now || a == null || b == null) continue;
      touched
        ..add(a)
        ..add(b);
      stats[7 * a]++;
      final off = 7 * b;
      stats[off + 1]++;
      if (a != origin) continue;
      stats[off + 2]++;
      if (stats[off + 3] == 0) stats[off + 3] = 1 / (i + 1);
      if (phaseEvidence) {
        direct.add((day(trip.time), b));
        continue;
      }
      final days = day(now) - day(trip.time);
      if (days > 0) {
        if (days % 3 == 0) stats[off + 4]++;
        if (days % 4 == 0) stats[off + 5]++;
        if (days % 7 == 0) stats[off + 6]++;
      }
    }
    if (phaseEvidence) _phase(stats, direct, day(now), phaseTrace);
    final w = inputWeights;
    final h = hidden;
    final common = Float32List(h);
    final high = raw.reduce(math.max);
    final size = math.log(1 + recent.length) / 4;
    final work = workingDay(dt) ? 1 : 0;
    for (var j = 0; j < h; j++) {
      final k = j * features;
      common[j] = w[k + 2] * high + w[k + 3] * size + w[k + 4] * work + w[k + 5] * (dt.hour / 12 - 1);
    }
    final projected = _static;
    final logits = Float32List(n);
    var maxLogit = double.negativeInfinity;
    for (var s = 0; s < n; s++) {
      if (s == origin) continue;
      final x = station[s * 7] - station[origin * 7], y = station[s * 7 + 1] - station[origin * 7 + 1];
      final dist = math.sqrt(x * x + y * y);
      final line = (masks[s] & masks[origin]) != 0;
      final logP = math.log(math.max(raw[s], 1e-10));
      var sum = logP;
      final seen = touched.contains(s);
      if (seen) {
        for (var k = 0; k < 7; k++) {
          if (k != 3 && (!phaseEvidence || k < 3)) stats[7 * s + k] = math.log(1 + stats[7 * s + k]);
        }
      }
      for (var j = 0; j < h; j++) {
        final off = j * features;
        var v = common[j] + projected[s * h + j] + w[off] * logP / 8 + w[off + 1] * raw[s] + (line ? w[off + 6] : 0) + w[off + 7] * dist;
        if (seen) {
          for (var k = 0; k < 7; k++) {
            v += stats[7 * s + k] * w[off + 13 + k];
          }
        }
        if (v > 0) sum += outputWeights[j] * v;
      }
      logits[s] = sum;
      maxLogit = math.max(maxLogit, sum);
    }
    var mass = 0.0;
    for (var s = 0; s < n; s++) {
      if (s == origin) continue;
      logits[s] = math.exp(logits[s] - maxLogit);
      mass += logits[s];
    }
    for (var s = 0; s < n; s++) {
      logits[s] /= mass;
    }
    return logits;
  }
}
