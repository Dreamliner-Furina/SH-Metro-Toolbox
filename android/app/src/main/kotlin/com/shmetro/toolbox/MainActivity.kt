package com.shmetro.toolbox

import android.Manifest
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.provider.Settings
import androidx.core.app.ActivityCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.shmetro.toolbox/auto_record"
        private const val REQ_LOCATION = 2309
    }

    private var pendingLocationResult: MethodChannel.Result? = null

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
        val scheme = if (packageName.endsWith(".transit")) "shmetro-transit" else "shmetro"
        if (data.scheme != scheme || data.host != "auto-log") return
        val cfg = AutoCaptureStore.readConfig(applicationContext)
        if (!cfg.enabled) return
        val parts = mutableListOf<String>()
        data.getQueryParameter("origin")?.takeIf { it.isNotBlank() }?.let { parts.add("进站：$it") }
        data.getQueryParameter("dest")?.takeIf { it.isNotBlank() }?.let { parts.add("出站：$it") }
        data.getQueryParameter("text")?.takeIf { it.isNotBlank() }?.let { parts.add(it) }
        data.getQueryParameter("amount")?.takeIf { it.isNotBlank() }?.let { parts.add("扣款 ¥$it") }
        if (parts.isNotEmpty()) {
            if (parts.size == 1 && data.getQueryParameter("amount") != null) parts.add(0, "地铁")
            val loc = if (cfg.locationAssist) LowDrainLocationHelper.bestLastKnown(applicationContext) else null
            AutoCaptureStore.appendCaptured(
                context = applicationContext,
                timestamp = System.currentTimeMillis(),
                pkg = "shmetro.deeplink",
                text = parts.joinToString(" · "),
                lat = loc?.latitude,
                lon = loc?.longitude,
                acc = loc?.accuracy,
            )
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_LOCATION) {
            pendingLocationResult?.success(LowDrainLocationHelper.hasForegroundPermission(applicationContext))
            pendingLocationResult = null
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "isNotificationAccessGranted" -> result.success(isNotificationListenerEnabled())
                "openNotificationAccessSettings" -> {
                    try {
                        startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    } catch (_: Throwable) {
                    }
                    result.success(null)
                }
                "openAppBatterySettings" -> {
                    try {
                        startActivity(
                            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                data = Uri.parse("package:$packageName")
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                        )
                    } catch (_: Throwable) {
                    }
                    result.success(null)
                }
                "setNativeConfig" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    val locationAssist = call.argument<Boolean>("locationAssist") ?: true
                    val passiveLocation = call.argument<Boolean>("passiveLocation") ?: false
                    AutoCaptureStore.writeConfig(
                        applicationContext,
                        AutoCaptureStore.NativeConfig(enabled, locationAssist, passiveLocation),
                    )
                    LowDrainLocationHelper.syncPassiveUpdates(applicationContext, enabled && passiveLocation)
                    result.success(null)
                }
                "getLocationStatus" -> {
                    result.success(
                        mapOf(
                            "foreground" to LowDrainLocationHelper.hasForegroundPermission(applicationContext),
                            "background" to LowDrainLocationHelper.hasBackgroundPermission(applicationContext),
                        )
                    )
                }
                "requestForegroundLocation" -> {
                    if (LowDrainLocationHelper.hasForegroundPermission(applicationContext)) {
                        result.success(true)
                    } else {
                        pendingLocationResult?.success(false)
                        pendingLocationResult = result
                        ActivityCompat.requestPermissions(
                            this,
                            arrayOf(Manifest.permission.ACCESS_COARSE_LOCATION, Manifest.permission.ACCESS_FINE_LOCATION),
                            REQ_LOCATION,
                        )
                    }
                }
                "getCurrentLocation" -> {
                    LowDrainLocationHelper.fetchQuickFix(applicationContext, allowFreshNetwork = true, timeoutMs = 4000L) { loc ->
                        if (loc == null) {
                            result.success(null)
                        } else {
                            result.success(mapOf("lat" to loc.latitude, "lon" to loc.longitude, "acc" to loc.accuracy.toDouble()))
                        }
                    }
                }
                "readCaptureBatch" -> result.success(AutoCaptureStore.readBatch(applicationContext))
                "ackCaptureBatch" -> result.success(AutoCaptureStore.acknowledgeBatch(applicationContext, call.arguments as? String ?: ""))
                "readDiagnosticLog" -> result.success(AutoCaptureStore.readDiag(applicationContext))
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
