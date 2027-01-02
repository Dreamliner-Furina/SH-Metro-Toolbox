part of 'local_destination_ranker.dart';

// Calendar exceptions from 国办发明电〔2025〕7号 and 〔2026〕10号.
// Shanghai civil time does not change when the device travels.
DateTime shanghaiClock(int ms) => DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).add(const Duration(hours: 8));

bool workingDay(DateTime day) {
  final n = day.month * 100 + day.day;
  switch (day.year) {
    case 2026:
      if (const {104, 214, 228, 509, 920, 1010}.contains(n)) return true;
      if (n <= 103 ||
          n >= 215 && n <= 223 ||
          n >= 404 && n <= 406 ||
          n >= 501 && n <= 505 ||
          n >= 619 && n <= 621 ||
          n >= 925 && n <= 927 ||
          n >= 1001 && n <= 1007) {
        return false;
      }
    case 2027:
      if (const {131, 214, 508, 926, 1009}.contains(n)) return true;
      if (n <= 103 ||
          n >= 205 && n <= 213 ||
          n >= 403 && n <= 405 ||
          n >= 501 && n <= 505 ||
          n == 609 ||
          n == 915 ||
          n >= 1001 && n <= 1007) {
        return false;
      }
    case 2028:
      // 2028 年法定节假日推演（元旦、春节 1/26、清明 4/4、五一、端午 5/28、中秋 10/3 与国庆合并）
      if (const {122, 205, 429, 930, 1014}.contains(n)) return true;
      if (n <= 103 ||
          n >= 125 && n <= 202 ||
          n >= 402 && n <= 404 ||
          n >= 501 && n <= 505 ||
          n >= 527 && n <= 529 ||
          n >= 1001 && n <= 1008) {
        return false;
      }
  }
  return day.weekday <= 5;
}

/// 是否为 ≥3 天小长假/法定长假前夜（当日为工作日、次日起连休 ≥3 天，且已到下午 14:00 后）。
bool isHolidayEve(DateTime dt) {
  if (dt.hour < 14 || !workingDay(dt)) return false;
  var offDays = 0;
  for (var d = 1; d <= 4; d++) {
    final next = DateTime.utc(dt.year, dt.month, dt.day + d);
    if (!workingDay(next)) {
      offDays++;
    } else {
      break;
    }
  }
  return offDays >= 3;
}

/// 是否为 ≥3 天法定长假返程日（当日连休 ≥3 天且次日恢复工作日，且已到 10:00 后）。
bool isHolidayReturnDay(DateTime dt) {
  if (dt.hour < 10 || workingDay(dt)) return false;
  final tomorrow = DateTime.utc(dt.year, dt.month, dt.day + 1);
  if (!workingDay(tomorrow)) return false;
  var streak = 1;
  for (var d = 1; d <= 4; d++) {
    final prev = DateTime.utc(dt.year, dt.month, dt.day - d);
    if (!workingDay(prev)) {
      streak++;
    } else {
      break;
    }
  }
  return streak >= 3;
}

enum MemoryCue {
  recent('近期常选'),
  clock('相近时间'),
  calendar('相似作息'),
  weekly('每周同日'),
  chain('行程衔接'),
  fast('近期作息');

  const MemoryCue(this.reason);
  final String reason;
}

typedef Scores = Map<String, Candidate>;

class _Vote {
  final mass = <String, double>{};
  double total = 0;
  void add(String key, double value) {
    if (value <= 0) return;
    mass[key] = (mass[key] ?? 0) + value;
    total += value;
  }

  double probability(String label) => total > 0 ? (mass[label] ?? 0) / total : 0;
}

/// Sparse, task-specific experts. No station embedding table. The prior for
/// a missing context is the historical rule, never a synthetic negative.
class _Memory {
  _Memory(this.cues);
  final Set<MemoryCue> cues;
  final _loss = List.filled(MemoryCue.values.length, 0.0);

  Map<MemoryCue, _Vote> read(List<Trip> past, String? origin, int now) {
    final votes = {for (final cue in cues) cue: _Vote()};
    final dt = shanghaiClock(now);
    final work = workingDay(dt);
    final last = past.first;
    var index = 0, similar = 0;
    for (final (i, t) in past.indexed) {
      if (origin != null && t.from != origin) continue;
      final station = origin == null ? t.from : t.to;
      final then = shanghaiClock(t.time);
      final diff = ((dt.hour - then.hour) * 60 + dt.minute - then.minute).abs();
      final clock = math.exp(-math.min(diff, 1440 - diff) / 80);
      final decay = math.exp(-(now - t.time) / (86400000 * 35));
      final same = work == workingDay(then);
      votes[MemoryCue.recent]?.add(station, math.exp(-index / 2.5) * decay);
      votes[MemoryCue.clock]?.add(station, clock * decay);
      if (same) {
        votes[MemoryCue.calendar]?.add(station, clock * decay);
        votes[MemoryCue.fast]?.add(station, clock * math.exp(-similar / 1.2) * decay);
        if (clock > .25) similar++;
      }
      if (then.weekday == dt.weekday) votes[MemoryCue.weekly]?.add(station, clock * decay);
      if (i + 1 < past.length) {
        final prev = past[i + 1];
        if (prev.time < t.time && prev.to == last.to && prev.from == last.from) {
          votes[MemoryCue.chain]?.add(station, (.25 + .75 * clock) * decay);
        }
      }
      index++;
    }
    return votes;
  }

