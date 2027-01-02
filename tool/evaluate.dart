// TZ=Asia/Shanghai dart tool/evaluate.dart
// One row per sequence and method. Only observations before the target
// enter any fit, including the gate and the confidence estimator.
import 'dart:io';
import 'dart:math';

import 'package:sh_metro_toolbox/data/engine/local_destination_ranker.dart';
import 'package:sh_metro_toolbox/data/models/models.dart';
import 'package:sh_metro_toolbox/data/engine/commute_mental_model.dart';
import 'package:sh_metro_toolbox/data/network/city_station_atlas.dart';
import 'package:sh_metro_toolbox/data/network/metro_network.dart';

import 'baselines/main_mlp.dart' as mainline;
import 'replay_commute.dart' show scenario;

final net = MetroCompactNetwork(File('assets/data/shmetro_compact.json').readAsStringSync());
final full = MetroFullMapNetwork(File('assets/data/shmetro_full_map.json').readAsStringSync());
final atlas = CityStationAtlas.empty();
final lines = {for (final s in net.stations) s.name: s.lineIDs.fold<int>(0, (m, i) => m | (1 << i))};

List<String> mainMLP(List<Trip> past, Scores base, String origin, int now) {
  final model = mainline.LocalDestinationRanker.train([
    for (final t in past) PassRideRecord(id: '', originName: t.from, destName: t.to, date: t.time, singleFare: 3),
  ]);
  final scores = {...base};
  for (final k in stationOrder(base).take(24)) {
    final item = base[k]!;
    scores[k] = (score: item.score * (1 + model.adjustment(origin, k, now)), reason: '', priority: 0);
  }
  return stationOrder(scores);
}

List<String> count(List<Trip> past, String? origin, int time, Scores base, String kind) {
  final freq = <String, int>{};
  final day = DateTime.fromMillisecondsSinceEpoch(time);
  for (final (i, t) in past.indexed) {
    if (origin != null && origin != t.from) continue;
    final then = DateTime.fromMillisecondsSinceEpoch(t.time);
    if (kind == 'period' && ((then.weekday <= 5) != (day.weekday <= 5) || then.hour ~/ 4 != day.hour ~/ 4)) continue;
    if (kind == 'markov' && (i + 1 == past.length || past[i + 1].to != past.first.to || past[i + 1].from != past.first.from)) continue;
    if (kind == 'lastContext' && (workingDay(then) != workingDay(day) || then.hour ~/ 4 != day.hour ~/ 4)) continue;
    final k = origin == null ? t.from : t.to;
    if (kind == 'lastContext') return [k, ...stationOrder(base).where((s) => s != k)];
    freq[k] = (freq[k] ?? 0) + 1;
  }
  final order = stationOrder(base);
  final pos = {for (final (i, k) in order.indexed) k: i};
  return order..sort((a, b) {
    final d = (freq[b] ?? 0).compareTo(freq[a] ?? 0);
    return d == 0 ? pos[a]!.compareTo(pos[b]!) : d;
  });
}

class Metric {
  int n = 0, first = 0, three = 0, called = 0, won = 0, lost = 0, network = 0;
  double brier = 0;
  final trace = StringBuffer(), confidence = StringBuffer(), path = StringBuffer();
  void record(List<String> order, List<String> rule, String label, Forecast? f) {
    n++;
    final correct = order.firstOrNull == label;
    if (correct) first++;
    if (order.take(3).contains(label)) three++;
    if (order.firstOrNull != rule.firstOrNull) {
      called++;
      if (correct) won++;
      if (rule.firstOrNull == label) lost++;
    }
    if (f != null) {
      if (f.source == RankSource.neural) network++;
      path.write(f.source.name[0]);
      confidence.write(f.confidence.toStringAsFixed(4));
      confidence.write(" ");
      brier += pow(f.confidence - (correct ? 1 : 0), 2);
    }
    trace.write(correct ? '1' : '0');
  }
}

// Same visited endpoints may arise from multiple lines. Gaps, mid-day
// errands and noise deliberately violate the original daily generator.
List<Trip> stress(int seed, String name) {
  final r = Random(seed);
  final places = ['莘庄', '龙华', '徐家汇', '张江高科', '人民广场', '龙阳路', '迪士尼', '世纪大道']..shuffle(r);
  if (places.any((p) => net.stationID(p) == null)) throw StateError('Unknown Shanghai endpoint');
  final out = <Trip>[];
  for (var day = 0; out.length < 124; day++) {
    final am = DateTime(2026, 1, 5 + day, 7 + r.nextInt(2), r.nextInt(60));
    final work = workingDay(am);
    final target = switch (name) {
      'shift' => day % 4 < 2 ? 1 : 2,
      'move' =>
        day < 40
            ? 1
            : day < 74
            ? 2
            : 3,
      'wander' => 1 + r.nextInt(7),
      'calendar' => work ? 1 : 2,
      _ =>
        r.nextDouble() < .18
            ? 1 + r.nextInt(7)
            : am.weekday <= 5
            ? 1
            : 2,
    };
    void ride(int from, int to, DateTime time) {
      if (out.length < 124 && r.nextDouble() > .18) out.add((from: places[from], to: places[to], time: time.millisecondsSinceEpoch));
    }

    ride(0, target, am);
    if (r.nextDouble() < .22) ride(target, 0, am.add(const Duration(hours: 4)));
    ride(target, 0, am.add(Duration(hours: 9 + r.nextInt(4))));
  }
  return out;
}

