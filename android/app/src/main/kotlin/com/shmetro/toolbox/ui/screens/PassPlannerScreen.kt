package com.shmetro.toolbox.ui.screens

import androidx.compose.foundation.Canvas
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
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.BookmarkAdd
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.Save
import androidx.compose.material.icons.filled.SwapHoriz
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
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
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.shmetro.toolbox.data.BusTransferMode
import com.shmetro.toolbox.data.MetroPassTier
import com.shmetro.toolbox.data.OverflowStrategy
import com.shmetro.toolbox.data.PassInputMode
import com.shmetro.toolbox.data.formatYuan
import com.shmetro.toolbox.ui.theme.LocalRelayColors
import com.shmetro.toolbox.ui.theme.RelayCard
import com.shmetro.toolbox.ui.theme.RelayIndicatorSquare
import com.shmetro.toolbox.ui.theme.RelayInnerBox
import com.shmetro.toolbox.ui.theme.RelayKeycapButton
import com.shmetro.toolbox.ui.theme.RelayMetricTile
import com.shmetro.toolbox.ui.theme.RelaySectionHeader
import com.shmetro.toolbox.ui.theme.RelaySegmentedRow
import com.shmetro.toolbox.ui.theme.RelaySquareIconButton
import com.shmetro.toolbox.ui.theme.RelayText
import com.shmetro.toolbox.ui.theme.RelayTopHeaderBar
import com.shmetro.toolbox.viewmodel.ToolboxViewModel
import java.util.Locale
import kotlin.math.max
import kotlin.math.roundToInt

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun PassPlannerScreen(
    viewModel: ToolboxViewModel,
    onBack: () -> Unit,
    onOpenPolicy: () -> Unit,
    onShowToast: (String) -> Unit
) {
    val state by viewModel.state.collectAsState()
    val colors = LocalRelayColors.current

    val effectiveFare = remember(state) { viewModel.passEffectiveFare() }
    val eval = remember(state) { viewModel.evaluate() }
    val hike = remember(state) { viewModel.priceHikeComparison() }

    var pickingTarget by remember { mutableStateOf<String?>(null) }
    var showUnitPriceChart by remember { mutableStateOf(false) }
    var swapSpinDegrees by remember { mutableFloatStateOf(0f) }

    Column(modifier = Modifier.fillMaxSize()) {
        RelayTopHeaderBar(
            title = "2026 次卡方案精算",
            showBack = true,
            onBack = onBack
        ) {
            RelaySquareIconButton(Icons.Filled.Info, "规则说明", onClick = onOpenPolicy)
        }

        Box(
            modifier = Modifier.fillMaxSize(),
            contentAlignment = Alignment.TopCenter
        ) {
            Column(
                modifier = Modifier
                    .widthIn(max = 680.dp)
                    .fillMaxSize()
                    .verticalScroll(rememberScrollState())
                    .padding(horizontal = 16.dp, vertical = 14.dp)
                    .navigationBarsPadding(),
                verticalArrangement = Arrangement.spacedBy(16.dp)
            ) {
            // 1. Best Plan Recommendation Hero
            RelayCard {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.Top,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            RelayIndicatorSquare(isLit = true, color = colors.signalGreen, size = 7.dp)
                            RelayText("当前通勤最优推荐", color = colors.signalGreen, fontSize = 11.5.sp, fontWeight = FontWeight.Bold)
                        }
                        RelayText(eval.bestPlan.title, fontSize = 20.sp, fontWeight = FontWeight.Bold)
                        RelayText(eval.bestPlan.detailNote, color = colors.supportingText, fontSize = 12.sp)
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        RelaySquareIconButton(Icons.Filled.BookmarkAdd, "收藏通勤方案", size = 32.dp) {
                            val saved = viewModel.saveCurrentProfile("")
                            onShowToast("已收藏通勤方案：${saved.name}")
                        }
                        RelaySquareIconButton(Icons.Filled.Save, "保存测算快照", size = 32.dp) {
                            viewModel.recordCurrentPassSnapshot()
                            onShowToast("已保存当月测算快照")
                        }
                    }
                }

                Spacer(modifier = Modifier.height(12.dp))

                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    RelayMetricTile(
                        title = "最优月总花费",
                        value = "¥${formatYuan(eval.bestPlan.total)}",
                        subtitle = String.format(Locale.US, "折合 ¥%.2f / 次", eval.bestPlan.unitCost),
                        tint = colors.signalGreen,
                        modifier = Modifier.weight(1f)
                    )
                    RelayMetricTile(
                        title = "较常规刷卡省",
                        value = "¥${formatYuan(eval.savingsVsRegular)}",
                        subtitle = "全年约省 ¥${formatYuan(eval.annualSavingsVsRegular)}",
                        tint = colors.signalAmber,
                        modifier = Modifier.weight(1f)
                    )
                }

                if (hike != null) {
                    Spacer(modifier = Modifier.height(10.dp))
                    RelayInnerBox(modifier = Modifier.fillMaxWidth()) {
                        Column(modifier = Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                            RelayText("2026 调价对冲效果（vs 旧规满70元9折）", color = colors.supportingText, fontSize = 11.sp, fontWeight = FontWeight.Bold)
                            RelayText(
                                text = "旧规 ¥${formatYuan(hike.oldTotal)} → 新规常规 ¥${formatYuan(hike.newRegularTotal)} → 最优 ¥${formatYuan(hike.newBestTotal)}（已对冲 ${hike.hedgePercent}% 涨幅）",
                                fontSize = 12.sp
                            )
                        }
                    }
                }
            }

            // 2. Commute Parameters Card
            RelayCard {
                RelaySectionHeader(title = "通勤参数设定")
                Spacer(modifier = Modifier.height(10.dp))

                RelaySegmentedRow(
                    items = PassInputMode.entries,
                    selected = state.passInputMode,
                    labelOf = { it.label },
                    onSelect = { viewModel.setPassInputMode(it) }
                )

                Spacer(modifier = Modifier.height(10.dp))

                if (state.passInputMode == PassInputMode.STATION) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        StationSlotButton("出发站", state.passOriginName, Modifier.weight(1f)) { pickingTarget = "origin" }
                        RelaySquareIconButton(
                            Icons.Filled.SwapHoriz,
                            "交换",
                            size = 36.dp,
                            iconRotationDegrees = swapSpinDegrees
                        ) {
                            swapSpinDegrees += 180f
                            viewModel.swapPassStations()
                        }
                        StationSlotButton("目的站", state.passDestName, Modifier.weight(1f)) { pickingTarget = "dest" }
                    }
                    Spacer(modifier = Modifier.height(6.dp))
                    RelayText(
                        "2026 基准单程票价：¥${formatYuan(effectiveFare)}",
                        color = colors.supportingText,
                        fontSize = 12.sp
                    )
                } else {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        RelayText("单程地铁均价", fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                        RelayText("¥${formatYuan(state.manualFare)}", fontSize = 15.sp, fontWeight = FontWeight.Bold)
                    }
                    Slider(
                        value = state.manualFare.toFloat(),
                        onValueChange = { viewModel.setManualFare((it * 2f).roundToInt() / 2.0) },
                        valueRange = 3f..15f,
                        colors = SliderDefaults.colors(thumbColor = colors.primary, activeTrackColor = colors.primary)
                    )
                }

                Spacer(modifier = Modifier.height(10.dp))

                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    RelayText("30日预计乘车次数", fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                    RelayText("${state.monthlyRides} 次", fontSize = 15.sp, fontWeight = FontWeight.Bold)
                }
                Slider(
                    value = state.monthlyRides.toFloat(),
                    onValueChange = { viewModel.setMonthlyRides(it.roundToInt()) },
                    valueRange = 10f..120f,
                    colors = SliderDefaults.colors(thumbColor = colors.primary, activeTrackColor = colors.primary)
                )
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    listOf(22, 35, 44, 45, 60, 88, 90).forEach { preset ->
                        ToggleChip("${preset}次", state.monthlyRides == preset) { viewModel.setMonthlyRides(preset) }
                    }
                }

                Spacer(modifier = Modifier.height(12.dp))
                RelayText("120 分钟公交↔地铁换乘（次卡不享减1元）", color = colors.supportingText, fontSize = 11.5.sp)
                Spacer(modifier = Modifier.height(6.dp))
                RelaySegmentedRow(
                    items = BusTransferMode.entries,
                    selected = state.busMode,
                    labelOf = { it.label },
                    onSelect = { viewModel.setBusMode(it) }
                )

                if (state.busMode == BusTransferMode.PER_TRIP) {
                    Spacer(modifier = Modifier.height(8.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        listOf(0.5 to "单程0.5", 1.0 to "单端往返1", 2.0 to "两端2").forEach { (v, label) ->
                            ToggleChip(label, state.busPerTrip == v, Modifier.weight(1f)) { viewModel.setBusPerTrip(v) }
                        }
                    }
                } else if (state.busMode == BusTransferMode.MONTHLY) {
                    Spacer(modifier = Modifier.height(8.dp))
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                        RelayText("每月有效公交换乘", fontSize = 12.5.sp)
                        RelayText("${state.busMonthlyCount} 次", fontSize = 13.sp, fontWeight = FontWeight.Bold)
                    }
                    Slider(
                        value = state.busMonthlyCount.toFloat(),
                        onValueChange = { viewModel.setBusMonthlyCount(it.roundToInt()) },
                        valueRange = 0f..120f,
                        colors = SliderDefaults.colors(thumbColor = colors.primary, activeTrackColor = colors.primary)
                    )
                }

                if (state.busMode != BusTransferMode.NONE) {
                    Spacer(modifier = Modifier.height(8.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                        RelayText("公交票价", color = colors.supportingText, fontSize = 12.sp)
                        listOf(1.0, 2.0, 3.0, 4.0).forEach { price ->
                            ToggleChip("¥${price.toInt()}", state.busFare == price) { viewModel.setBusFare(price) }
                        }
                    }
                }

                Spacer(modifier = Modifier.height(12.dp))
                RelayText("超出次卡次数后的计费策略", color = colors.supportingText, fontSize = 11.5.sp)
                Spacer(modifier = Modifier.height(6.dp))
                RelaySegmentedRow(
                    items = OverflowStrategy.entries,
                    selected = state.overflowStrategy,
                    labelOf = { it.label },
                    onSelect = { viewModel.setOverflowStrategy(it) }
                )
            }

            // 3. Cost Curve Chart (Compose Canvas)
            RelayCard {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    RelayText("全方案费用走势（10–100 次）", fontSize = 15.sp, fontWeight = FontWeight.Bold)
                    RelayKeycapButton(if (showUnitPriceChart) "切总费用" else "切单次均价") {
                        showUnitPriceChart = !showUnitPriceChart
                    }
                }
                Spacer(modifier = Modifier.height(8.dp))
                PassComparisonChart(
                    viewModel = viewModel,
                    fare = effectiveFare,
                    currentRides = state.monthlyRides,
                    showUnitCost = showUnitPriceChart
                )
                Spacer(modifier = Modifier.height(8.dp))
                FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    ChartLegendDot("常规9折", Color(0xFF1B558A))
                    MetroPassTier.entries.forEach { tier ->
                        ChartLegendDot(tier.displayName, Color(tier.tintHex))
                    }
                }
            }

            // 4. All 5 Plans Comparison List
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                RelaySectionHeader(title = "5 种购票方案明细对比")
                eval.plans.forEach { plan ->
                    val isBest = plan.id == eval.bestPlan.id
                    val shape = RoundedCornerShape(3.5.dp)
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(shape)
                            .background(if (isBest) colors.primaryContainer else colors.card)
                            .border(if (isBest) 1.6.dp else 1.1.dp, colors.panelFrame, shape)
                            .padding(12.dp),
                        verticalArrangement = Arrangement.spacedBy(4.dp)
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Row(
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Box(modifier = Modifier.size(8.dp).background(Color(plan.tintHex)))
                                RelayText(
                                    plan.title,
                                    color = if (isBest) colors.onPrimaryContainer else colors.onSurface,
                                    fontSize = 14.5.sp,
                                    fontWeight = FontWeight.Bold
                                )
                                if (isBest) {
                                    RelayText(
                                        "最优",
                                        color = colors.signalGreen,
                                        fontSize = 11.sp,
                                        fontWeight = FontWeight.Bold
                                    )
                                }
                            }
                            RelayText(
                                "¥${formatYuan(plan.total)}",
                                color = if (isBest) colors.onPrimaryContainer else colors.metricValueColor,
                                fontSize = 17.sp,
                                fontWeight = FontWeight.Bold
                            )
                        }
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween
                        ) {
                            RelayText(plan.detailNote, color = colors.supportingText, fontSize = 11.5.sp, modifier = Modifier.weight(1f))
                            RelayText(
                                String.format(Locale.US, "¥%.2f/次", plan.unitCost),
                                color = colors.supportingText,
                                fontSize = 11.5.sp,
                                fontWeight = FontWeight.SemiBold
                            )
                        }
                        plan.breakEvenRides?.let { be ->
                            RelayText("单张回本门槛：每月至少乘 $be 次", color = colors.supportingText, fontSize = 11.sp)
                        }
                    }
                }
            }

            // 5. Saved Profiles & Snapshots
            if (state.savedProfiles.isNotEmpty()) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    RelaySectionHeader(title = "已收藏通勤方案（${state.savedProfiles.size}）")
                    state.savedProfiles.forEach { profile ->
                        RelayCard(contentPadding = 12.dp) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.SpaceBetween
                            ) {
                                Column(
                                    modifier = Modifier
                                        .weight(1f)
                                        .clickable {
                                            viewModel.applyProfile(profile)
                                            onShowToast("已载入方案：${profile.name}")
                                        }
                                ) {
                                    RelayText(profile.name, fontSize = 14.sp, fontWeight = FontWeight.Bold)
                                    RelayText(
                                        "${profile.routeLabel} · ${profile.monthlyRides}次/月 · ${profile.busShortLabel}",
                                        color = colors.supportingText,
                                        fontSize = 11.5.sp
                                    )
                                }
                                RelaySquareIconButton(Icons.Filled.Delete, "删除方案", size = 30.dp) {
                                    viewModel.deleteProfile(profile.id)
                                }
                            }
                        }
                    }
                }
            }

            if (state.passSnapshots.isNotEmpty()) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    RelaySectionHeader(title = "月度测算快照（${state.passSnapshots.size}）")
                    state.passSnapshots.forEach { snap ->
                        RelayCard(contentPadding = 12.dp) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.SpaceBetween
                            ) {
                                Column(modifier = Modifier.weight(1f)) {
                                    RelayText("${snap.title} · 推荐 ${snap.bestPlanTitle}", fontSize = 13.5.sp, fontWeight = FontWeight.Bold)
                                    RelayText(
                                        "${snap.routeSummary} · ${snap.monthlyRides}次 · 最优 ¥${formatYuan(snap.bestCost)}（省 ¥${formatYuan(snap.savings)}）",
                                        color = colors.supportingText,
                                        fontSize = 11.5.sp
                                    )
                                }
                                RelaySquareIconButton(Icons.Filled.Delete, "删除快照", size = 30.dp) {
                                    viewModel.deletePassSnapshot(snap.id)
                                }
                            }
                        }
                    }
                }
            }

            Spacer(modifier = Modifier.height(20.dp))
            }
        }
    }

    pickingTarget?.let { target ->
        StationPickerDialog(
            title = if (target == "origin") "选择出发站" else "选择目的站",
            network = viewModel.network,
            selectedStationName = if (target == "origin") state.passOriginName else state.passDestName,
            onSelect = { chosen ->
                if (target == "origin") viewModel.setPassOrigin(chosen) else viewModel.setPassDest(chosen)
            },
            onDismiss = { pickingTarget = null }
        )
    }
}

