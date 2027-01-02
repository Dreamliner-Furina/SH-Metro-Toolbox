package com.shmetro.toolbox

import android.app.Notification
import android.content.ComponentName
import android.os.Build
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

/**
 * 超轻量纯原生通知监听服务（运行于独立 `:capture` 进程，绝不启动 Flutter/Dart 引擎）：
 * - 双层隐私白名单：
 *   1) 专属 NFC/钱包/轨交服务（小米智能卡/钱包/NFC/焦点通知、华为/OPPO/vivo/三星钱包、大都会等）；
 *   2) 微信/支付宝仅在同时命中明确「乘车码/地铁/轨交/公交/交通卡」词时放行，绝不碰聊天与普通消费；
 * - 命中「行程进行中」或微信/支付宝无站名扣款时，若已授权定位且开启定位辅助，顺便做一次 3.5 秒超时网络粗定位补站名。
 */
class MetroNotificationListener : NotificationListenerService() {

    private val recentlySeen = LinkedHashMap<String, Long>()

    override fun onListenerDisconnected() {
        super.onListenerDisconnected()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N && AutoCaptureStore.isEnabled(applicationContext)) {
            try {
                requestRebind(ComponentName(this, MetroNotificationListener::class.java))
            } catch (_: Throwable) {
            }
        }
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        val pkg = sbn.packageName ?: return
        if (pkg == applicationContext.packageName) return

        val cfg = AutoCaptureStore.readConfig(applicationContext)
        if (!cfg.enabled) return

        val isDedicated = pkg in DEDICATED_TRANSIT_PACKAGES
        val isGeneralPay = pkg in GENERAL_PAYMENT_PACKAGES
        if (!isDedicated && !isGeneralPay) return

        val notification = sbn.notification ?: return
        if (notification.flags and Notification.FLAG_GROUP_SUMMARY != 0) return
        val combinedText = runCatching { extractAllText(notification) }.getOrNull() ?: return
        if (combinedText.isBlank()) return

        // A payment alone (or a chat mentioning a station) is insufficient.
        if (!PAYMENT_OR_RIDE_REGEX.containsMatchIn(combinedText)) return
        if (isGeneralPay || pkg == "com.android.systemui") {
            if (!GENERAL_PAY_TRANSIT_REGEX.containsMatchIn(combinedText)) return
        } else if (!DEDICATED_TRANSIT_REGEX.containsMatchIn(combinedText)) return

        val now = System.currentTimeMillis()
        val sig = "$pkg|$combinedText"
        val elapsed = android.os.SystemClock.elapsedRealtime()
        recentlySeen.entries.removeAll { elapsed - it.value > 30_000L }
        if (recentlySeen.containsKey(sig)) return
        if (recentlySeen.size >= 32) recentlySeen.remove(recentlySeen.keys.first())
        recentlySeen[sig] = elapsed

