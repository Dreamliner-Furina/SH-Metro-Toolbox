package com.shmetro.toolbox

import android.app.Notification
import android.content.ComponentName
import android.os.Build
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

/**
 * 超轻量纯原生通知监听服务（运行于独立 `:capture` 进程，绝不启动 Flutter/Dart 引擎）：
 * - 系统事件驱动，平时 0% CPU、不锁后台、不申请定位、零联网；
 * - 支持小米澎湃 OS NFC 交通卡（com.miui.tsmclient / com.mipay.wallet / com.android.nfc）及焦点通知 miui.focus.param；
 * - 同时兼容华为/荣耀、OPPO/一加/真我、vivo、三星钱包、Metro大都会、支付宝、微信等渠道；
 * - 命中轨交/公交语义后仅追加 1 行 JSON 至本地队列，由主 App 启动/回到前台时完成 435 站词典解析与记账。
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
        if (!AutoCaptureStore.isEnabled(applicationContext)) return

        val notification = sbn.notification ?: return
        val isTrustedTransitPkg = pkg in TRUSTED_PACKAGES
        if (!isTrustedTransitPkg && pkg in IGNORED_CHAT_OR_BROWSER_PACKAGES) return

        val combinedText = extractAllText(notification)
        if (combinedText.isBlank()) return

        // 仅当属于白名单钱包/NFC/乘车包且带交通或扣款词，或非白名单系统通知带强上海轨交/交通卡词时放行
        val matches = if (isTrustedTransitPkg) {
            TRANSIT_OR_PAYMENT_REGEX.containsMatchIn(combinedText)
        } else {
            STRONG_TRANSIT_FALLBACK_REGEX.containsMatchIn(combinedText)
        }
        if (!matches) return

        // 20 秒内相同内容防抖（澎湃 OS 焦点通知常连续刷新同一卡片）
        val now = System.currentTimeMillis()
        val sig = "$pkg|${combinedText.take(180)}"
        if (sig == lastSignature && now - lastSignatureAt < 20_000L) return
        lastSignature = sig
        lastSignatureAt = now

        val ts = if (sbn.postTime > 0L) sbn.postTime else now
        AutoCaptureStore.appendCaptured(applicationContext, ts, pkg, combinedText, addToQueue = true)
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
        private val TRUSTED_PACKAGES = setOf(
            // 小米澎湃 OS / MIUI NFC 与钱包
            "com.miui.tsmclient",
            "com.mipay.wallet",
            "com.xiaomi.nfc",
            "com.xiaomi.pass",
            "com.miui.miwallet",
            // Android 原生 NFC / 系统界面转发
            "com.android.nfc",
            "com.android.systemui",
            // 华为 / 荣耀 / OPPO / vivo / 三星 / 魅族 钱包与 NFC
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
            // 上海轨交与支付渠道
            "com.metropolitan.metro",
            "com.eg.android.AlipayGphone",
            "com.tencent.mm",
            "com.sptcc.sptcc",
            "com.shmetro.app",
            "com.suishenxing.app",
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

        private val TRANSIT_OR_PAYMENT_REGEX = Regex(
            "(行程进行中|进站|出站|地铁|轨交|轨道交通|申通|大都会|交通卡|公交车|上海公交|巴士|刷卡|乘车|扣款|消费|实付|支付|¥|￥|\\d+(?:\\.\\d{1,2})?元)"
        )

        private val STRONG_TRANSIT_FALLBACK_REGEX = Regex(
            "(行程进行中|上海交通卡|上海公共交通卡|上海地铁|上海轨道交通|申通地铁|上海公交|(?:公交车.{0,12}(?:扣款|消费|元|¥))|(?:进站.{0,20}出站))"
        )
    }
}
