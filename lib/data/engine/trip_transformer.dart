// A single Transformer decoder block, evaluated at the final (query) position.
// Earlier tokens are read-only memory: each training example contains a strict
// prefix. The pointer loss marginalizes all occurrences of the same station.
import 'dart:math' as math;
import 'dart:typed_data';

typedef Vector = Float32List;

class TripTransformer {
  static const width = 16, heads = 2, _d = width ~/ heads, _ff = 24;
  static const _q = 0, _k = width * width, _v = _k * 2, _o = _k * 3;
  static const _up = _k * 4, _down = _up + width * _ff, _pointer = _down + width * _ff;
  static const parameters = _pointer + _k;
  final weights = Vector(parameters);

  TripTransformer() {
    final random = math.Random(2027);
    for (var i = 0; i < parameters; i++) {
      weights[i] = (random.nextDouble() - .5) * .54;
    }
  }

  Vector _project(int offset, Vector x, [int n = width]) {
    final y = Vector(n);
    for (var i = 0; i < n; i++) {
      var sum = 0.0;
      for (var j = 0; j < x.length; j++) {
        sum += weights[offset + i * x.length + j] * x[j];
      }
      y[i] = sum;
    }
    return y;
  }

  static void _softmax(Vector x) {
    final max = x.reduce(math.max);
    var sum = 0.0;
    for (var i = 0; i < x.length; i++) {
      x[i] = math.exp(x[i] - max);
      sum += x[i];
    }
    for (var i = 0; i < x.length; i++) {
      x[i] /= sum;
    }
  }

  static double _dot(Vector a, Vector b, int start, int n) {
    var sum = 0.0;
    for (var i = start; i < start + n; i++) {
      sum += a[i] * b[i];
    }
    return sum / math.sqrt(n);
  }

  // Training and serving share an identical forward pass. No gradient tape
  // or optimizer state is retained by the inference model.
  Vector run(List<Vector> memory, Vector query, {List<bool>? target, Vector? gradient}) {
    final n = memory.length;
    if (n == 0) return Vector(0);
    final q = _project(_q, query);
    final keys = [for (final x in memory) _project(_k, x)];
    final values = [for (final x in memory) _project(_v, x)];
    final mix = Vector(width);
    final attention = <Vector>[];
    for (var h = 0; h < heads; h++) {
      final start = h * _d;
      final a = Vector(n);
      for (var i = 0; i < n; i++) {
        a[i] = _dot(q, keys[i], start, _d);
      }
      _softmax(a);
      attention.add(a);
      for (var i = 0; i < n; i++) {
        for (var j = start; j < start + _d; j++) {
          mix[j] += a[i] * values[i][j];
        }
      }
    }
    final r = _project(_o, mix);
    var ss = 0.0;
    for (var j = 0; j < width; j++) {
      r[j] += query[j];
      ss += r[j] * r[j];
    }
    final scale = 1 / math.sqrt(ss / width + 1e-5);
    for (var j = 0; j < width; j++) {
      r[j] *= scale;
    }
    final mid = _project(_up, r, _ff);
    for (var j = 0; j < _ff; j++) {
      if (mid[j] < 0) mid[j] *= .05;
    }
    final out = _project(_down, mid);
    for (var j = 0; j < width; j++) {
      out[j] += r[j];
    }
    final pointer = _project(_pointer, out);
    final p = Vector(n);
    for (var i = 0; i < n; i++) {
      p[i] = _dot(pointer, memory[i], 0, width);
    }
    _softmax(p);
    if (gradient == null || target == null) return p;

    // d[-log sum(p_i, label_i == y)] / d(logits)
    double mass = 0;
    for (var i = 0; i < n; i++) {
      if (target[i]) mass += p[i];
    }
    if (mass <= 1e-12) return p;
    final dp = Vector(width);
    for (var i = 0; i < n; i++) {
      final g = (p[i] - (target[i] ? p[i] / mass : 0)) / math.sqrt(width);
      for (var j = 0; j < width; j++) {
        dp[j] += g * memory[i][j];
      }
    }

    // Backpropagate through a linear projection, accumulating shared K/V gradients.
    Vector back(int offset, Vector x, Vector dy, {bool inputs = true}) {
      final dx = Vector(inputs ? x.length : 0);
      for (var i = 0; i < dy.length; i++) {
        for (var j = 0; j < x.length; j++) {
          final k = offset + i * x.length + j;
          gradient[k] += dy[i] * x[j];
          if (inputs) dx[j] += weights[k] * dy[i];
        }
      }
      return dx;
    }

    final dout = back(_pointer, out, dp);
    final dm = back(_down, mid, dout);
    for (var j = 0; j < _ff; j++) {
      if (mid[j] < 0) dm[j] *= .05;
    }
    final dr = back(_up, r, dm);
    var radial = 0.0;
    for (var j = 0; j < width; j++) {
      dr[j] += dout[j];
      radial += dr[j] * r[j] / width;
    }
    for (var j = 0; j < width; j++) {
      dr[j] = scale * (dr[j] - r[j] * radial);
    }
    final dMix = back(_o, mix, dr);
    final dq = Vector(width);
    for (var i = 0; i < n; i++) {
      final dk = Vector(width), dv = Vector(width);
      for (var h = 0; h < heads; h++) {
        final start = h * _d;
        final a = attention[h][i];
        var delta = 0.0;
        for (var j = start; j < start + _d; j++) {
          dv[j] = a * dMix[j];
          delta += dMix[j] * (values[i][j] - mix[j]);
        }
        final g = delta * a / math.sqrt(_d);
        for (var j = start; j < start + _d; j++) {
          dq[j] += g * keys[i][j];
          dk[j] = g * q[j];
        }
      }
      back(_k, memory[i], dk, inputs: false);
      back(_v, memory[i], dv, inputs: false);
    }
    back(_q, query, dq, inputs: false);
    return p;
  }
}

class TripAdam {
  final _m = Vector(TripTransformer.parameters), _v = Vector(TripTransformer.parameters);
  final gradient = Vector(TripTransformer.parameters);
  int steps = 0;
  void update(TripTransformer model) {
    steps++;
    final rate = .005 * math.sqrt(1 - math.pow(.999, steps)) / (1 - math.pow(.9, steps));
    for (var i = 0; i < gradient.length; i++) {
      final g = gradient[i].clamp(-1.0, 1.0);
      _m[i] = .9 * _m[i] + .1 * g;
      _v[i] = .999 * _v[i] + .001 * g * g;
      model.weights[i] -= rate * _m[i] / (math.sqrt(_v[i]) + 1e-8);
      gradient[i] = 0;
    }
  }
}
