// Evaluate actual offline destination suggestions, including both levels of
// hub priors, with no pinned routes, manual searches or hidden stations.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:sh_metro_toolbox/data/engine/amie_engine.dart';
import 'package:sh_metro_toolbox/data/engine/amie_hybrid_ranker.dart';
import 'package:sh_metro_toolbox/data/engine/commute_mental_model.dart';
import 'package:sh_metro_toolbox/data/models/models.dart';
import 'package:sh_metro_toolbox/data/network/city_station_atlas.dart';
import 'package:sh_metro_toolbox/data/network/metro_network.dart';

void main(List<String> args) {
  final corpus = jsonDecode(File(args[0]).readAsStringSync());
  final names = (corpus['names'] as List).cast<String>();
  final masks = Int64List.fromList((corpus['masks'] as List).cast<int>());
  final map = {for (final (i, n) in names.indexed) n: masks[i]};
  final w = AmieFoundationWeights.fromBytes(File(args[1]).readAsBytesSync());
  final network = MetroCompactNetwork(File('assets/data/shmetro_compact.json').readAsStringSync());
  final full = MetroFullMapNetwork(File('assets/data/shmetro_full_map.json').readAsStringSync());
  final atlas = CityStationAtlas.empty();
  final results = <String, List<int>>{'known': List.filled(7, 0), 'novel': List.filled(7, 0)};
  for (final user in corpus['users']) {
    var ranker = AmieHybridRanker.create(
      weights: w,
      stationNames: names,
      lineMasks: masks,
      lineMaskMap: map,
      newestFirst: const [],
    );
    final logs = <PassRideRecord>[];
    final data = MetroPersistedData(rideLogs: logs);
    for (final e in user[2]) {
      final origin = names[e[0]], dest = names[e[1]];
      final int t = e[2];
      final history = CommuteMentalModel.history(data, network, 'SH', t);
      if (history.isNotEmpty) ranker = ranker.advance(history);
      final choices = CommuteMentalModel.predictDestinations(
        data: data,
        network: network,
        fullMap: full,
        atlas: atlas,
        cityId: 'SH',
        currentOrigin: origin,
        now: DateTime.fromMillisecondsSinceEpoch(t),
        amieRanker: ranker,
      );
      final known = history.any((r) => r.from == dest || r.to == dest);
      final rank = choices.indexWhere((r) => r.stationName == dest);
      results[known ? 'known' : 'novel']![rank + 1]++;
      logs.insert(0, PassRideRecord(id: '$t', date: t, originName: origin, destName: dest, singleFare: 0));
    }
  }
  // Index 0 is a miss. Indices 1 to 6 are exact ranks.
  stdout.writeln(jsonEncode(results));
}
