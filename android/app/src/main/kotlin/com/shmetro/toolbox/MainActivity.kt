package com.shmetro.toolbox

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.shmetro.toolbox/auto_record"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleIncomingIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIncomingIntent(intent)
    }

    private fun handleIncomingIntent(intent: Intent?) {
        val data = intent?.data ?: return
        if (data.scheme != "shmetro" || data.host != "auto-log") return
        val parts = mutableListOf<String>()
        data.getQueryParameter("origin")?.takeIf { it.isNotBlank() }?.let { parts.add("进站：$it") }
        data.getQueryParameter("dest")?.takeIf { it.isNotBlank() }?.let { parts.add("出站：$it") }
        data.getQueryParameter("text")?.takeIf { it.isNotBlank() }?.let { parts.add(it) }
        data.getQueryParameter("amount")?.takeIf { it.isNotBlank() }?.let { parts.add("扣款 ¥$it") }
        if (parts.isNotEmpty()) {
            AutoCaptureStore.appendCaptured(
                applicationContext,
                System.currentTimeMillis(),
                "shmetro.deeplink",
                parts.joinToString(" · "),
                addToQueue = true,
            )
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "isNotificationAccessGranted" -> {
                    result.success(isNotificationListenerEnabled())
                }
                "openNotificationAccessSettings" -> {
                    try {
                        val intent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                    } catch (_: Throwable) {
                    }
                    result.success(null)
                }
                "openAppBatterySettings" -> {
                    try {
                        val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                            data = Uri.parse("package:$packageName")
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                    } catch (_: Throwable) {
                    }
                    result.success(null)
                }
                "setNativeEnabled" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    AutoCaptureStore.setEnabled(applicationContext, enabled)
                    result.success(null)
                }
                "drainCapturedQueue" -> {
                    result.success(AutoCaptureStore.drainQueue(applicationContext))
                }
                "readDiagnosticLog" -> {
                    result.success(AutoCaptureStore.readDiag(applicationContext))
                }
                "clearDiagnosticLog" -> {
                    AutoCaptureStore.clearDiag(applicationContext)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun isNotificationListenerEnabled(): Boolean {
        val enabled = Settings.Secure.getString(contentResolver, "enabled_notification_listeners") ?: return false
        return enabled.split(':').any { it.startsWith("$packageName/") }
    }
}
