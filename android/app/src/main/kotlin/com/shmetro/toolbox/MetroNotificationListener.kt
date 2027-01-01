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

    private var lastSignature: String = ""
    private var lastSignatureAt: Long = 0L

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
        if (!isDedicated && !isGeneralPay && pkg in IGNORED_CHAT_OR_BROWSER_PACKAGES) return

        val notification = sbn.notification ?: return
        val combinedText = extractAllText(notification)
        if (combinedText.isBlank()) return

        val matches = when {
            isDedicated -> DEDICATED_TRANSIT_REGEX.containsMatchIn(combinedText)
            isGeneralPay -> GENERAL_PAY_TRANSIT_REGEX.containsMatchIn(combinedText) && PAYMENT_OR_RIDE_REGEX.containsMatchIn(combinedText)
            else -> STRONG_FALLBACK_REGEX.containsMatchIn(combinedText)
        }
        if (!matches) return

        val now = System.currentTimeMillis()
        val sig = "$pkg|${combinedText.take(180)}"
        if (sig == lastSignature && now - lastSignatureAt < 20_000L) return
        lastSignature = sig
        lastSignatureAt = now

        val ts = if (sbn.postTime > 0L) sbn.postTime else now
        val shouldAttachLocation = cfg.locationAssist && LowDrainLocationHelper.hasForegroundPermission(applicationContext)
        if (shouldAttachLocation) {
            LowDrainLocationHelper.fetchQuickFix(applicationContext, allowFreshNetwork = true, timeoutMs = 3000L) { loc ->
                AutoCaptureStore.appendCaptured(
                    context = applicationContext,
                    timestamp = ts,
                    pkg = pkg,
                    text = combinedText,
                    lat = loc?.latitude,
                    lon = loc?.longitude,
                    acc = loc?.accuracy,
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

        private val IGNORED_CHAT_OR_BROWSER_PACKAGES = setOf(
            "com.tencent.mobileqq",
            "com.sina.weibo",
            "com.xingin.xhs",
            "com.ss.android.ugc.aweme",
            "com.android.chrome",
            "com.android.browser",
            "com.miui.browser",
            "com.zhihu.android",
            "tv.danmaku.bili",
        )

        private val DEDICATED_TRANSIT_REGEX = Regex(
            "(行程进行中|进站|出站|地铁|轨交|轨道交通|申通|大都会|交通卡|公交车|公交|巴士|刷卡|乘车|扣款|消费|实付|支付|¥|￥|\\d+(?:\\.\\d{1,2})?元)"
        )

        private val GENERAL_PAY_TRANSIT_REGEX = Regex(
            "(乘车码|地铁|轨交|轨道交通|申通|大都会|随申行|交通卡|公交车|上海公交|羊城通|深圳通|天府通|京津冀|亿通行|杭州通|金陵通|苏e行|武汉通|渝畅行|贵阳轨道|一卡通)"
        )

        private val PAYMENT_OR_RIDE_REGEX = Regex(
            "(扣款|消费|实付|支付|付款|支出|行程进行中|进站|出站|¥|￥|\\d+(?:\\.\\d{1,2})?元)"
        )

        private val STRONG_FALLBACK_REGEX = Regex(
            "(行程进行中|上海交通卡|上海公共交通卡|上海地铁|北京地铁|广州地铁|深圳地铁|杭州地铁|贵阳地铁|贵阳轨道|南京地铁|苏州轨道|成都地铁|武汉地铁|重庆轨道|申通地铁|(?:公交车.{0,12}(?:扣款|消费|元|¥))|(?:进站.{0,20}出站))"
        )
    }
}
