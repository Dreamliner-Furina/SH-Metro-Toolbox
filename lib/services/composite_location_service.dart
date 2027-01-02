// 只使用系统授权的位置和内置站点表。无权限时保留手动选站。
import '../data/network/city_station_atlas.dart';
import 'auto_record_bridge.dart';

enum LocationPrecision {
  gps('系统定位');

  const LocationPrecision(this.label);
  final String label;
}

class CompositeLocationResult {
  const CompositeLocationResult({
    required this.precision,
    required this.city,
    this.nearestStation,
    this.distanceMeters,
    required this.lat,
    required this.lon,
    required this.timestamp,
  });

  final LocationPrecision precision;
  final MetroCity city;
  final GeoStation? nearestStation;
  final double? distanceMeters;
  final double lat;
  final double lon;
  final int timestamp;

  String get shortLabel {
    if (nearestStation != null && distanceMeters != null) {
      final dist = distanceMeters! >= 1000 ? '${(distanceMeters! / 1000).toStringAsFixed(1)} km' : '${distanceMeters!.round()} m';
      return '${city.shortName}·${nearestStation!.name} · 约 $dist';
    }
    if (nearestStation != null) {
      return '${city.shortName}·${nearestStation!.name}';
    }
    return '${city.name}（${precision.label}）';
  }
}

class CompositeLocationService {
  CompositeLocationService._();

  static Future<CompositeLocationResult?> resolve(CityStationAtlas atlas, {bool requestPermissionIfNeeded = false}) async {
    if (atlas.cities.isEmpty || !AutoRecordBridge.isSupported) return null;
    final status = await AutoRecordBridge.getLocationStatus();
    if (!status.foregroundGranted && (!requestPermissionIfNeeded || !await AutoRecordBridge.requestForegroundLocation())) {
      return null;
    }
    final fix = await AutoRecordBridge.getCurrentLocation();
    if (fix == null || !fix.lat.isFinite || !fix.lon.isFinite) return null;
    final near = atlas.nearestStation(fix.lat, fix.lon, maxDistanceMeters: 2200);
    final city = near?.city ?? atlas.detectCity(fix.lat, fix.lon);
    if (city == null) return null;
    final accurate = fix.accuracy == null || (fix.accuracy! >= 0 && fix.accuracy! <= 500);
    return CompositeLocationResult(
      precision: LocationPrecision.gps,
      city: city,
      nearestStation: accurate ? near?.station : null,
      distanceMeters: accurate ? near?.distanceMeters : null,
      lat: fix.lat,
      lon: fix.lon,
      timestamp: DateTime.now().millisecondsSinceEpoch,
    );
  }
}
