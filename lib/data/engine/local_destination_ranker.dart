// Only canonical Shanghai endpoints and timestamps enter the learning worker.
// Location fixes, payment amounts, train notes and notifications stay outside.
import 'dart:math' as math;

import 'trip_transformer.dart';

typedef Trip = ({String from, String to, int time});
typedef Candidate = ({double score, String reason, int priority});

int _bucket(int h) => h < 6 || h >= 22
    ? 3
    : h <= 10
    ? 0
    : h <= 15
    ? 1
    : 2;

/// Same historical component for chronological evaluation and serving.
/// Null origin means "where will this journey start?".
Map<String, Candidate> historyPolicy(List<Trip> recent, String? origin, int now) {
  final current = DateTime.fromMillisecondsSinceEpoch(now);
  final result = <String, Candidate>{};
  void add(String station, double value, String reason, int priority) {
    if (station == origin) return;
    final old = result[station];
    result[station] = (
      score: (old?.score ?? 0) + value,
      reason: old != null && old.priority >= priority ? old.reason : reason,
      priority: math.max(old?.priority ?? 0, priority),
    );
  }

  for (final (i, t) in recent.indexed) {
    final age = (now - t.time) / 86400000;
    if (age < 0) continue;
    final then = DateTime.fromMillisecondsSinceEpoch(t.time);
    final same = _bucket(current.hour) == _bucket(then.hour);
    final weight = math.exp(-age * math.ln2 / 21) * (same ? 1.85 : 1) * ((then.weekday <= 5) == (current.weekday <= 5) ? 1.15 : 1);
    if (origin == null) {
      add(t.from, weight, same ? '相近时段出发' : '最近出发', same ? 80 : 50);
      if (i == 0 && age <= 10 / 24) add(t.to, 3, '上次到达', 85);
    } else {
      if (i == 0 && t.to == origin && age <= 10 / 24) add(t.from, 26, '一键返程', 100);
      if (t.from == origin) {
        add(t.to, 5.2 * weight, same ? '相近时段乘过' : '从此站乘过', same ? 80 : 65);
      } else if (t.to == origin) {
        add(t.from, 3.2 * weight, '反向乘过', 60);
      } else {
        add(t.to, 1.4 * weight, '曾经到过', 40);
      }
    }
  }
  return result;
}

List<String> stationOrder(Map<String, Candidate> scores) => scores.keys.toList()
  ..sort((a, b) {
    final c = scores[b]!.score.compareTo(scores[a]!.score);
    return c == 0 ? a.compareTo(b) : c;
  });

class ReplayScore {
  int samples = 0, ruleFirst = 0, learnedFirst = 0, ruleThree = 0, learnedThree = 0, updates = 0;
  static const minimum = 12;
  final _recent = <int>[];
  int get recentGain => _recent.fold(0, (a, b) => a + b);
  bool get recentDecline => _recent.length == 8 && recentGain < 0;

  // Require actual extra first-place hits. Ties and losses stay on rules.
  bool get enabled => samples >= minimum && updates >= 4 && learnedFirst >= ruleFirst + 2 && learnedThree >= ruleThree && !recentDecline;

  void observe(List<String> rule, List<String> mixed, String actual) {
    samples++;
    _recent.add((mixed.firstOrNull == actual ? 1 : 0) - (rule.firstOrNull == actual ? 1 : 0));
    if (_recent.length > 8) _recent.removeAt(0);
    if (rule.firstOrNull == actual) ruleFirst++;
    if (mixed.firstOrNull == actual) learnedFirst++;
    if (rule.take(3).contains(actual)) ruleThree++;
    if (mixed.take(3).contains(actual)) learnedThree++;
  }
}

class LocalDestinationRanker {
  LocalDestinationRanker._(this._lines);
  static const maxHistory = 96, window = 32;
  final Map<String, int> _lines;
  final _model = TripTransformer();
  final origins = ReplayScore(), destinations = ReplayScore();
  int historySize = 0;
  int get bytes => _model.weights.lengthInBytes;
  bool get ready => origins.enabled || destinations.enabled;

  // Test then train. A group of simultaneous events never trains on itself.
  static LocalDestinationRanker train(List<Trip> newestFirst, Map<String, int> lines) {
    final model = LocalDestinationRanker._(lines);
    final events = newestFirst.take(maxHistory).toList()..sort((a, b) => a.time.compareTo(b.time));
    model.historySize = events.length;
    final adam = TripAdam();
    final past = <Trip>[];
    for (var n = 0; n < events.length;) {
      final trip = events[n];
      var end = n + 1;
      while (end < events.length && events[end].time == trip.time) {
        end++;
      }
      if (past.length >= 3 && end == n + 1) {
        for (final origin in <String?>[null, trip.from]) {
          final task = origin == null ? model.origins : model.destinations;
          final actual = origin == null ? trip.from : trip.to;
          final base = historyPolicy(past, origin, trip.time);
          final batch = model._tokens(past, origin, trip.time);
          final target = [for (final station in batch.stations) station == actual];
          final canLearn = target.contains(true) && target.contains(false);
          final p = model._model.run(batch.memory, batch.query, target: target, gradient: canLearn ? adam.gradient : null);
          if (past.length >= 8) {
            final mix = _blend(base, batch.stations, p);
            task.observe(stationOrder(base), stationOrder(mix), actual);
          }
          // Do not update until BOTH tasks have predicted this trip.
          if (canLearn) task.updates++;
        }
        if (adam.gradient.any((x) => x != 0)) adam.update(model._model);
      }
      past.insertAll(0, events.sublist(n, end));
      n = end;
    }
    return model;
  }

