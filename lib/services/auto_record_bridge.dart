// 双端原生自动记录与低功耗定位通道：
// - Android：独立 `:capture` 进程 NotificationListenerService + 按需网络粗定位 + 可选被动/低频定位；
// - iOS：原生 AppIntents（快捷指令交易自动化静默入库）+ shmetro:// 深链 + CLLocationManager 单次/显著变化定位。

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

import '../data/auto_record/transit_notification_parser.dart';

class NativeLocationFix {
  const NativeLocationFix({required this.lat, required this.lon, this.accuracy});
  final double lat;
  final double lon;
  final double? accuracy;
}

class NativeLocationStatus {
  const NativeLocationStatus({required this.foregroundGranted, required this.backgroundGranted});
  final bool foregroundGranted;
  final bool backgroundGranted;
}

class AutoRecordBridge {
  AutoRecordBridge._();

  static const _channel = MethodChannel('com.shmetro.toolbox/auto_record');

  static bool get isAndroid => !kIsWeb && Platform.isAndroid;
  static bool get isIOS => !kIsWeb && Platform.isIOS;
  static bool get isSupported => isAndroid || isIOS;

  static Future<bool> isNotificationAccessGranted() async {
    if (!isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('isNotificationAccessGranted') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openNotificationAccessSettings() async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<void>('openNotificationAccessSettings');
    } catch (_) {}
  }

  static Future<void> openAppBatterySettings() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('openAppBatterySettings');
    } catch (_) {}
  }

  static Future<void> setNativeConfig({required bool enabled, required bool locationAssist, required bool passiveLocation}) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('setNativeConfig', {
        'enabled': enabled,
        'locationAssist': locationAssist,
        'passiveLocation': passiveLocation,
      });
    } catch (_) {}
  }

  static Future<NativeLocationStatus> getLocationStatus() async {
    if (!isSupported) return const NativeLocationStatus(foregroundGranted: false, backgroundGranted: false);
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>('getLocationStatus');
      return NativeLocationStatus(foregroundGranted: raw?['foreground'] == true, backgroundGranted: raw?['background'] == true);
    } catch (_) {
      return const NativeLocationStatus(foregroundGranted: false, backgroundGranted: false);
    }
  }

  static Future<bool> requestForegroundLocation() async {
    if (!isSupported) return false;
    try {
      return await _channel.invokeMethod<bool>('requestForegroundLocation') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<NativeLocationFix?> getCurrentLocation() async {
    if (!isSupported) return null;
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>('getCurrentLocation');
      if (raw == null) return null;
      final lat = raw['lat'];
      final lon = raw['lon'];
      if (lat is! num || lon is! num) return null;
      final acc = raw['acc'];
      return NativeLocationFix(lat: lat.toDouble(), lon: lon.toDouble(), accuracy: acc is num ? acc.toDouble() : null);
    } catch (_) {
      return null;
    }
  }

  static Future<(String, List<AutoCaptureRawEvent>)?> readCaptureBatch() async {
    if (!isSupported) return null;
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>('readCaptureBatch');
      final id = raw?['id'];
      final events = raw?['events'];
      if (id is! String || events is! List) return null;
      return (
        id,
        [
          for (final item in events)
            if (item is Map) AutoCaptureRawEvent.fromMap(item),
        ],
      );
    } catch (_) {
      return null;
    }
  }

  static Future<bool> ackCaptureBatch(String id) async {
    try {
      return await _channel.invokeMethod<bool>('ackCaptureBatch', id) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<List<AutoCaptureRawEvent>> readDiagnosticLog() async {
    if (!isSupported) return const [];
    try {
      final raw = await _channel.invokeMethod<List<Object?>>('readDiagnosticLog');
      if (raw == null || raw.isEmpty) return const [];
      return [
        for (final item in raw)
          if (item is Map) AutoCaptureRawEvent.fromMap(item),
      ];
    } catch (_) {
      return const [];
    }
  }

  static Future<void> clearDiagnosticLog() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('clearDiagnosticLog');
    } catch (_) {}
  }
}
