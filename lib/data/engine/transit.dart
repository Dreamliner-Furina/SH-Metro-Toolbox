// Sparse endpoint memory and a disjoint graph decoder. See ml/transit.py.
import 'dart:math' as math;
import 'dart:typed_data';

import 'local_destination_ranker.dart' show Trip, shanghaiClock, workingDay;

class Transit {
  Transit(this.nodes, this.landmarks, this.query, this.key, this.memory, this.score);
  final Float32List nodes, landmarks, query, key, memory, score;

  // Row-major projection. Use a stable sigmoid identity for tanh.
  Float64List project(List<double> x, Float32List matrix, int width) {
    final y = Float64List(width);
    for (var i = 0; i < x.length; i++) {
      if (x[i] == 0) continue;
      for (var j = 0; j < width; j++) {
        y[j] += matrix[i * width + j] * x[i];
      }
    }
    for (var j = 0; j < width; j++) {
      y[j] = 2 / (1 + math.exp(-2 * y[j])) - 1;
    }
    return y;
  }

  Float32List mix(
    Float32List phase,
    Float32List stats,
    List<Trip> past,
    int o,
    int t,
    Map<String, int> index,
    Int64List masks,
    List<double>? trace,
  ) {
    final dt = shanghaiClock(t);
    final h = dt.hour, w = workingDay(dt);
    int day(int ms) => (ms + 28800000) ~/ 86400000;
    final today = day(t);
    final mem = <int, Float64List>{};
    Float64List row(int s) => mem.putIfAbsent(s, () => Float64List(15));
    var direct = 0, last = -1;
    for (final (i, event) in past.indexed) {
      final a = index[event.from], b = index[event.to];
      if (a == null || b == null || event.time >= t) continue;
      final when = shanghaiClock(event.time);
      final rec = 1 / (i + 1);
      final origin = row(a);
      origin[0]++;
      origin[1] = math.max(rec, origin[1]);
      if (b == o) origin[2]++;
      if (when.hour < 11) origin[3]++;
      origin[4] += rec;
      final x = row(b);
      x[5]++;
      x[6] = math.max(rec, x[6]);
      x[7] += rec;
      if (a != o) continue;
      if (last < 0) last = b;
      direct++;
      final days = today - day(event.time);
      x[8]++;
      if (w == workingDay(when)) x[9]++;
      if (days % 7 == 0) x[10]++;
      x[11] += 1 / (1 + (when.hour - h).abs());
      x[12] += 1 / direct;
      x[13] = math.max(x[13], 1 / direct);
      x[14] = math.max(x[14], 1 / (1 + days));
    }
    final gap = past.isEmpty ? 0 : (t - past.first.time) / 3600000;
    final q = <double>[
      1,
      w ? 1 : 0,
      h / 24,
      h < 11 ? 1 : 0,
      h >= 16 ? 1 : 0,
      math.log(1 + past.length) / 4,
      math.log(1 + direct) / 4,
      math.log(1 + gap) / 5,
      past.isNotEmpty && index[past.first.to] == o ? 1 : 0,
      mem.length / (past.length + 1),
      math.log(1 + (mem[o]?[0] ?? 0)) / 4,
      for (var k = 0; k < 6; k++) nodes[o * 6 + k],
    ];
    final hidden = project(q, query, 16);
    final coeff = Float64List(8);
    for (var i = 0; i < 16; i++) {
      for (var k = 0; k < 8; k++) {
        coeff[k] += hidden[i] * key[i * 8 + k];
      }
    }
    // One unit of unnormalised mass for the "new station" sentinel.
    final mass = Float64List(phase.length);
    double total = 1, novel = 0;
    for (var s = 0; s < phase.length; s++) {
      if (s == o) continue;
      double dist = 0;
      for (var k = 0; k < 8; k++) {
        dist = math.max(dist, (landmarks[8 * s + k] - landmarks[8 * o + k]).abs());
      }
      final line = (masks[s] & masks[o]) == 0 ? 0.0 : 1.0;
      final delta = (dist - 9).abs() / 14;
      final x = mem[s];
      double logit = 0;
      if (x == null) {
        logit = line * coeff[6] + delta * coeff[7];
        for (var k = 0; k < 6; k++) {
          logit += nodes[6 * s + k] * coeff[k];
        }
        novel += mass[s] = math.exp(logit);
      } else {
        final input = <double>[
          ...q,
          for (var k = 0; k < 6; k++) nodes[6 * s + k],
          line,
          delta,
          for (final v in x) math.log(1 + v),
          x[8] / math.max(1, direct),
          s == last ? 1 : 0,
          for (var k = 4; k < 7; k++) stats[7 * s + k],
        ];
        final z = project(input, memory, 48);
        for (var k = 0; k < 48; k++) {
          logit += z[k] * score[k];
        }
        total += mass[s] = math.exp(logit);
      }
    }
    if (novel == 0) total--;
    trace?.addAll([novel == 0 ? 0 : 1 / total, ...coeff]);
    final output = Float32List(phase.length);
    for (var s = 0; s < output.length; s++) {
      if (s == o) continue;
      final p = mass[s] / total / (mem.containsKey(s) ? 1 : novel);
      output[s] = .75 * p + .25 * phase[s];
    }
    return output;
  }
}
