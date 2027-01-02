import 'dart:math' as math;
import 'dart:typed_data';

import 'local_destination_ranker.dart';
import 'shanghai_station_semantics.dart';

/// Posterior correction for the event "the next endpoint is new". Learn a
/// bounded offset, separately for familiar and unfamiliar departure stations.
/// Updates use observed trips only. UI queries are read-only.
class IntentCalibration {
  final _bias = [0.0, 0.0];
  final _gain = [0.0, 0.0];
  List<double> get offsets => List.unmodifiable(_bias);

  void restore(IntentCalibration other) {
    _bias.setAll(0, other._bias);
    _gain.setAll(0, other._gain);
  }

  void observe(IntentEstimate estimate, bool unseen) {
    final i = estimate.familiar ? 1 : 0;
    final observed = unseen ? 1.0 : 0.0;
    final baselineError = estimate.baselineMass - observed;
    final adaptedError = estimate.trialMass - observed;
    // Require prequential improvement on this user's binary Brier score.
    _gain[i] = .92 * _gain[i] + baselineError * baselineError - adaptedError * adaptedError;
    _bias[i] = (.96 * _bias[i] - .65 * adaptedError).clamp(-1.5, 1.5);
  }

  IntentEstimate estimate({
    required Float32List prior,
    required List<String> names,
    required Int64List masks,
    required int origin,
    required List<Trip> history,
    required Set<String> visited,
    required int now,
    bool useOffsets = true,
  }) {
    final start = names[origin];
    final clock = shanghaiClock(now);
    final context = <Trip>[];
    var familiar = false;
    final days = <int>{};
    for (final t in history) {
      if (t.from != start || t.time >= now) continue;
      familiar = true;
      final then = shanghaiClock(t.time);
      final delta = ((then.hour - clock.hour) * 60 + then.minute - clock.minute).abs();
      if (math.min(delta, 1440 - delta) > 120 || workingDay(clock) != workingDay(then)) continue;
      // Repeated taps on one day are not independent evidence of a new routine.
      if (days.add(then.millisecondsSinceEpoch ~/ Duration.millisecondsPerDay)) context.add(t);
      if (context.length == 10) break;
    }
    String? shifted;
    if (context.length >= 7 && now - context[1].time < 15 * Duration.millisecondsPerDay && context[0].to == context[1].to) {
      final old = context.skip(2);
      final priorHabit = old.where((t) => t.to == context[2].to).length;
      if (context[0].to != context[2].to && priorHabit == old.length) shifted = context[0].to;
    }

    // Back off the synthetic spatial prior within the novel set. A small
    // topology/landmark component preserves support for low-probability stops.
    final out = Float32List(prior.length);
    var newSum = 0.0, knownSum = 0.0, backoffSum = 0.0;
    for (var i = 0; i < prior.length; i++) {
      if (i == origin) continue;
      if (visited.contains(names[i])) {
        knownSum += prior[i];
      } else {
        newSum += prior[i];
        final landmark = ShanghaiStationSemantics.of(names[i]);
        var links = masks[i];
        var lines = 0;
        while (links > 0) {
          links &= links - 1;
          lines++;
        }
        final centrality = math.max(1, lines);
        out[i] = (1 + centrality * centrality + 5 * (landmark?.weight ?? 0.0)) * ((masks[origin] & masks[i]) != 0 ? 1.5 : 1.0);
        backoffSum += out[i];
      }
    }
    final bucket = familiar ? 1 : 0;
    final offset = useOffsets ? _bias[bucket] : 0.0;
    final odds = math.exp(offset);
    final trial = backoffSum == 0
        ? 0.0
        : knownSum == 0
        ? 1.0
        : newSum * odds / (knownSum + newSum * odds);
    final baseline = newSum / (knownSum + newSum);
    final mass = _gain[bucket] > .01 && useOffsets ? trial : baseline;
    final mix = context.length < 2 ? .10 : .04;
    final changedId = shifted == null ? -1 : names.indexOf(shifted);
    final shiftWeight = changedId > -1 && changedId != origin ? .50 : 0.0;
    for (var i = 0; i < prior.length; i++) {
      if (i == origin) continue;
      final p = out[i] == 0
          ? (1.0 - mass) * prior[i] / math.max(knownSum, 1e-30)
          : mass * ((1 - mix) * prior[i] / math.max(newSum, 1e-30) + mix * out[i] / backoffSum);
      out[i] = (1 - shiftWeight) * p + (i == changedId ? shiftWeight : 0);
    }
    return IntentEstimate(out, mass * (1 - shiftWeight), baseline, trial, familiar, context.length, shifted);
  }
}

class IntentEstimate {
  const IntentEstimate(this.probabilities, this.novelMass, this.baselineMass, this.trialMass, this.familiar, this.support, this.shifted);
  final Float32List probabilities;
  final double novelMass, baselineMass, trialMass;
  final bool familiar;
  final int support;
  final String? shifted;
}
