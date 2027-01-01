// Per-device pairwise ranking. Weights are rebuilt in chronological order from
// the current ledger, never included in backups or shared across cities.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:sh_metro_toolbox/data/models/models.dart';

class LocalDestinationRanker {
  LocalDestinationRanker._(this._history) {
    final random = math.Random(73);
    for (var i = 0; i < _w.length; i++) {
      _w[i] = (random.nextDouble() - .5) * .65;
    }
  }

  static const inputs = 10, hidden = 12;
  // Input weights, 12 biases, 12 readout weights. A common output bias
  // cancels in a pairwise loss. No native runtime or preloaded user profile.
  final _w = Float32List(hidden * (inputs + 1));
  final _v = Float32List(hidden);
  final List<PassRideRecord> _history;
  int _comparisons = 0;
  bool get ready => _comparisons >= 4;

  static LocalDestinationRanker train(List<PassRideRecord> newestFirst) {
    final history = newestFirst.take(96).toList().reversed.toList();
    final model = LocalDestinationRanker._(history);
    if (history.length < 8) return model;
    for (var n = math.max(3, history.length - 48); n < history.length; n++) {
      final target = history[n];
      final origin = target.originName;
      final dest = target.destName;
      // Only compare previously observed choices. A novel first visit is
      // not a negative example for a regular commute.
      final candidates = <String>{};
      for (var j = n - 1; j >= 0; --j) {
        final r = history[j];
        if (r.date >= target.date) continue;
        if (r.destName != origin) candidates.add(r.destName);
        if (r.destName == origin) candidates.add(r.originName);
      }
      if (!candidates.remove(dest) || candidates.isEmpty) continue;
      final positive = model._features(n, origin, dest, target.date);
      for (final other in candidates.take(3)) {
        model._step(positive, model._features(n, origin, other, target.date));
      }
    }
    return model;
  }

  Float32List _features(int n, String from, String to, int now) {
    final x = Float32List(inputs);
    final dt = DateTime.fromMillisecondsSinceEpoch(now);
    final minute = dt.hour * 60 + dt.minute;
    for (var i = n - 1; i >= 0; i--) {
      final ride = _history[i];
      if (ride.date >= now) continue;
      final direct = ride.originName == from && ride.destName == to;
      final reverse = ride.originName == to && ride.destName == from;
      if (!direct && !reverse && ride.destName != to) continue;
      final age = (now - ride.date) / 86400000;
      final t = DateTime.fromMillisecondsSinceEpoch(ride.date);
      final delta = (minute - t.hour * 60 - t.minute).abs();
      final clock = math.exp(-math.min(delta, 1440 - delta) / 85);
      final weight = math.exp(-age * math.ln2 / 21);
      if (direct) {
        x[0] += weight;
        x[1] += weight * clock;
        if (dt.weekday == t.weekday) x[2] += weight * clock;
        if ((dt.weekday <= 5) == (t.weekday <= 5)) x[3] += weight;
        x[4] = math.max(x[4], math.exp(-age / 3));
      }
      if (reverse) {
        x[5] += weight;
        if (i == n - 1 && age <= 10 / 24) x[6] = 1;
      }
      if (ride.destName == to) {
        x[7] += weight;
        x[8] += weight * clock;
        x[9] = math.max(x[9], math.exp(-age / 7));
      }
    }
    for (final i in const [0, 1, 2, 3, 5, 7, 8]) {
      x[i] /= 2 + x[i];
    }
    return x;
  }

  double _forward(Float32List x, Float32List a) {
    var score = 0.0;
    for (var j = 0; j < hidden; ++j) {
      final idx = j * (inputs + 1);
      var z = _w[idx + inputs];
      for (var k = 0; k < inputs; ++k) {
        z += x[k] * _w[idx + k];
      }
      a[j] = z > 0 ? z : z * .05;
      score += _v[j] * a[j];
    }
    return score;
  }

  void _step(Float32List x, Float32List y) {
    final a = Float32List(hidden), b = Float32List(hidden);
    final margin = _forward(x, a) - _forward(y, b);
    final rate = .085 / (1 + math.exp(margin.clamp(-12, 12)));
    for (var j = 0; j < hidden; j++) {
      final idx = j * (inputs + 1);
      final dx = rate * _v[j] * (a[j] > 0 ? 1 : .05);
      final dy = rate * _v[j] * (b[j] > 0 ? 1 : .05);
      for (var k = 0; k < inputs; k++) {
        _w[idx + k] += dx * x[k] - dy * y[k];
      }
      _w[idx + inputs] += dx - dy;
      _v[j] += rate * (a[j] - b[j]);
    }
    _comparisons++;
  }

  double adjustment(String from, String to, int now) {
    if (!ready) return 0;
    final a = Float32List(hidden);
    final score = _forward(_features(_history.length, from, to, now), a);
    final baseline = _forward(Float32List(inputs), a);
    // Cap personalisation so a poorly supported fit cannot dominate.
    return .32 * (score - baseline).clamp(-1.0, 1.0);
  }
}