void run(String name, int seed, List<Trip> seq, bool start, {bool cold = false, bool ablate = false}) {
  final scores = <String, Metric>{};
  final past = <Trip>[];
  final mask = name.startsWith('toy') ? const {'A': 1, 'B': 2, 'C': 3, 'D': 4, 'E': 5} : lines;
  LocalDestinationRanker? model;
  final controls = <String, LocalDestinationRanker>{};
  for (final trip in seq) {
    final n = past.length;
    if (cold || n >= 96) {
      final o = start ? null : trip.from;
      final y = start ? trip.from : trip.to;
      final t = trip.time;
      final base = historyPolicy(past, o, t);
      final rule = stationOrder(base);
      void log(String k, List<String> order, {Forecast? f, List<String>? reference}) {
        final phase = n < 96
            ? (n < 8
                  ? 'cold'
                  : n < 20
                  ? 'small'
                  : 'warm')
            : 'future';
        scores.putIfAbsent('$phase,$k', Metric.new).record(order, reference ?? rule, y, f);
      }

      log('rule', rule);
      for (final k in ['freq', 'markov', 'period', 'lastContext']) {
        log(k, count(past, o, t, base, k));
      }
      if (o != null) log('main', mainMLP(past, base, o, t));
      model = model?.advance(past) ?? LocalDestinationRanker.train(past, mask);
      log('old', stationOrder(model.rankLegacy(past, o, t)));
      log('memory', stationOrder(model.forecast(past, o, t, neural: false).scores));
      final f = model.forecast(past, o, t);
      log('hybrid', stationOrder(f.scores), f: f);
      if (o != null && cold) {
        // Real graph. Treat two old endpoints as a pin and a query. These
        // are synthetic overlays, derived solely from the available prefix.
        RecentFareQuery query(Trip r) => RecentFareQuery(id: '', originName: r.from, destName: r.to, queriedAt: r.time);
        final data = MetroPersistedData(
          rideLogs: [for (final r in past) PassRideRecord(id: '', originName: r.from, destName: r.to, singleFare: 3, date: r.time)],
          pinnedRoutes: [if (past.length > 6) query(past.last)],
          recentQueries: [if (past.length > 1) query(past[1])],
        );
        List<String> display(LocalDestinationRanker? ranker) => CommuteMentalModel.predictDestinations(
          data: data,
          network: net,
          fullMap: full,
          atlas: atlas,
          cityId: 'SH',
          currentOrigin: o,
          now: DateTime.fromMillisecondsSinceEpoch(t),
          ranker: ranker,
        ).map((s) => s.stationName).toList();
        final plain = display(null), personalized = display(model);
        log('uiRule', plain, reference: plain);
        log('uiHybrid', personalized, reference: plain);
      }
      if (ablate) {
        for (final e in {
          'noCalendar': {MemoryCue.calendar, MemoryCue.fast},
          'noChain': {MemoryCue.chain},
          'noShort': {MemoryCue.recent, MemoryCue.fast},
        }.entries) {
          final sub = controls[e.key] =
              controls[e.key]?.advance(past) ??
              LocalDestinationRanker.train(past, mask, cues: MemoryCue.values.toSet().difference(e.value), trainNeural: false);
          log(e.key, stationOrder(sub.rank(past, o, t)));
        }
      }
    }
    past.insert(0, trip);
    if (past.length > 96) past.removeLast();
  }
  for (final e in scores.entries) {
    final m = e.value;
    stdout.writeln(
      '$name,$seed,${start ? 'from' : 'to'},${e.key},${m.n},${m.first},${m.three},${m.called},${m.won},${m.lost},${m.network},${e.key.endsWith('hybrid') ? (m.brier / m.n).toStringAsFixed(5) : ''},${m.trace},${m.confidence.toString().trim()},${m.path}',
    );
  }
}

void main(List<String> args) {
  if (DateTime(2026).timeZoneOffset.inHours != 8) throw StateError('Use TZ=Asia/Shanghai');
  stdout.writeln('case,seed,task,phase,method,n,top1,top3,changed,wins,losses,neural,brier,hits,confidence,path');
  if (!args.contains('stress')) {
    for (var i = 0; i < 9; i++) {
      run('toy$i', 73, scenario(i).reversed.toList(), i == 3, ablate: true);
    }
  }
  if (!args.contains('toy')) {
    for (final seed in args.contains('development') ? [13, 47, 101, 211, 307] : [503, 617, 733, 839, 947]) {
      for (final name in ['shift', 'move', 'wander', 'calendar', 'errands']) {
        final seq = stress(seed, name);
        for (final start in [false, true]) {
          run(name, seed, seq, start, cold: true, ablate: true);
        }
      }
    }
  }
}