        val ts = if (sbn.postTime > 0L) sbn.postTime else now
        val shouldAttachLocation = cfg.locationAssist && LowDrainLocationHelper.hasForegroundPermission(applicationContext)
        if (shouldAttachLocation) {
            LowDrainLocationHelper.fetchQuickFix(applicationContext, allowFreshNetwork = true, timeoutMs = 3000L) { loc ->
                val latest = AutoCaptureStore.readConfig(applicationContext)
                if (!latest.enabled) return@fetchQuickFix
                val fix = loc?.takeIf { latest.locationAssist }
                AutoCaptureStore.appendCaptured(
                    context = applicationContext,
                    timestamp = ts,
                    pkg = pkg,
                    text = combinedText,
                    lat = fix?.latitude,
                    lon = fix?.longitude,
                    acc = fix?.accuracy,
                    kind = "notif",
                )
            }
        } else {
            AutoCaptureStore.appendCaptured(applicationContext, ts, pkg, combinedText)
        }
    }

    private fun extractAllText(notification: Notification): String {
        val parts = LinkedHashSet<String>()
        fun addText(cs: CharSequence?) {
            val s = cs?.toString()?.replace(Regex("\\s+"), " ")?.trim() ?: return
            if (s.isNotEmpty()) parts.add(s)
        }

        val extras = notification.extras
        if (extras != null) {
            addText(extras.getCharSequence(Notification.EXTRA_TITLE))
            addText(extras.getCharSequence(Notification.EXTRA_TITLE_BIG))
            addText(extras.getCharSequence(Notification.EXTRA_TEXT))
            addText(extras.getCharSequence(Notification.EXTRA_BIG_TEXT))
            addText(extras.getCharSequence(Notification.EXTRA_SUB_TEXT))
            addText(extras.getCharSequence(Notification.EXTRA_INFO_TEXT))
            addText(extras.getCharSequence(Notification.EXTRA_SUMMARY_TEXT))

            val lines = extras.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)
            if (lines != null) {
                for (line in lines) addText(line)
            }

            // 小米澎湃 OS 焦点通知 / 超级岛结构化参数
            val focusParam = extras.getString("miui.focus.param")
            if (!focusParam.isNullOrBlank()) {
                for (txt in AutoCaptureStore.extractHyperOsFocusTexts(focusParam)) {
                    addText(txt)
                }
            }
            addText(extras.getCharSequence("miui.focus.ticker"))
            addText(extras.getCharSequence("miui.focus.title"))
            addText(extras.getCharSequence("miui.focus.content"))
        }
        addText(notification.tickerText)
        return parts.joinToString(" · ")
    }

    companion object {
        // 专属 NFC / 智能卡 / 钱包 / 轨交应用包名
        private val DEDICATED_TRANSIT_PACKAGES = setOf(
            "com.miui.tsmclient",
            "com.mipay.wallet",
            "com.xiaomi.nfc",
            "com.xiaomi.pass",
            "com.miui.miwallet",
            "com.android.nfc",
            "com.android.systemui",
            "com.huawei.wallet",
            "com.hihonor.wallet",
            "com.huawei.nfc",
            "com.finshell.wallet",
            "com.heytap.wallet",
            "com.nearme.wallet",
            "com.oplus.nfc",
            "com.vivo.wallet",
            "com.vivo.nfc",
            "com.samsung.android.spay",
            "com.samsung.android.spaycn",
            "com.meizu.pay",
            "com.metropolitan.metro",
            "com.sptcc.sptcc",
            "com.shmetro.app",
            "com.suishenxing.app",
            "com.yitongxing.app",
            "com.gzmetro.app",
            "com.szt.app",
            "com.guiyang.metro",
        )

        // 微信与支付宝：强制要求同时含明确轨交/乘车码词，绝不捕获聊天或普通购物
        private val GENERAL_PAYMENT_PACKAGES = setOf(
            "com.eg.android.AlipayGphone",
            "com.tencent.mm",
        )

        private val DEDICATED_TRANSIT_REGEX = Regex(
            "(行程进行中|进站|出站|地铁|轨交|轨道交通|申通|大都会|交通卡|公交车|公交|巴士|刷卡|乘车|入站|行程结束|行程完成|一卡通|交通联合|[一-龥]{2,12}[-→至][一-龥]{2,12})"
        )

        private val GENERAL_PAY_TRANSIT_REGEX = Regex(
            "(乘车码|地铁|轨交|轨道交通|申通|大都会|随申行|交通卡|公交车|上海公交|羊城通|深圳通|天府通|京津冀|亿通行|杭州通|金陵通|苏e行|武汉通|渝畅行|贵阳轨道|一卡通)"
        )

        private val PAYMENT_OR_RIDE_REGEX = Regex(
            "(扣款|消费|实付|支付|付款|支出|行程进行中|行程结束|行程完成|进站|入站|出站|刷卡成功|¥|￥|\\d+(?:\\.\\d{1,2})?元)"
        )

    }
}
