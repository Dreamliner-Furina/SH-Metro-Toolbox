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
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.AddCircle
import androidx.compose.material.icons.filled.Archive
import androidx.compose.material.icons.filled.BarChart
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.Map
import androidx.compose.material.icons.filled.Repeat
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Storage
import androidx.compose.material.icons.filled.SwapHoriz
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.shmetro.toolbox.data.ArchivedMetroPass
import com.shmetro.toolbox.data.formatYuan
import com.shmetro.toolbox.ui.theme.LocalRelayColors
import com.shmetro.toolbox.ui.theme.RelayCard
import com.shmetro.toolbox.ui.theme.RelayHatchedProgressBar
import com.shmetro.toolbox.ui.theme.RelayIndicatorSquare
import com.shmetro.toolbox.ui.theme.RelayInnerBox
import com.shmetro.toolbox.ui.theme.RelayKeycapButton
import com.shmetro.toolbox.ui.theme.RelayLineBadge
import com.shmetro.toolbox.ui.theme.RelayMetricTile
import com.shmetro.toolbox.ui.theme.RelayPrimaryButton
import com.shmetro.toolbox.ui.theme.RelaySectionHeader
import com.shmetro.toolbox.ui.theme.RelaySquareIconButton
import com.shmetro.toolbox.ui.theme.RelayText
import com.shmetro.toolbox.ui.theme.RelayTopHeaderBar
import com.shmetro.toolbox.viewmodel.ToolboxViewModel
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun PassHomeScreen(
    viewModel: ToolboxViewModel,
    onOpenRideLog: () -> Unit,
    onOpenPlanner: () -> Unit,
    onOpenBackup: () -> Unit,
    onOpenSettings: () -> Unit,
    onOpenPolicy: () -> Unit,
    onJumpToMap: () -> Unit,
    onShowToast: (String) -> Unit
) {
    val state by viewModel.state.collectAsState()
    val colors = LocalRelayColors.current
    val pass = state.purchasedPass
    val summary = remember(state) { viewModel.purchasedPassSummary() }
    val footprint = remember(state) { viewModel.footprintSummary() }
    val latestRide = state.rideLogs.firstOrNull()

    var showingPassSetup by remember { mutableStateOf(false) }
    var showingArchiveDialog by remember { mutableStateOf(false) }
    var selectedArchived by remember { mutableStateOf<ArchivedMetroPass?>(null) }

    val statusText = pass.statusText()
    val isActiveStatus = pass.isRegistered && !pass.isExpired() && pass.daysUntilActivation() == 0
    val statusColor = when {
        !pass.isRegistered -> colors.supportingText
        pass.isExpired() -> colors.signalRed
        pass.daysUntilActivation() > 0 -> colors.signalAmber
        else -> colors.signalGreen
    }

    Column(modifier = Modifier.fillMaxSize()) {
        RelayTopHeaderBar(title = "申通工具箱") {
            RelaySquareIconButton(
                icon = Icons.Filled.Storage,
                contentDescription = "备份与同步",
                onClick = onOpenBackup
            )
            RelaySquareIconButton(
                icon = Icons.Filled.Settings,
                contentDescription = "外观与设置",
                onClick = onOpenSettings
            )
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
            // 1. Purchased Pass Hero Card
            RelayCard {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.Top,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Row(
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            RelayIndicatorSquare(
                                isLit = pass.isRegistered && !pass.isExpired(),
                                color = statusColor,
                                size = 7.dp,
                                pulse = isActiveStatus
                            )
                            RelayText(
                                text = statusText,
                                color = statusColor,
                                fontSize = 12.sp,
                                fontWeight = FontWeight.Bold
                            )
                            if (pass.isRegistered) {
                                val fmt = DateTimeFormatter.ofPattern("MM.dd", Locale.CHINA)
                                val act = Instant.ofEpochMilli(pass.activationDate).atZone(ZoneId.systemDefault()).format(fmt)
                                val exp = pass.expirationLocalDate().format(fmt)
                                RelayText(
                                    text = "· $act–$exp",
                                    color = colors.supportingText,
                                    fontSize = 11.sp
                                )
                            }
                        }

                        RelayText(
                            text = if (pass.isRegistered) "${pass.totalRides}次电子计次票" else "尚未登记当前次卡",
                            color = colors.onSurface,
                            fontSize = 20.sp,
                            fontWeight = FontWeight.Bold,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }

                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        if (pass.isRegistered || state.rideLogs.isNotEmpty()) {
                            RelayKeycapButton(
                                title = "留存",
                                icon = Icons.Filled.Archive,
                                onClick = { showingArchiveDialog = true }
                            )
                        }
                        RelayKeycapButton(
                            title = if (pass.isRegistered) "修改" else "录入次卡",
                            onClick = { showingPassSetup = true }
                        )
                    }
                }

                Spacer(modifier = Modifier.height(12.dp))

                // 2x2 Telemetry Grid
                val breakEvenDiff = summary.netSavingsVsPass
                val breakEvenSub = when {
                    !pass.isRegistered && state.rideLogs.isEmpty() -> "先录入次卡或登记乘车"
                    summary.isBrokenEven -> "已回本 · 净省 ¥${formatYuan(breakEvenDiff)}"
                    else -> "距回本还差 ¥${formatYuan(-breakEvenDiff)}"
                }
                val passCostSub = if (summary.hasBusTransfers) {
                    "次卡 ¥${formatYuan(summary.passPrice)} + 公交 ¥${formatYuan(summary.passBusCashCost)}"
                } else {
                    "纯地铁次卡成本（无公交）"
                }

                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        RelayMetricTile(
                            title = "剩余可用次数",
                            value = if (pass.isRegistered) "${summary.remainingRides} / ${summary.totalRides} 次" else "—",
                            subtitle = if (summary.overflowRides > 0) "已超出 ${summary.overflowRides} 次" else "已用 ${summary.usedRides} 次",
                            tint = colors.signalGreen,
                            modifier = Modifier.weight(1f)
                        )
                        RelayMetricTile(
                            title = "剩余有效天数",
                            value = if (pass.isRegistered) "${summary.remainingDays} 天" else "—",
                            subtitle = if (pass.isRegistered) "有效期共 ${summary.validDays} 天" else "30 自然日有效",
                            tint = colors.signalBlue,
                            modifier = Modifier.weight(1f)
                        )
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        RelayMetricTile(
                            title = "次卡乘车花费",
                            value = "¥${formatYuan(summary.passTotalWithBus)}",
                            subtitle = passCostSub,
                            tint = colors.signalAmber,
                            modifier = Modifier.weight(1f)
                        )
                        RelayMetricTile(
                            title = "常规刷卡等值",
                            value = "¥${formatYuan(summary.normalTotalWithBus)}",
                            subtitle = breakEvenSub,
                            tint = if (summary.isBrokenEven) colors.signalGreen else colors.signalRed,
                            modifier = Modifier.weight(1f)
                        )
                    }
                }

                Spacer(modifier = Modifier.height(12.dp))

                // Hatched progress bars
                RelayInnerBox(modifier = Modifier.fillMaxWidth()) {
                    Column(
                        modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween
                            ) {
                                RelayText("次数消耗进度", color = colors.supportingText, fontSize = 11.5.sp)
                                RelayText(
                                    "${summary.usedRides}/${summary.totalRides} 次 (${(summary.ridesProgress * 100).toInt()}%)",
                                    color = colors.onSurface,
                                    fontSize = 11.5.sp,
                                    fontWeight = FontWeight.Bold
                                )
                            }
                            RelayHatchedProgressBar(
                                progress = summary.ridesProgress,
                                fillColor = if (summary.overflowRides > 0) colors.signalRed else colors.primary
                            )
                        }

                        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween
                            ) {
                                RelayText("次卡回本进度（含9折与公交规则）", color = colors.supportingText, fontSize = 11.5.sp)
                                RelayText(
                                    if (summary.isBrokenEven) "已回本 100%" else "${(summary.breakEvenProgress * 100).toInt()}%",
                                    color = if (summary.isBrokenEven) colors.signalGreen else colors.onSurface,
                                    fontSize = 11.5.sp,
                                    fontWeight = FontWeight.Bold
                                )
                            }
                            RelayHatchedProgressBar(
                                progress = summary.breakEvenProgress,
                                fillColor = if (summary.isBrokenEven) colors.signalGreen else colors.lampColor
                            )
                        }

                        if (summary.usedRides > 0 && pass.isRegistered) {
                            val avgUnit = summary.passTotalWithBus / summary.usedRides.toDouble()
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween
                            ) {
                                RelayText("当前已乘均摊单价", color = colors.supportingText, fontSize = 11.sp)
                                RelayText(
                                    String.format(Locale.US, "¥%.2f / 次（已乘 %d 趟）", avgUnit, summary.usedRides),
                                    color = colors.onSurface,
                                    fontSize = 11.5.sp,
                                    fontWeight = FontWeight.Bold
                                )
                            }
                        }
                    }
                }

                val showArchiveBanner = pass.isExpired() ||
                    (pass.isRegistered && summary.remainingRides == 0) ||
                    (pass.isRegistered && summary.remainingDays in 1..3)
                if (showArchiveBanner) {
                    Spacer(modifier = Modifier.height(10.dp))
                    val bannerText = when {
                        pass.isExpired() -> "次卡已到期，点击生成纪念留存卡并开启新卡"
                        summary.remainingRides == 0 -> "次卡次数已全部用完，点击生成纪念留存卡"
                        else -> "次卡仅剩 ${summary.remainingDays} 天到期，可随时归档留存纪念卡"
                    }
                    RelayKeycapButton(
                        title = bannerText,
                        icon = Icons.Filled.Archive,
                        textColor = if (summary.remainingRides == 0) colors.signalGreen else colors.signalAmber,
                        modifier = Modifier.fillMaxWidth(),
                        onClick = { showingArchiveDialog = true }
                    )
                }
            }

            // 2. Primary CTA: Register Ride
            RelayPrimaryButton(
                title = "登记乘车信息",
                icon = Icons.Filled.AddCircle,
                height = 46.dp,
                onClick = onOpenRideLog
            )

            // 3. One-tap repeat latest ride
            if (latestRide != null) {
                RelayCard(contentPadding = 14.dp) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                            RelayText("最近登记行程 · 一键记一笔", color = colors.supportingText, fontSize = 11.sp)
                            RelayText(
                                "${latestRide.originName} → ${latestRide.destName}  ¥${latestRide.singleFare}",
                                color = colors.onSurface,
                                fontSize = 15.sp,
                                fontWeight = FontWeight.Bold,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                            if (latestRide.actualLineNames.isNotEmpty() || latestRide.busTransferBadge != null) {
                                FlowRow(
                                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                                    verticalArrangement = Arrangement.spacedBy(4.dp)
                                ) {
                                    latestRide.actualLineNames.forEach { ln ->
                                        val info = viewModel.fullMap.lineID(ln)?.let { viewModel.fullMap.line(it) }
                                        if (info != null) {
                                            RelayLineBadge(info.shortName, info.colorArgb, info.usesDarkForeground)
                                        }
                                    }
                                    latestRide.busTransferBadge?.let { badge ->
                                        RelayText(badge, color = colors.signalAmber, fontSize = 11.sp, fontWeight = FontWeight.SemiBold)
                                    }
                                }
                            }
                        }
                    }

                    Spacer(modifier = Modifier.height(10.dp))

                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        RelayKeycapButton(
                            title = "同路线 +1",
                            icon = Icons.Filled.Repeat,
                            modifier = Modifier.weight(1f),
                            onClick = {
                                val r = viewModel.quickRepeatRide(latestRide, reverse = false)
                                onShowToast("已记 1 笔：${r.originName} → ${r.destName}")
                            }
                        )
                        RelayKeycapButton(
                            title = "记返程 +1",
                            icon = Icons.Filled.SwapHoriz,
                            modifier = Modifier.weight(1f),
                            onClick = {
                                val r = viewModel.quickRepeatRide(latestRide, reverse = true)
                                onShowToast("已记返程：${r.originName} → ${r.destName}")
                            }
                        )
                    }
                }
            }

            // 4. Archived Pass Keepsake Cards
            if (state.archivedPasses.isNotEmpty()) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    RelaySectionHeader(title = "次卡到期留存纪念卡（${state.archivedPasses.size}）")
                    state.archivedPasses.forEach { archived ->
                        ArchivedPassPreviewCard(
                            archived = archived,
                            viewModel = viewModel,
                            onClick = { selectedArchived = archived }
                        )
                    }
                }
            }

            // 5. Quick Navigation Modules
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                RelaySectionHeader(title = "调度工具与测算")
                RelayCard(contentPadding = 0.dp) {
                    HomeNavRow(
                        icon = Icons.Filled.BarChart,
                        title = "2026 次卡精算与方案对比",
                        subtitle = "对比 35/45/60/90 次卡、满 90 元 9 折与 120 分钟公交换乘",
                        onClick = onOpenPlanner
                    )
                    Box(modifier = Modifier.fillMaxWidth().height(0.85.dp).background(colors.outlineVariant))
                    HomeNavRow(
                        icon = Icons.Filled.Map,
                        title = "全路网 24 线探索打卡",
                        subtitle = "已点亮 ${footprint.checkedSegmentCount}/${footprint.totalSegmentCount} 段 · ${String.format(Locale.US, "%.1f", footprint.checkedDistanceKm)} km",
                        onClick = onJumpToMap
                    )
                    Box(modifier = Modifier.fillMaxWidth().height(0.85.dp).background(colors.outlineVariant))
                    HomeNavRow(
                        icon = Icons.Filled.Info,
                        title = "2026 官方票价与次卡规则",
                        subtitle = "分段里程票价、4 档电子计次票与优惠互斥说明",
                        onClick = onOpenPolicy
                    )
                }
            }

            Spacer(modifier = Modifier.height(16.dp))
        }
        }
    }

    if (showingPassSetup) {
        PurchasedPassSetupDialog(
            initialPass = pass,
            hasExistingLogs = state.rideLogs.isNotEmpty(),
            onSave = { rides, price, actDate, validDays, resetLogs, archiveFirst ->
                viewModel.updatePurchasedPass(rides, price, actDate, validDays, resetLogs, archiveFirst)
                showingPassSetup = false
                onShowToast("已更新 ${rides}次卡（¥${formatYuan(price)}）")
            },
            onReset = {
                viewModel.resetPurchasedPass()
                showingPassSetup = false
                onShowToast("已清空当前次卡信息")
            },
            onDismiss = { showingPassSetup = false }
        )
    }

    if (showingArchiveDialog) {
        ArchivePassDialog(
            viewModel = viewModel,
            onArchived = { title ->
                showingArchiveDialog = false
                onShowToast("已生成留存卡：$title")
            },
            onDismiss = { showingArchiveDialog = false }
        )
    }

    selectedArchived?.let { chosen ->
        val fresh = state.archivedPasses.firstOrNull { it.id == chosen.id }
        if (fresh != null) {
            ArchivedPassDetailDialog(
                archived = fresh,
                viewModel = viewModel,
                onShowToast = onShowToast,
                onDeleted = {
                    selectedArchived = null
                    onShowToast("已删除留存卡")
                },
                onDismiss = { selectedArchived = null }
            )
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ArchivedPassPreviewCard(
    archived: ArchivedMetroPass,
    viewModel: ToolboxViewModel,
    onClick: () -> Unit
) {
    val colors = LocalRelayColors.current
    val shape = RoundedCornerShape(4.dp)
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(colors.card)
            .border(1.15.dp, colors.panelFrame, shape)
            .clickable(onClick = onClick)
            .padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween
        ) {
            Column(modifier = Modifier.weight(1f)) {
                RelayText(archived.title, fontSize = 15.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                RelayText(
                    "${archived.periodText()} · 已乘 ${archived.usedRides}/${archived.totalRides} 次",
                    color = colors.supportingText,
                    fontSize = 11.5.sp
                )
            }
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                RelayText(
                    text = if (archived.isBrokenEven) "省 ¥${formatYuan(archived.netSavingsVsPass)}" else "¥${formatYuan(archived.passTotalWithBus)}",
                    color = if (archived.isBrokenEven) colors.signalGreen else colors.onSurface,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Bold
                )
                Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, contentDescription = null, tint = colors.supportingText, modifier = Modifier.size(16.dp))
            }
        }

        if (archived.riddenLineNames.isNotEmpty()) {
            FlowRow(
                horizontalArrangement = Arrangement.spacedBy(4.dp),
                verticalArrangement = Arrangement.spacedBy(4.dp)
            ) {
                archived.riddenLineNames.forEach { ln ->
                    val info = viewModel.fullMap.lineID(ln)?.let { viewModel.fullMap.line(it) }
                    if (info != null) {
                        RelayLineBadge(info.shortName, info.colorArgb, info.usesDarkForeground)
                    }
                }
            }
        }

        RelayText(
            text = "到达 ${archived.visitedStationNames.size} 座车站 · 乘坐 ${archived.riddenLineNames.size} 条线路 · 点击查看与编辑留念",
            color = colors.supportingText,
            fontSize = 11.sp
        )
    }
}

@Composable
private fun HomeNavRow(
    icon: ImageVector,
    title: String,
    subtitle: String,
    onClick: () -> Unit
) {
    val colors = LocalRelayColors.current
    val iconShape = RoundedCornerShape(3.dp)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 12.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(
            modifier = Modifier
                .size(34.dp)
                .clip(iconShape)
                .background(colors.surfaceContainer)
                .border(1.dp, colors.panelFrame.copy(alpha = 0.75f), iconShape),
            contentAlignment = Alignment.Center
        ) {
            Icon(icon, contentDescription = null, tint = colors.onSurface, modifier = Modifier.size(17.dp))
        }
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            RelayText(title, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
            RelayText(subtitle, color = colors.supportingText, fontSize = 11.5.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, contentDescription = null, tint = colors.supportingText, modifier = Modifier.size(18.dp))
    }
}