@Composable
private fun ChartLegendDot(label: String, color: Color) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        Box(modifier = Modifier.size(8.dp).background(color))
        RelayText(label, fontSize = 11.sp, color = LocalRelayColors.current.supportingText)
    }
}

@Composable
private fun PassComparisonChart(
    viewModel: ToolboxViewModel,
    fare: Double,
    currentRides: Int,
    showUnitCost: Boolean
) {
    val colors = LocalRelayColors.current
    val state = viewModel.current
    val sampleXs = remember { (10..100 step 2).toList() }

    val seriesData = remember(state, fare, showUnitCost) {
        val regPts = sampleXs.map { n ->
            val tot = viewModel.engine.regularBreakdown(state, n, fare).total
            n to (if (showUnitCost) tot / n else tot)
        }
        val tierPts = MetroPassTier.entries.map { tier ->
            Color(tier.tintHex) to sampleXs.map { n ->
                val tot = viewModel.engine.passCostBreakdown(state, tier, n, fare).total
                n to (if (showUnitCost) tot / n else tot)
            }
        }
        listOf(Color(0xFF1B558A) to regPts) + tierPts
    }

    val maxY = remember(seriesData) {
        max(1.0, seriesData.maxOf { s -> s.second.maxOf { it.second } })
    }
    val minY = remember(seriesData) {
        if (showUnitCost) 0.0 else 0.0
    }

    RelayInnerBox(modifier = Modifier.fillMaxWidth()) {
        Canvas(
            modifier = Modifier
                .fillMaxWidth()
                .height(170.dp)
                .padding(10.dp)
        ) {
            val w = size.width
            val h = size.height
            fun mapX(n: Int): Float = ((n - 10f) / 90f).coerceIn(0f, 1f) * w
            fun mapY(v: Double): Float = h - (((v - minY) / (maxY - minY)).toFloat().coerceIn(0f, 1f) * h)

            // Horizontal grid lines
            val gridColor = colors.outlineVariant.copy(alpha = 0.65f)
            for (step in 0..4) {
                val y = h * (step / 4f)
                drawLine(gridColor, Offset(0f, y), Offset(w, y), strokeWidth = 0.8.dp.toPx())
            }

            // Current rides vertical indicator line
            val curX = mapX(currentRides.coerceIn(10, 100))
            drawLine(
                color = colors.panelFrame,
                start = Offset(curX, 0f),
                end = Offset(curX, h),
                strokeWidth = 1.2.dp.toPx(),
                pathEffect = PathEffect.dashPathEffect(floatArrayOf(8f, 6f), 0f)
            )

            // Series paths
            seriesData.forEach { (lineColor, pts) ->
                val path = Path()
                pts.forEachIndexed { idx, (xVal, yVal) ->
                    val px = mapX(xVal)
                    val py = mapY(yVal)
                    if (idx == 0) path.moveTo(px, py) else path.lineTo(px, py)
                }
                drawPath(path, color = lineColor, style = Stroke(width = 2.dp.toPx()))
            }
        }
    }
}
