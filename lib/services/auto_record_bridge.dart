// 双端原生自动记录通道：
// - Android：纯原生 Kotlin NotificationListenerService（零 Flutter 唤醒、极低功耗）+ shmetro://auto-log 深链；
// - iOS：原生 AppIntents（快捷指令「交易」自动化静默入库）+ shmetro://auto-log 深链。

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

import '../data/auto_record/transit_notification_parser.dart';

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
    } on MissingPluginException {
      return false;
    } on PlatformException {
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
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<void>('openAppBatterySettings');
    } catch (_) {}
  }

  static Future<void> setNativeEnabled(bool enabled) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('setNativeEnabled', {'enabled': enabled});
    } catch (_) {}
  }

  static Future<List<AutoCaptureRawEvent>> drainCapturedQueue() async {
    if (!isSupported) return const [];
    try {
      final raw = await _channel.invokeMethod<List<Object?>>('drainCapturedQueue');
      if (raw == null || raw.isEmpty) return const [];
      return [
        for (final item in raw)
          if (item is Map) AutoCaptureRawEvent.fromMap(item),
      ];
    } catch (_) {
      return const [];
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
