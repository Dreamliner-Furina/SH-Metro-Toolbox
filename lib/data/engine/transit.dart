// Sparse endpoint memory and a disjoint graph decoder. See ml/transit.py.
import 'dart:math' as math;
import 'dart:typed_data';

import 'local_destination_ranker.dart' show Trip, shanghaiClock, workingDay;

class Transit {
  Transit(this.nodes, this.landmarks, this.query, this.key, this.memory, this.score, this.encoder, this.stack);
  final Float32List? encoder, stack;
  final Float32List nodes, landmarks, query, key, memory, score;

  // Row-major projection. Use a stable sigmoid identity for tanh.
  void accumulate(List<double> x, Float32List matrix, Float64List y, {int offset = 0}) {
    final width = y.length;
    for (var i = 0; i < x.length; i++) {
      if (x[i] == 0) continue;
      for (var j = 0; j < width; j++) {
        y[j] += matrix[(i + offset) * width + j] * x[i];
      }
    }
  }

  Float64List activate(Float64List y) {
    for (var j = 0; j < y.length; j++) {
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
    Float32List? standalone,
  ) {
    final dt = shanghaiClock(t);
    final h = dt.hour, w = workingDay(dt);
    int day(int ms) => (ms + 28800000) ~/ 86400000;
    final today = day(t);
    final mem = List<Float64List?>.filled(phase.length, null);
    int touched = 0;
    Float64List row(int s) {
      if (mem[s] == null) touched++;
      return mem[s] ??= Float64List(28);
    }

    var direct = 0, last = -1;
    for (final (i, event) in past.indexed) {
      final a = index[event.from], b = index[event.to];
      if (a == null || b == null || event.time >= t) continue;
      final hour = ((event.time + 28800000) ~/ 3600000) % 24;
      final rec = 1 / (i + 1);
      final origin = row(a);
      origin[0]++;
      origin[1] = math.max(rec, origin[1]);
      if (b == o) origin[2]++;
      if (hour < 11) origin[3]++;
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
      if (w == workingDay(shanghaiClock(event.time))) x[9]++;
      if (days % 7 == 0) x[10]++;
      x[11] += 1 / (1 + (hour - h).abs());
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
      touched / (past.length + 1),
      math.log(1 + (mem[o]?[0] ?? 0)) / 4,
      for (var k = 0; k < 6; k++) nodes[o * 6 + k],
    ];
    // The 17 query rows of each projection are shared. Transform the sparse
    // counts in place, then pool occupied slots only (empty history gives zero).
    final enc = encoder;
    final pooled = Float64List(12);
    final base = Float64List(12);
    final latent = Float64List(12);
    if (enc != null) accumulate(q, enc, base);
    final occupied = touched - (mem[o] == null ? 0 : 1);
    double prior = 0;
    double delta(int s) {
      double dist = 0;
      for (var k = 0; k < 8; k++) {
        dist = math.max(dist, (landmarks[8 * s + k] - landmarks[8 * o + k]).abs());
      }
      return (dist - 9).abs() / 14;
    }

    for (var s = 0; s < mem.length; s++) {
      final x = mem[s];
      if (s == o || x == null) continue;
      x[23] = x[8] / math.max(1, direct);
      x[24] = s == last ? 1 : 0;
      x.setRange(25, 28, stats, 7 * s + 4);
      for (var j = 14; j >= 0; j--) {
        x[8 + j] = math.log(1 + x[j]);
      }
      x.setRange(0, 6, nodes, 6 * s);
      x[6] = (masks[s] & masks[o]) == 0 ? 0 : 1;
      x[7] = delta(s);
      prior += x[0];
      if (enc != null) {
        latent.setAll(0, base);
        accumulate(x, enc, latent, offset: 17);
        activate(latent);
        for (var j = 0; j < 12; j++) {
          pooled[j] += latent[j];
        }
      }
    }
    final hidden = Float64List(16);
    accumulate(q, query, hidden);
    final common = Float64List(48);
    accumulate(q, memory, common);
    if (enc != null && occupied > 0) {
      final norm = math.sqrt(occupied);
      for (var j = 0; j < 12; j++) {
        pooled[j] /= norm;
      }
      accumulate(pooled, query, hidden, offset: 17);
      accumulate(pooled, memory, common, offset: 45);
    }
    activate(hidden);
    final z = Float64List(48);
    final coeff = Float64List(8);
    for (var i = 0; i < 16; i++) {
      for (var k = 0; k < 8; k++) {
        coeff[k] += hidden[i] * key[i * 8 + k];
      }
    }
    // One unit of unnormalised mass for the "new station" sentinel.
    final mass = Float64List(phase.length);
    double known = 0, novel = 0, phaseK = 0, phaseN = 0, peak = 0, phasePeak = 0;
    for (var s = 0; s < phase.length; s++) {
      if (s == o) continue;
      final x = mem[s];
      double logit = 0;
      if (x == null) {
        logit = ((masks[s] & masks[o]) == 0 ? 0.0 : coeff[6]) + delta(s) * coeff[7];
        for (var k = 0; k < 6; k++) {
          logit += nodes[6 * s + k] * coeff[k];
        }
        novel += mass[s] = math.exp(logit);
        phaseN += phase[s];
      } else {
        z.setAll(0, common);
        accumulate(x, memory, z, offset: 17);
        activate(z);
        for (var k = 0; k < 48; k++) {
          logit += z[k] * score[k];
        }
        known += mass[s] = math.exp(logit);
        peak = math.max(peak, mass[s]);
        phaseK += phase[s];
        phasePeak = math.max(phasePeak, phase[s]);
      }
    }
    final total = known + (novel == 0 ? 0 : 1);
    final fresh = novel == 0 ? 0.0 : 1 / total;
    trace?.addAll([fresh, ...coeff]);
    final output = Float32List(phase.length);
    final weights = stack;
    if (weights == null) {
      for (var s = 0; s < output.length; s++) {
        if (s == o) continue;
        final p = mass[s] / total / (mem[s] == null ? novel : 1);
        if (standalone != null) standalone[s] = p;
        output[s] = .75 * p + .25 * phase[s];
      }
      return output;
    }

    // Learn separate convex weights for branch probability, return
    // distribution, graph distribution and a uniform outlier component.
    final phaseFresh = phaseN / (phaseN + phaseK);
    final g = Float64List(4);
    accumulate([...q.take(11), prior / math.max(1, occupied), fresh, phaseFresh, peak / total, phasePeak], weights, g);
    for (var i = 0; i < 4; i++) {
      g[i] = 1 / (1 + math.exp(-g[i]));
    }
    final pNew = phaseFresh + g[0] * (fresh - phaseFresh);
    trace?.addAll([...pooled, ...g, pNew]);
    final flat = g[3] / math.max(1, phase.length - 1 - occupied);
    final returnA = (1 - pNew) * g[1] / math.max(known, 1e-30);
    final returnB = (1 - pNew) * (1 - g[1]) / math.max(phaseK, 1e-30);
    final newA = (1 - g[3]) * g[2] / math.max(novel, 1e-30);
    final newB = (1 - g[3]) * (1 - g[2]) / math.max(phaseN, 1e-30);
    for (var s = 0; s < output.length; s++) {
      if (s == o) continue;
      final seen = mem[s] != null;
      if (standalone != null) standalone[s] = mass[s] / total / (seen ? 1 : novel);
      output[s] = seen ? mass[s] * returnA + phase[s] * returnB : pNew * (mass[s] * newA + phase[s] * newB + flat);
    }
    return output;
  }
}
