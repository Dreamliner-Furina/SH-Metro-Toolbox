package com.shmetro.toolbox.ui.screens

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.shmetro.toolbox.data.MetroPassTier
import com.shmetro.toolbox.ui.theme.LocalRelayColors
import com.shmetro.toolbox.ui.theme.RelayCard
import com.shmetro.toolbox.ui.theme.RelayInnerBox
import com.shmetro.toolbox.ui.theme.RelayKeycapButton
import com.shmetro.toolbox.ui.theme.RelayMosaicBackground
import com.shmetro.toolbox.ui.theme.RelaySectionHeader
import com.shmetro.toolbox.ui.theme.RelayText
import com.shmetro.toolbox.ui.theme.RelayTopHeaderBar
import java.util.Locale

@Composable
fun PolicyDialog(onDismiss: () -> Unit) {
    val colors = LocalRelayColors.current
    val fareTiers = listOf(
        "0–4 km" to "3 元",
        "4–8 km" to "4 元",
        "8–12 km" to "5 元",
        "12–16 km" to "6 元",
        "16–23 km" to "7 元",
        "23–30 km" to "8 元",
        "30–40 km" to "9 元",
        "40–50 km" to "10 元",
        "50 km 以上" to "+1 元 / 15 km"
    )

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    ) {
        Box(modifier = Modifier.fillMaxSize()) {
            RelayMosaicBackground()
            Column(modifier = Modifier.fillMaxSize()) {
                RelayTopHeaderBar(title = "2026 官方票价与规则") {
                    RelayKeycapButton("完成", onClick = onDismiss)
                }

                Column(
                    modifier = Modifier
                        .fillMaxSize()
                        .verticalScroll(rememberScrollState())
                        .padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(16.dp)
                ) {
                    RelayCard {
                        RelaySectionHeader(title = "2026.12.01 最新分段里程票价")
                        Spacer(modifier = Modifier.height(10.dp))
                        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            fareTiers.chunked(3).forEach { row ->
                                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                    row.forEach { (km, yuan) ->
                                        RelayInnerBox(modifier = Modifier.weight(1f)) {
                                            Column(
                                                modifier = Modifier.fillMaxWidth().padding(vertical = 8.dp, horizontal = 4.dp),
                                                horizontalAlignment = Alignment.CenterHorizontally,
                                                verticalArrangement = Arrangement.spacedBy(2.dp)
                                            ) {
                                                RelayText(km, color = colors.supportingText, fontSize = 10.5.sp)
                                                RelayText(yuan, fontSize = 13.5.sp, fontWeight = FontWeight.Bold)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        Spacer(modifier = Modifier.height(8.dp))
                        RelayText(
                            "适用于全市常规轨道交通（1–18 号线及浦江线）；不含磁浮线、金山铁路、市域机场线及后续开通市域线。调价前旧规为 0–6 km 3 元、超 6 km 每 10 km 加 1 元。",
                            color = colors.supportingText,
                            fontSize = 12.sp
                        )
                    }

                    RelayCard {
                        RelaySectionHeader(title = "四档电子计次票（次卡）细则")
                        Spacer(modifier = Modifier.height(10.dp))
                        MetroPassTier.entries.forEach { tier ->
                            Row(
                                modifier = Modifier.fillMaxWidth().padding(vertical = 5.dp),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                RelayText(tier.displayName, color = Color(tier.tintHex), fontSize = 15.sp, fontWeight = FontWeight.Bold)
                                Column(horizontalAlignment = Alignment.End) {
                                    RelayText("¥${tier.price.toInt()}", fontSize = 15.sp, fontWeight = FontWeight.Bold)
                                    RelayText(
                                        String.format(Locale.US, "满用 ¥%.2f / 次", tier.fullUnitPrice),
                                        color = colors.supportingText,
                                        fontSize = 11.5.sp
                                    )
                                }
                            }
                        }
                        Spacer(modifier = Modifier.height(8.dp))
                        PolicyBullet("有效期与激活", "购票后 7 个自然日内手动激活，激活当日及之后 30 个自然日内有效（可跨自然月灵活启卡）。")
                        PolicyBullet("不限乘距与虚拟换乘", "适用范围内进出站扣 1 次；5 座虚拟换乘站（上海火车站、南京西路、虹桥2号航站楼、长清路、曹杨路）30 分钟内出站换乘仅扣 1 次。")
                        PolicyBullet("实名与退票", "本人实名限持 1 份，用完可立即复购；有效期内未用完可退票，按已乘单程原价扣费后退差额（每自然年限退 3 次）。")
                    }

                    RelayCard {
                        RelaySectionHeader(title = "满 90 元 9 折与公交换乘优惠")
                        Spacer(modifier = Modifier.height(8.dp))
                        PolicyBullet("自然月满 90 元 9 折（全渠道）", "同一支付渠道当月累计消费满 90 元后，超出 90 元部分自动享 9 折（取代原满 70 元 9 折）。")
                        PolicyBullet("120 分钟公交↔地铁换乘立减 1 元", "持同一张上海交通卡或同一账号随申码，120 分钟内公交转地铁或地铁转公交后一段立减 1 元；公交→地铁→公交可连减 2 次共 2 元。")
                        PolicyBullet("优惠互斥提醒", "地铁计次票不与满 90 元 9 折及公交换乘 1 元优惠同享；高频公交接驳场景下常规刷卡往往更省钱。")
                        PolicyBullet("短期日票参考", "同步调整为一日票 24 元（24 小时）、三日票 60 元（72 小时）。")
                    }

                    RelayCard {
                        RelaySectionHeader(title = "100% 离线运行与本机存储")
                        Spacer(modifier = Modifier.height(8.dp))
                        PolicyBullet("零网络请求", "全网 24 线轨交路网、在役车型数据库与 2026 票价次卡算法全部内置本地，地铁隧道内无信号也可秒算。")
                        PolicyBullet("跨平台单文件同步", "支持导出「申通工具箱备份.json」，与 iOS / macOS 版完全兼容。")
                    }

                    Spacer(modifier = Modifier.height(16.dp))
                }
            }
        }
    }
}

@Composable
private fun PolicyBullet(title: String, detail: String) {
    val colors = LocalRelayColors.current
    Column(modifier = Modifier.padding(vertical = 4.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
        RelayText(title, fontSize = 13.5.sp, fontWeight = FontWeight.Bold)
        RelayText(detail, color = colors.supportingText, fontSize = 12.sp)
    }
}