  Map<String, Candidate> rank(List<Trip> recent, String? origin, int now) {
    final base = historyPolicy(recent, origin, now);
    if (!(origin == null ? origins : destinations).enabled || base.length < 2) return base;
    final batch = _tokens(recent, origin, now);
    final p = _model.run(batch.memory, batch.query);
    return _blend(base, batch.stations, p);
  }

  static Map<String, Candidate> _blend(Map<String, Candidate> base, List<String> labels, Vector probabilities) {
    if (base.length < 2 || probabilities.isEmpty) return base;
    final mass = <String, double>{};
    for (var i = 0; i < labels.length; i++) {
      if (!probabilities[i].isFinite) return base;
      mass[labels[i]] = (mass[labels[i]] ?? 0) + probabilities[i];
    }
    final peak = base.values.map((e) => e.score).reduce(math.max);
    final strongest = mass.values.reduce(math.max);
    if (strongest < .38) return base;
    // A diffuse distribution changes nothing. Bound its influence on history
    // only; explicit pins, searches and public hubs are added afterwards.
    final alpha = (strongest - .3).clamp(0.0, .48);
    final result = <String, Candidate>{};
    for (final e in base.entries) {
      final score = e.value.score * (1 - alpha) + alpha * peak * (mass[e.key] ?? 0) / strongest;
      result[e.key] = (score: score, reason: e.value.reason, priority: e.value.priority);
    }
    return result;
  }

  ({List<Vector> memory, List<String> stations, Vector query}) _tokens(List<Trip> past, String? origin, int now) {
    final current = DateTime.fromMillisecondsSinceEpoch(now);
    final minute = current.hour * 60 + current.minute;
    final start = origin == null;
    final lastTrip = past.firstOrNull;
    final lineMask = _lines[origin ?? lastTrip?.to] ?? 0;
    final previousTrip = past.length > 1 ? past[1] : null;
    final lastTime = lastTrip == null ? current : DateTime.fromMillisecondsSinceEpoch(lastTrip.time);
    final angle = (minute - lastTime.hour * 60 - lastTime.minute) * math.pi / 720;
    final query = Vector.fromList([
      1,
      start ? 1 : -1,
      math.sin(minute * math.pi / 720),
      math.cos(minute * math.pi / 720),
      math.sin(current.weekday * 2 * math.pi / 7),
      math.cos(current.weekday * 2 * math.pi / 7),
      current.weekday <= 5 ? 1 : -1,
      origin == past.firstOrNull?.to ? 1 : 0,
      if (past.isEmpty) 0 else math.exp(-(now - past.first.time) / 36000000),
      math.sin(angle),
      math.cos(angle),
      lastTime.weekday == current.weekday ? 1 : 0,
      origin != null && origin == lastTrip?.from ? 1 : 0,
      (lineMask & (lineMask - 1)) != 0 ? 1 : 0,
      previousTrip != null && previousTrip.to == lastTrip?.from ? 1 : 0,
      previousTrip != null && previousTrip.from == lastTrip?.to ? 1 : 0,
    ]);
    final memory = <Vector>[];
    final stations = <String>[];
    for (final (i, r) in past.take(window).indexed) {
      final direct = r.from == origin, reverse = r.to == origin;
      final label = start || reverse ? r.from : r.to;
      if (label == origin || r.time >= now) continue;
      final dt = DateTime.fromMillisecondsSinceEpoch(r.time);
      final angle = (minute - dt.hour * 60 - dt.minute) * math.pi / 720;
      final age = (now - r.time) / 86400000;
      final previous = i + 1 < past.length ? past[i + 1] : null;
      final last = past.first;
      memory.add(
        Vector.fromList([
          1,
          start ? 1 : -1,
          math.sin(angle),
          math.cos(angle),
          current.weekday == dt.weekday ? 1 : 0,
          (current.weekday <= 5) == (dt.weekday <= 5) ? 1 : -1,
          math.exp(-age / 3),
          math.exp(-age / 21),
          direct ? 1 : 0,
          reverse ? 1 : 0,
          ((_lines[label] ?? 0) & lineMask) != 0 ? 1 : 0,
          i == 0 ? 1 : 0,
          1 / (1 + i),
          label == last.to ? 1 : 0,
          previous?.to == last.to ? 1 : 0,
          previous?.from == last.from ? 1 : 0,
        ]),
      );
      stations.add(label);
    }
    return (memory: memory, stations: stations, query: query);
  }
}
