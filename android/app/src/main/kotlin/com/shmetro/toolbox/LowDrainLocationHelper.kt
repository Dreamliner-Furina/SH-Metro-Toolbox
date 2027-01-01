package com.shmetro.toolbox

import android.Manifest
import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationManager
import android.os.Build
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import androidx.core.content.ContextCompat

/**
 * 极低功耗原生定位助手：
 * 1) 优先复用 3 分钟内系统缓存的 lastKnownLocation（0ms、0 额外耗电）；
 * 2) 若缓存过旧，在 API 30+ 使用 LocationManager.getCurrentLocation(NETWORK_PROVIDER) 发起单次 3.5 秒超时基站/Wi-Fi 粗定位，绝不长时间拉起 GNSS 搜星；
 * 3) 可选被动/低频监听使用 PASSIVE_PROVIDER（蹭系统定位零主动耗电）+ 5 分钟/350m 网络低频更新。
 */
internal object LowDrainLocationHelper {
    private const val ACTION_PASSIVE_LOC = "com.shmetro.toolbox.ACTION_PASSIVE_LOCATION"
    private const val CACHE_FRESH_MS = 3 * 60 * 1000L

    fun hasForegroundPermission(context: Context): Boolean {
        val coarse = ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
        val fine = ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
        return coarse || fine
    }

    fun hasBackgroundPermission(context: Context): Boolean {
        if (!hasForegroundPermission(context)) return false
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return true
        return ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_BACKGROUND_LOCATION) == PackageManager.PERMISSION_GRANTED
    }

    @SuppressLint("MissingPermission")
    fun bestLastKnown(context: Context, maxAgeMs: Long = CACHE_FRESH_MS): Location? {
        if (!hasForegroundPermission(context)) return null
        val lm = context.getSystemService(Context.LOCATION_SERVICE) as? LocationManager ?: return null
        val now = System.currentTimeMillis()
        var best: Location? = null
        val providers = listOf(LocationManager.NETWORK_PROVIDER, LocationManager.GPS_PROVIDER, LocationManager.PASSIVE_PROVIDER)
        for (p in providers) {
            try {
                val loc = lm.getLastKnownLocation(p) ?: continue
                if (now - loc.time > maxAgeMs) continue
                if (best == null || loc.accuracy < best.accuracy || loc.time > best.time + 60_000L) {
                    best = loc
                }
            } catch (_: Throwable) {
            }
        }
        return best
    }

    @SuppressLint("MissingPermission")
    fun fetchQuickFix(context: Context, allowFreshNetwork: Boolean = true, timeoutMs: Long = 3500L, callback: (Location?) -> Unit) {
        if (!hasForegroundPermission(context)) {
            callback(null)
            return
        }
        val cached = bestLastKnown(context, CACHE_FRESH_MS)
        if (cached != null && cached.accuracy <= 300f) {
            callback(cached)
            return
        }
        if (!allowFreshNetwork || Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            callback(cached ?: bestLastKnown(context, 15 * 60 * 1000L))
            return
        }
        val lm = context.getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        if (lm == null) {
            callback(cached)
            return
        }
        val provider = when {
            safeIsEnabled(lm, LocationManager.NETWORK_PROVIDER) -> LocationManager.NETWORK_PROVIDER
            safeIsEnabled(lm, LocationManager.GPS_PROVIDER) -> LocationManager.GPS_PROVIDER
            else -> null
        }
        if (provider == null) {
            callback(cached ?: bestLastKnown(context, 15 * 60 * 1000L))
            return
        }

        val signal = CancellationSignal()
        val handler = Handler(Looper.getMainLooper())
        var finished = false
        fun finish(loc: Location?) {
            if (finished) return
            finished = true
            handler.removeCallbacksAndMessages(null)
            callback(loc ?: cached ?: bestLastKnown(context, 15 * 60 * 1000L))
        }
        handler.postDelayed({
            try { signal.cancel() } catch (_: Throwable) {}
            finish(null)
        }, timeoutMs)

        try {
            lm.getCurrentLocation(provider, signal, context.mainExecutor) { loc ->
                finish(loc)
            }
        } catch (_: Throwable) {
            finish(null)
        }
    }

    @SuppressLint("MissingPermission")
    fun syncPassiveUpdates(context: Context, enabled: Boolean) {
        val lm = context.getSystemService(Context.LOCATION_SERVICE) as? LocationManager ?: return
        val pi = passivePendingIntent(context)
        try {
            lm.removeUpdates(pi)
        } catch (_: Throwable) {
        }
        if (!enabled || !hasBackgroundPermission(context)) return
        try {
            if (safeIsEnabled(lm, LocationManager.PASSIVE_PROVIDER)) {
                lm.requestLocationUpdates(LocationManager.PASSIVE_PROVIDER, 4 * 60 * 1000L, 300f, pi)
            }
            if (safeIsEnabled(lm, LocationManager.NETWORK_PROVIDER)) {
                lm.requestLocationUpdates(LocationManager.NETWORK_PROVIDER, 6 * 60 * 1000L, 380f, pi)
            }
        } catch (_: Throwable) {
        }
    }

    private fun passivePendingIntent(context: Context): PendingIntent {
        val intent = Intent(context, PassiveLocationReceiver::class.java).apply { action = ACTION_PASSIVE_LOC }
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        return PendingIntent.getBroadcast(context, 2301, intent, flags)
    }

    private fun safeIsEnabled(lm: LocationManager, provider: String): Boolean {
        return try {
            lm.isProviderEnabled(provider)
        } catch (_: Throwable) {
            false
        }
    }
}

/**
 * 接收系统被动/低频位置广播（运行于独立 `:capture` 进程，不启动 Flutter 引擎），
 * 仅在精度 <= 550m 时写入 1 行极简位置点供隧道失星复星推测使用。
 */
class PassiveLocationReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        if (intent == null) return
        val cfg = AutoCaptureStore.readConfig(context)
        if (!cfg.enabled || !cfg.passiveLocation) return
        val loc = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(LocationManager.KEY_LOCATION_CHANGED, Location::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(LocationManager.KEY_LOCATION_CHANGED)
        } ?: return
        if (loc.accuracy > 550f) return
        AutoCaptureStore.appendCaptured(
            context = context,
            timestamp = if (loc.time > 0L) loc.time else System.currentTimeMillis(),
            pkg = "android.passive.loc",
            text = "",
            lat = loc.latitude,
            lon = loc.longitude,
            acc = loc.accuracy,
            kind = "loc",
            addToQueue = true,
            addToDiag = false,
        )
    }
}
