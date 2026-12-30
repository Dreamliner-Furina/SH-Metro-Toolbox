package com.shmetro.toolbox.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.AddCircle
import androidx.compose.material.icons.filled.BarChart
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.SwapHoriz
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.shmetro.toolbox.data.MetroCompactNetwork
import com.shmetro.toolbox.data.formatYuan
import com.shmetro.toolbox.ui.theme.LocalRelayColors
import com.shmetro.toolbox.ui.theme.RelayCard
import com.shmetro.toolbox.ui.theme.RelayIndicatorSquare
import com.shmetro.toolbox.ui.theme.RelayInnerBox
import com.shmetro.toolbox.ui.theme.RelayKeycapButton
import com.shmetro.toolbox.ui.theme.RelayLineBadge
import com.shmetro.toolbox.ui.theme.RelayPrimaryButton
import com.shmetro.toolbox.ui.theme.RelayRollingText
import com.shmetro.toolbox.ui.theme.RelaySectionHeader
import com.shmetro.toolbox.ui.theme.RelaySquareIconButton
import com.shmetro.toolbox.ui.theme.RelayText
import com.shmetro.toolbox.ui.theme.RelayTopHeaderBar
import com.shmetro.toolbox.viewmodel.ToolboxViewModel
import java.util.Locale

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun FareCalculatorScreen(
    viewModel: ToolboxViewModel,
    onOpenPlanner: () -> Unit,
    onOpenRideLogWithRoute: (String, String) -> Unit,
    onOpenSettings: () -> Unit,
    onOpenPolicy: () -> Unit,
    onShowToast: (String) -> Unit
) {
    val state by viewModel.state.collectAsState()
    val colors = LocalRelayColors.current
    val route = remember(state.calcOriginName, state.calcDestName) { viewModel.calcRoute() }
    val effectiveFare = remember(state.calcOriginName, state.calcDestName, state.calcFareOffset) {
        viewModel.calcEffectiveFare()
    }
    val quickMonthlyEval = remember(state, effectiveFare) {
        viewModel.evaluate(rides = 44, fare = effectiveFare.toDouble())
    }
    var pickingTarget by remember { mutableStateOf<String?>(null) }
    var swapSpinDegrees by remember { mutableFloatStateOf(0f) }

    Column(modifier = Modifier.fillMaxSize()) {
        RelayTopHeaderBar(title = "2026 票价计算器") {
            RelaySquareIconButton(Icons.Filled.Info, "票价规则", onClick = onOpenPolicy)
            RelaySquareIconButton(Icons.Filled.Settings, "外观与设置", onClick = onOpenSettings)
        }

        Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .widthIn(max = 680.dp)
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 16.dp, vertical = 14.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            // 1. Station selector + Fare display card
            RelayCard {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    StationSlotButton(
                        label = "出发站",
                        stationName = state.calcOriginName,
                        modifier = Modifier.weight(1f),
                        onClick = { pickingTarget = "origin" }
                    )
                    RelaySquareIconButton(
                        icon = Icons.Filled.SwapHoriz,
                        contentDescription = "交换站点",
                        size = 38.dp,
                        iconRotationDegrees = swapSpinDegrees,
                        onClick = {
                            swapSpinDegrees += 180f
                            viewModel.swapCalcStations()
                        }
                    )
                    StationSlotButton(
                        label = "目的站",
                        stationName = state.calcDestName,
                        modifier = Modifier.weight(1f),
                        onClick = { pickingTarget = "dest" }
                    )
                }

                Spacer(modifier = Modifier.height(14.dp))

                // Big Fare Telemetry Box
                RelayInnerBox(modifier = Modifier.fillMaxWidth()) {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(14.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.Top
                        ) {
                            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(5.dp)
                                ) {
                                    RelayIndicatorSquare(isLit = true, color = colors.lampColor, size = 7.dp)
                                    RelayText("2026.12.01 调价后单程票价", color = colors.supportingText, fontSize = 11.5.sp)
                                }
                                Row(
                                    verticalAlignment = Alignment.Bottom,
                                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                                ) {
                                    RelayRollingText(
                                        text = "¥$effectiveFare",
                                        color = colors.metricValueColor,
                                        fontSize = 34.sp,
                                        fontWeight = FontWeight.Bold
                                    )
                                    if (route != null) {
                                        val delta = effectiveFare - route.fareOld
                                        val deltaText = when {
                                            delta > 0 -> "较旧规 +¥$delta"
                                            delta < 0 -> "较旧规 -¥${-delta}"
                                            else -> "与旧规 ¥${route.fareOld} 持平"
                                        }
                                        RelayText(
                                            text = deltaText,
                                            color = if (delta > 0) colors.signalRed else colors.signalGreen,
                                            fontSize = 12.sp,
                                            fontWeight = FontWeight.Bold,
                                            modifier = Modifier.padding(bottom = 5.dp)
                                        )
                                    }
                                }
                            }

                            // ±1 fare calibration controls
                            Column(
                                horizontalAlignment = Alignment.End,
                                verticalArrangement = Arrangement.spacedBy(4.dp)
                            ) {
                                RelayText("票价微调", color = colors.supportingText, fontSize = 10.5.sp)
                                Row(horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                                    RelaySquareIconButton(
                                        icon = Icons.Filled.Remove,
                                        contentDescription = "减1元",
                                        size = 28.dp,
                                        enabled = state.calcFareOffset > -5 && effectiveFare > 3,
                                        onClick = { viewModel.adjustCalcFareOffset(-1) }
                                    )
                                    RelaySquareIconButton(
                                        icon = Icons.Filled.Add,
                                        contentDescription = "加1元",
                                        size = 28.dp,
                                        enabled = state.calcFareOffset < 5,
                                        onClick = { viewModel.adjustCalcFareOffset(1) }
                                    )
                                }
                                if (state.calcFareOffset != 0) {
                                    RelayText(
                                        "重置校准",
                                        color = colors.primary,
                                        fontSize = 10.5.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        modifier = Modifier.clickable { viewModel.resetCalcFareOffset() }
                                    )
                                }
                            }
                        }

                        if (route != null) {
                            RelayText(
                                text = "最短路径 ${String.format(Locale.US, "%.1f", route.distanceKm)} km · 共 ${route.stops} 站 · 换乘 ${route.transferCount} 次 · 调价前 ¥${route.fareOld}",
                                color = colors.supportingText,
                                fontSize = 12.sp
                            )

                            if (route.segments.isNotEmpty()) {
                                FlowRow(
                                    horizontalArrangement = Arrangement.spacedBy(5.dp),
                                    verticalArrangement = Arrangement.spacedBy(6.dp)
                                ) {
                                    route.segments.forEachIndexed { idx, seg ->
                                        if (idx > 0) {
                                            RelayText("→", color = colors.supportingText, fontSize = 12.sp)
                                        }
                                        val line = viewModel.network.line(seg.lineID)
                                        val fromName = viewModel.network.station(seg.fromStationID)?.name ?: ""
                                        val toName = viewModel.network.station(seg.toStationID)?.name ?: ""
                                        if (line != null) {
                                            Row(
                                                verticalAlignment = Alignment.CenterVertically,
                                                horizontalArrangement = Arrangement.spacedBy(4.dp)
                                            ) {
                                                RelayLineBadge(line.shortName, line.colorArgb, line.usesDarkForeground)
                                                RelayText("$fromName→$toName(${seg.stops}站)", fontSize = 11.5.sp)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Instant 44-ride/month commute quick pass hint (inspired by shanghai-metro-fare-2026)
                        Box(
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(0.85.dp)
                                .background(colors.outlineVariant)
                        )
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            val save = quickMonthlyEval.savingsVsRegular
                            RelayText(
                                text = if (save > 0.5) {
                                    "按月 44 次参考：常规 ¥${formatYuan(quickMonthlyEval.regularPlan.total)} → ${quickMonthlyEval.bestPlan.shortTitle} ¥${formatYuan(quickMonthlyEval.bestPlan.total)}"
                                } else {
                                    "按月 44 次参考：直接刷卡享满 90 元 9 折（¥${formatYuan(quickMonthlyEval.regularPlan.total)}）更划算"
                                },
                                color = colors.supportingText,
                                fontSize = 11.5.sp,
                                modifier = Modifier.weight(1f)
                            )
                            if (save > 0.5) {
                                RelayText(
                                    text = "月省 ¥${formatYuan(save)}",
                                    color = colors.signalGreen,
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.Bold
                                )
                            }
                        }
                    }
                }

                Spacer(modifier = Modifier.height(12.dp))

                // Action CTAs
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    RelayPrimaryButton(
                        title = "带入次卡精算",
                        icon = Icons.Filled.BarChart,
                        height = 42.dp,
                        modifier = Modifier.weight(1f),
                        onClick = {
                            viewModel.applyCalcRouteToPassPlanner()
                            onOpenPlanner()
                        }
                    )
                    RelayKeycapButton(
                        title = "登记此程",
                        icon = Icons.Filled.AddCircle,
                        modifier = Modifier.height(42.dp),
                        onClick = {
                            onOpenRideLogWithRoute(state.calcOriginName, state.calcDestName)
                        }
                    )
                }
            }

            // 2. Popular routes
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                RelaySectionHeader(title = "热门通勤线路速查")
                RelayCard(contentPadding = 12.dp) {
                    FlowRow(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        MetroCompactNetwork.POPULAR_ROUTES.forEach { (orig, dest) ->
                            val shape = RoundedCornerShape(2.5.dp)
                            Box(
                                modifier = Modifier
                                    .clip(shape)
                                    .background(colors.surfaceContainer)
                                    .border(1.dp, colors.outlineVariant, shape)
                                    .clickable {
                                        viewModel.setCalcRoute(orig, dest)
                                        onShowToast("已查询 $orig ↔ $dest")
                                    }
                                    .padding(horizontal = 10.dp, vertical = 7.dp)
                            ) {
                                RelayText("$orig ↔ $dest", fontSize = 12.sp, fontWeight = FontWeight.Medium)
                            }
                        }
                    }
                }
            }

            // 3. Recent queries
            if (state.recentQueries.isNotEmpty()) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    RelaySectionHeader(
                        title = "近期查票记录（${state.recentQueries.size}）",
                        trailing = {
                            RelayKeycapButton("清空", textColor = colors.signalRed) {
                                viewModel.clearRecentQueries()
                                onShowToast("已清空近期查票")
                            }
                        }
                    )
                    RelayCard(contentPadding = 12.dp) {
                        FlowRow(
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            state.recentQueries.forEach { q ->
                                val shape = RoundedCornerShape(2.5.dp)
                                Box(
                                    modifier = Modifier
                                        .clip(shape)
                                        .background(colors.surfaceContainer)
                                        .border(1.dp, colors.outlineVariant, shape)
                                        .clickable {
                                            viewModel.setCalcRoute(q.originName, q.destName, q.fareOffset)
                                        }
                                        .padding(horizontal = 10.dp, vertical = 6.dp)
                                ) {
                                    RelayText("${q.originName} ↔ ${q.destName}", fontSize = 12.sp)
                                }
                            }
                        }

                        // Instant 44-ride/month commute quick pass hint (inspired by shanghai-metro-fare-2026)
                        Box(
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(0.85.dp)
                                .background(colors.outlineVariant)
                        )
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            val save = quickMonthlyEval.savingsVsRegular
                            RelayText(
                                text = if (save > 0.5) {
                                    "按月 44 次参考：常规 ¥${formatYuan(quickMonthlyEval.regularPlan.total)} → ${quickMonthlyEval.bestPlan.shortTitle} ¥${formatYuan(quickMonthlyEval.bestPlan.total)}"
                                } else {
                                    "按月 44 次参考：直接刷卡享满 90 元 9 折（¥${formatYuan(quickMonthlyEval.regularPlan.total)}）更划算"
                                },
                                color = colors.supportingText,
                                fontSize = 11.5.sp,
                                modifier = Modifier.weight(1f)
                            )
                            if (save > 0.5) {
                                RelayText(
                                    text = "月省 ¥${formatYuan(save)}",
                                    color = colors.signalGreen,
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.Bold
                                )
                            }
                        }
                    }
                }
            }

            Spacer(modifier = Modifier.height(16.dp))
        }
        }
    }

    pickingTarget?.let { target ->
        StationPickerDialog(
            title = if (target == "origin") "选择出发站" else "选择目的站",
            network = viewModel.network,
            selectedStationName = if (target == "origin") state.calcOriginName else state.calcDestName,
            onSelect = { chosen ->
                if (target == "origin") viewModel.setCalcOrigin(chosen) else viewModel.setCalcDest(chosen)
            },
            onDismiss = { pickingTarget = null }
        )
    }
}
