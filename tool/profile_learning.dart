// AOT CPU microbenchmark, not a mobile energy or frame measurement.
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'package:sh_metro_toolbox/data/engine/local_destination_ranker.dart';
import 'package:sh_metro_toolbox/data/engine/trip_transformer.dart';
import 'evaluate.dart' show stress, lines;

// Symmetric signed weight-only round trip, one FP32 scale per projection.
// Calculations still run in FP32. No native kernel speedup is implied.
void roundTrip(Vector weights, int bits) {
  final limit = (1 << (bits - 1)) - 1;
  final codes = Int8List(weights.length);
  var start = 0;
  for (final end in [256, 512, 768, 1024, 1408, 1792, 2048]) {
    var peak = 0.0;
    for (int i = start; i < end; i++) {
      peak = max(peak, weights[i].abs());
    }
    if (peak > 0) {
      final scale = Float32List.fromList([peak / limit]).first;
      for (int i = start; i < end; i++) {
        codes[i] = (weights[i] / scale).round().clamp(-limit, limit);
        weights[i] = codes[i] * scale;
      }
    }
    start = end;
  }
}

void printTime(String name, List<int> samples) {
  samples.sort();
  stdout.writeln(
    '$name n=${samples.length} p50=${samples[(samples.length - 1) ~/ 2]}us p95=${samples[(samples.length * .95).ceil() - 1]}us',
  );
}

int micros(void Function() f) {
  final watch = Stopwatch()..start();
  f();
  return watch.elapsedMicroseconds;
}

Future<LocalDestinationRanker> worker(List<Trip> history, Map<String, int> masks, LocalDestinationRanker? seed) =>
    Isolate.run(() => seed?.advance(history) ?? LocalDestinationRanker.train(history, masks));

Future<void> main() async {
  if (DateTime(2026).timeZoneOffset.inHours != 8) throw StateError('Use TZ=Asia/Shanghai');
  final data = stress(503, 'shift');
  final past = data.take(96).toList().reversed.toList();
  final t = data[96];
  final cold = micros(() => LocalDestinationRanker.train(past, lines));
  stdout.writeln('first fit including lazy network index ${cold}us');
  final samples = <String, List<int>>{};
  var witness = 0;
  for (var i = 0; i < 45; i++) {
    void time(String name, void Function() f) {
      final us = micros(f);
      if (i >= 5) (samples[name] ??= []).add(us);
    }

    late LocalDestinationRanker model;
    time('fit96', () => model = LocalDestinationRanker.train(past, lines));
    time('memory96', () => LocalDestinationRanker.train(past, lines, trainNeural: false));
    final seed = LocalDestinationRanker.train(past.skip(1).toList(), lines);
    time('append96', () => seed.advance(past));
    for (var j = 0; j < 20; j++) {
      final origin = j.isEven ? null : t.from;
      time('rank', () => witness += stationOrder(model.rank(past, origin, t.time)).length);
      time('rule', () => witness += stationOrder(historyPolicy(past, origin, t.time)).length);
    }
    for (final incremental in [false, true]) {
      final prefix = incremental ? LocalDestinationRanker.train(past.skip(1).toList(), lines) : null;
      final watch = Stopwatch()..start();
      witness += (await worker(past, lines, prefix)).historySize;
      if (i >= 5) (samples[incremental ? 'workerAppend' : 'workerFit'] ??= []).add(watch.elapsedMicroseconds);
    }
  }
  samples.forEach(printTime);
  stdout.writeln('witness=$witness processMaxRSS=${ProcessInfo.maxRss}');
  final changed = <int, int>{}, hits = <int, int>{};
  var trials = 0, first = 0;
  for (final seed in [503, 617, 733, 839, 947]) {
    for (final name in ['shift', 'calendar', 'move', 'wander', 'errands']) {
      final seq = stress(seed, name);
      final history = seq.take(96).toList().reversed.toList();
      final m = LocalDestinationRanker.train(history, lines);
      for (final trip in seq.skip(96)) {
        for (final o in [null, trip.from]) {
          if (!(o == null ? m.origins : m.destinations).enabled) continue;
          final target = o == null ? trip.from : trip.to;
          final fp = stationOrder(m.rankLegacy(history, o, trip.time)).firstOrNull;
          if (fp == target) first++;
          trials++;
          for (final bits in [8, 4]) {
            final q = stationOrder(m.rankLegacy(history, o, trip.time, simulatePrecision: (w) => roundTrip(w, bits))).firstOrNull;
            changed[bits] = (changed[bits] ?? 0) + (q != fp ? 1 : 0);
            hits[bits] = (hits[bits] ?? 0) + (q == target ? 1 : 0);
          }
        }
        history.insert(0, trip);
        history.removeLast();
      }
    }
  }
  stdout.writeln('frozen old gate n=$trials fp32=$first quantized=$hits top1Changes=$changed');
}