  // Discounted log loss with a small floor, so a single surprise cannot
  // permanently eliminate an expert. All losses are from prior predictions.
  void update(Map<MemoryCue, _Vote> votes, String actual) {
    for (final e in votes.entries) {
      final i = e.key.index;
      final p = e.value.total < .2 ? .5 : e.value.probability(actual);
      _loss[i] = .87 * _loss[i] - math.log(.04 + .96 * p);
    }
  }

  Scores predict(Scores base, Map<MemoryCue, _Vote> votes) {
    if (base.length < 2) return base;
    final mix = _Vote();
    final reasons = <String, (double, String)>{};
    for (final e in votes.entries) {
      final v = e.value;
      if (v.total < .2) continue;
      final weight = math.exp(-.8 * _loss[e.key.index]) * math.min(1.0, v.total / 1.4);
      for (final station in v.mass.keys) {
        final w = weight * v.probability(station);
        mix.add(station, w);
        if (w > (reasons[station]?.$1 ?? 0)) reasons[station] = (w, e.key.reason);
      }
    }
    if (mix.total == 0) return base;
    final choice = stationOrder(base);
    final top = choice.first;
    final best = mix.mass.keys.reduce((a, b) => mix.mass[a]! >= mix.mass[b]! ? a : b);
    // Move just one candidate. Preserve every other pair, including ties.
    if (top == best || mix.probability(best) < .56 || !base.containsKey(best)) return base;
    return {...base, best: (score: base[top]!.score + .001, reason: reasons[best]!.$2, priority: 88)};
  }
}

enum RankSource { rule, memory, neural }

typedef Forecast = ({Scores scores, RankSource source, double confidence});

/// Paired prequential tests. The neural challenger must improve upon the
/// policy that was available *at that time*, not just the original rule.
class TaskPolicy {
  TaskPolicy(Set<MemoryCue> cues) : _memory = _Memory(cues);
  final _Memory _memory;
  final stats = ReplayScore(), neural = ReplayScore(), againstRule = ReplayScore(), served = ReplayScore();
  final _outcomes = <(RankSource, bool), List<bool>>{};
  int switches = 0, wins = 0, losses = 0;
  bool get allowNeural => neural.enabled && againstRule.enabled;
  bool get enabled => stats.enabled || allowNeural;

  Forecast _decide(Scores base, Scores memory, Scores? candidate) {
    final useMemory = stats.enabled && !identical(memory, base);
    final useNetwork =
        allowNeural &&
        candidate != null &&
        !identical(candidate, base) &&
        stationOrder(candidate).firstOrNull != stationOrder(base).firstOrNull &&
        (!useMemory || stationOrder(candidate).firstOrNull != stationOrder(memory).firstOrNull);
    final source = useNetwork
        ? RankSource.neural
        : useMemory
        ? RankSource.memory
        : RankSource.rule;
    final scores = useNetwork
        ? candidate
        : useMemory
        ? memory
        : base;
    final bucket = _outcomes[(source, base.length == 1)] ?? const <bool>[];
    return (scores: scores, source: source, confidence: scores.isEmpty ? 0 : (1 + bucket.where((x) => x).length) / (2 + bucket.length));
  }

  void observe(List<Trip> past, String? origin, int now, Scores base, Scores candidate, String actual, bool canLearn) {
    final votes = _memory.read(past, origin, now);
    final memory = _memory.predict(base, votes);
    if (past.length >= 8) {
      final rule = stationOrder(base);
      final cheap = identical(memory, base) ? rule : stationOrder(memory);
      final proposed = identical(candidate, base) ? rule : stationOrder(candidate);
      final decision = _decide(base, memory, candidate);
      final deployed = switch (decision.source) {
        RankSource.neural => proposed,
        RankSource.memory => cheap,
        RankSource.rule => rule,
      };
      final hit = deployed.firstOrNull == actual;
      final bucket = _outcomes.putIfAbsent((decision.source, base.length == 1), () => []);
      bucket.add(hit);
      if (bucket.length > 20) bucket.removeAt(0);
      if (decision.source != RankSource.rule) {
        switches++;
        if (hit) wins++;
        if (rule.firstOrNull == actual) losses++;
      }
      served.observe(rule, deployed, actual);
      stats.observe(rule, cheap, actual);
      neural.observe(cheap, proposed, actual);
      againstRule.observe(rule, proposed, actual);
    }
    if (base.length > 1 && base.containsKey(actual)) stats.updates++;
    if (canLearn) {
      neural.updates++;
      againstRule.updates++;
    }
    _memory.update(votes, actual);
  }
}
