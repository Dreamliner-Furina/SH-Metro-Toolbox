package com.shmetro.toolbox.ui.screens

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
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
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.AddCircle
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material.icons.filled.SwapHoriz
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CheckboxDefaults
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.shmetro.toolbox.data.MetroFullMapNetwork
import com.shmetro.toolbox.data.MetroPassTier
import com.shmetro.toolbox.data.PassRideRecord
import com.shmetro.toolbox.data.PurchasedMetroPass
import com.shmetro.toolbox.data.formatYuan
import com.shmetro.toolbox.ui.theme.LocalRelayColors
import com.shmetro.toolbox.ui.theme.RelayCard
import com.shmetro.toolbox.ui.theme.RelayChineseFontFamily
import com.shmetro.toolbox.ui.theme.RelayInnerBox
import com.shmetro.toolbox.ui.theme.RelayKeycapButton
import com.shmetro.toolbox.ui.theme.RelayLineBadge
import com.shmetro.toolbox.ui.theme.RelayMosaicBackground
import com.shmetro.toolbox.ui.theme.RelayPrimaryButton
import com.shmetro.toolbox.ui.theme.RelaySectionHeader
import com.shmetro.toolbox.ui.theme.RelaySquareIconButton
import com.shmetro.toolbox.ui.theme.RelayText
import com.shmetro.toolbox.ui.theme.RelayTopHeaderBar
import com.shmetro.toolbox.viewmodel.ToolboxViewModel
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun PassRideLogScreen(
    viewModel: ToolboxViewModel,
    initialOrigin: String? = null,
    initialDest: String? = null,
    onBack: () -> Unit,
    onShowToast: (String) -> Unit
) {
    val state by viewModel.state.collectAsState()
    val colors = LocalRelayColors.current
    val summary = remember(state) { viewModel.purchasedPassSummary() }

    var originName by remember { mutableStateOf(initialOrigin ?: state.passOriginName) }
    var destName by remember { mutableStateOf(initialDest ?: state.passDestName) }
    var fareOffset by remember { mutableIntStateOf(0) }
    var hasBusBefore by remember { mutableStateOf(false) }
    var hasBusAfter by remember { mutableStateOf(false) }
    var busFare by remember { mutableDoubleStateOf(2.0) }
    var roundTrip by remember { mutableStateOf(false) }
    var selectedLines by remember { mutableStateOf<List<String>>(emptyList()) }
    var viaStations by remember { mutableStateOf<List<String>>(emptyList()) }

    var pickingTarget by remember { mutableStateOf<String?>(null) } // "origin" | "dest" | "via"
    var editingRide by remember { mutableStateOf<PassRideRecord?>(null) }
    var swapSpinDegrees by remember { mutableFloatStateOf(0f) }

    val routeResult = remember(originName, destName) {
        val oId = viewModel.network.stationID(originName)
        val dId = viewModel.network.stationID(destName)
        if (oId != null && dId != null) viewModel.network.shortestRoute(oId, dId) else null
    }
    val effectiveFare = ((routeResult?.fare2026 ?: 6) + fareOffset).coerceIn(3, 30)

    Column(modifier = Modifier.fillMaxSize()) {
        RelayTopHeaderBar(
            title = "登记乘车信息",
            showBack = true,
            onBack = onBack
        )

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
            // New Ride Entry Card
            RelayCard {
                RelayText("新增次卡乘车记录", fontSize = 17.sp, fontWeight = FontWeight.Bold)
                RelayText(
                    "提交后将自动同步点亮全路网对应路段，并按 2026 规则更新回本进度",
                    color = colors.supportingText,
                    fontSize = 11.5.sp
                )
                Spacer(modifier = Modifier.height(12.dp))

                // Origin <-> Dest Row
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    StationSlotButton(
                        label = "出发站",
                        stationName = originName,
                        modifier = Modifier.weight(1f),
                        onClick = { pickingTarget = "origin" }
                    )
                    RelaySquareIconButton(
                        icon = Icons.Filled.SwapHoriz,
                        contentDescription = "交换起止站",
                        size = 38.dp,
                        iconRotationDegrees = swapSpinDegrees,
                        onClick = {
                            swapSpinDegrees += 180f
                            val tmp = originName
                            originName = destName
                            destName = tmp
                            selectedLines = viewModel.fullMap.orderLinesForTrip(selectedLines, originName, destName, viaStations)
                        }
                    )
                    StationSlotButton(
                        label = "目的站",
                        stationName = destName,
                        modifier = Modifier.weight(1f),
                        onClick = { pickingTarget = "dest" }
                    )
                }

                Spacer(modifier = Modifier.height(12.dp))

                // Fare calibration
                RelayInnerBox(modifier = Modifier.fillMaxWidth()) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 12.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Column {
                            RelayText("单程基准票价（2026）", color = colors.supportingText, fontSize = 11.sp)
                            RelayText(
                                text = "¥$effectiveFare" + if (routeResult != null) "  (${String.format(Locale.US, "%.1f", routeResult.distanceKm)} km · ${routeResult.stops} 站)" else "",
                                fontSize = 16.sp,
                                fontWeight = FontWeight.Bold
                            )
                        }
                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                            RelaySquareIconButton(
                                icon = Icons.Filled.Remove,
                                contentDescription = "减1元",
                                size = 30.dp,
                                enabled = effectiveFare > 3,
                                onClick = { fareOffset = (fareOffset - 1).coerceIn(-5, 5) }
                            )
                            RelaySquareIconButton(
                                icon = Icons.Filled.Add,
                                contentDescription = "加1元",
                                size = 30.dp,
                                enabled = effectiveFare < 30,
                                onClick = { fareOffset = (fareOffset + 1).coerceIn(-5, 5) }
                            )
                        }
                    }
                }

                Spacer(modifier = Modifier.height(12.dp))

                // Ride Line Picker Strip (identical to full-map strip + auto topological ordering)
                RideLinePickerStrip(
                    fullMap = viewModel.fullMap,
                    originName = originName,
                    destName = destName,
                    selectedLines = selectedLines,
                    viaStations = viaStations,
                    onUpdateLines = { selectedLines = it },
                    onAddViaStation = { pickingTarget = "via" },
                    onRemoveViaStation = { st ->
                        viaStations = viaStations - st
                        selectedLines = viewModel.fullMap.orderLinesForTrip(selectedLines, originName, destName, viaStations)
                    }
                )

                Spacer(modifier = Modifier.height(12.dp))

                // Bus transfer & Round trip switches
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        ToggleChip(
                            label = "进站前公交",
                            selected = hasBusBefore,
                            modifier = Modifier.weight(1f),
                            onClick = { hasBusBefore = !hasBusBefore }
                        )
                        ToggleChip(
                            label = "出站后公交",
                            selected = hasBusAfter,
                            modifier = Modifier.weight(1f),
                            onClick = { hasBusAfter = !hasBusAfter }
                        )
                    }
                    AnimatedVisibility(
                        visible = hasBusBefore || hasBusAfter,
                        enter = expandVertically(spring(dampingRatio = 0.86f, stiffness = 420f)) + fadeIn(tween(150)),
                        exit = shrinkVertically(tween(150)) + fadeOut(tween(110))
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            RelayText("公交票价", color = colors.supportingText, fontSize = 12.sp)
                            listOf(1.0, 2.0, 3.0, 4.0).forEach { price ->
                                ToggleChip(
                                    label = "¥${price.toInt()}",
                                    selected = busFare == price,
                                    onClick = { busFare = price }
                                )
                            }
                        }
                    }
                    ToggleChip(
                        label = "同时记一笔返程（${destName} → ${originName}）",
                        selected = roundTrip,
                        modifier = Modifier.fillMaxWidth(),
                        onClick = { roundTrip = !roundTrip }
                    )
                }

                Spacer(modifier = Modifier.height(14.dp))

                RelayPrimaryButton(
                    title = if (roundTrip) "确认登记往返（+2 次）" else "确认登记本次乘车（+1 次）",
                    icon = Icons.Filled.AddCircle,
                    enabled = originName != destName,
                    onClick = {
                        viewModel.addRideRecord(
                            originName = originName,
                            destName = destName,
                            singleFare = effectiveFare,
                            hasBusBefore = hasBusBefore,
                            hasBusAfter = hasBusAfter,
                            busFare = busFare,
                            roundTrip = roundTrip,
                            actualLineNames = selectedLines,
                            viaStationNames = viaStations
                        )
                        onShowToast(
                            if (roundTrip) "已登记往返行程并同步至全路网"
                            else "已登记 $originName → $destName 并同步全路网"
                        )
                    }
                )
            }

            // Logged rides history list
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                RelaySectionHeader(
                    title = "已登记乘车记录（${state.rideLogs.size} 次）",
                    trailing = if (state.rideLogs.isNotEmpty()) {
                        {
                            RelayKeycapButton(
                                title = "清空记录",
                                textColor = colors.signalRed,
                                onClick = {
                                    viewModel.clearRideLogs()
                                    onShowToast("已清空本期乘车记录")
                                }
                            )
                        }
                    } else null
                )

                if (state.rideLogs.isEmpty()) {
                    RelayCard {
                        RelayText(
                            "暂无乘车记录，请在上方选择起止站后点击登记。",
                            color = colors.supportingText,
                            fontSize = 13.sp
                        )
                    }
                } else {
                    val dateFmt = remember { DateTimeFormatter.ofPattern("MM.dd HH:mm", Locale.CHINA) }
                    state.rideLogs.forEach { ride ->
                        val normalPaid = summary.perRideNormalMetro[ride.id] ?: ride.singleFare.toDouble()
                        RelayCard(contentPadding = 12.dp) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.Top,
                                horizontalArrangement = Arrangement.SpaceBetween
                            ) {
                                Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                    RelayText(
                                        "${ride.originName} → ${ride.destName}",
                                        fontSize = 15.sp,
                                        fontWeight = FontWeight.Bold
                                    )
                                    val timeStr = Instant.ofEpochMilli(ride.date).atZone(ZoneId.systemDefault()).format(dateFmt)
                                    RelayText(
                                        "$timeStr · 原价 ¥${ride.singleFare} · 常规实付 ¥${formatYuan(normalPaid)}",
                                        color = colors.supportingText,
                                        fontSize = 11.5.sp
                                    )
                                    if (ride.actualLineNames.isNotEmpty() || ride.viaStationNames.isNotEmpty() || ride.busTransferBadge != null) {
                                        FlowRow(
                                            horizontalArrangement = Arrangement.spacedBy(4.dp),
                                            verticalArrangement = Arrangement.spacedBy(4.dp)
                                        ) {
                                            ride.actualLineNames.forEach { ln ->
                                                val info = viewModel.fullMap.lineID(ln)?.let { viewModel.fullMap.line(it) }
                                                if (info != null) {
                                                    RelayLineBadge(info.shortName, info.colorArgb, info.usesDarkForeground)
                                                }
                                            }
                                            ride.viaStationNames.forEach { via ->
                                                RelayText("经 $via", color = colors.supportingText, fontSize = 11.sp)
                                            }
                                            ride.busTransferBadge?.let { badge ->
                                                RelayText(badge, color = colors.signalAmber, fontSize = 11.sp, fontWeight = FontWeight.SemiBold)
                                            }
                                        }
                                    }
                                }

                                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                    RelaySquareIconButton(
                                        icon = Icons.Filled.Edit,
                                        contentDescription = "编辑记录",
                                        size = 30.dp,
                                        onClick = { editingRide = ride }
                                    )
                                    RelaySquareIconButton(
                                        icon = Icons.Filled.Delete,
                                        contentDescription = "删除记录",
                                        size = 30.dp,
                                        onClick = {
                                            viewModel.deleteRideRecord(ride.id)
                                            onShowToast("已删除该笔乘车记录")
                                        }
                                    )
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
            title = when (target) {
                "origin" -> "选择出发站"
                "dest" -> "选择目的站"
                else -> "添加换乘 / 经停站"
            },
            network = viewModel.network,
            selectedStationName = when (target) {
                "origin" -> originName
                "dest" -> destName
                else -> null
            },
            onSelect = { chosen ->
                when (target) {
                    "origin" -> {
                        originName = chosen
                        fareOffset = 0
                        selectedLines = viewModel.fullMap.orderLinesForTrip(selectedLines, originName, destName, viaStations)
                    }
                    "dest" -> {
                        destName = chosen
                        fareOffset = 0
                        selectedLines = viewModel.fullMap.orderLinesForTrip(selectedLines, originName, destName, viaStations)
                    }
                    else -> {
                        if (chosen !in viaStations && chosen != originName && chosen != destName) {
                            viaStations = viaStations + chosen
                            selectedLines = viewModel.fullMap.orderLinesForTrip(selectedLines, originName, destName, viaStations)
                        }
                    }
                }
            },
            onDismiss = { pickingTarget = null }
        )
    }

    editingRide?.let { ride ->
        EditRideRecordDialog(
            ride = ride,
            viewModel = viewModel,
            onSave = { updated ->
                viewModel.updateRideRecord(updated)
                editingRide = null
                onShowToast("已更新乘车记录并同步全路网")
            },
            onDismiss = { editingRide = null }
        )
    }
}

/**
 * Reusable strip-style line selector matching full-network check-in, with automatic topological ordering
 * (e.g. 嘉定北 → 南京东路 selecting 2号线 + 11号线 auto-orders to [11号线, 2号线]).
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun RideLinePickerStrip(
    fullMap: MetroFullMapNetwork,
    originName: String,
    destName: String,
    selectedLines: List<String>,
    viaStations: List<String>,
    onUpdateLines: (List<String>) -> Unit,
    onAddViaStation: () -> Unit,
    onRemoveViaStation: (String) -> Unit
) {
    val colors = LocalRelayColors.current
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            RelayText("实际乘坐线路（点选后自动按换乘顺序排列）", color = colors.supportingText, fontSize = 11.5.sp)
            if (selectedLines.isNotEmpty()) {
                RelayText(
                    "清除",
                    color = colors.signalRed,
                    fontSize = 11.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.clickable { onUpdateLines(emptyList()) }
                )
            }
        }

        if (selectedLines.isNotEmpty()) {
            FlowRow(
                horizontalArrangement = Arrangement.spacedBy(4.dp),
                verticalArrangement = Arrangement.spacedBy(4.dp)
            ) {
                selectedLines.forEachIndexed { idx, ln ->
                    if (idx > 0) {
                        RelayText("→", color = colors.supportingText, fontSize = 12.sp)
                    }
                    val info = fullMap.lineID(ln)?.let { fullMap.line(it) }
                    if (info != null) {
                        RelayLineBadge(info.name, info.colorArgb, info.usesDarkForeground)
                    } else {
                        RelayText(ln, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                    }
                }
            }
        }

        // Full-map style horizontal line badge strip (pass-eligible lines first, then others)
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            for (line in fullMap.lines) {
                val active = line.name in selectedLines
                val shape = RoundedCornerShape(2.5.dp)
                val lc = Color(line.colorArgb)
                Row(
                    modifier = Modifier
                        .clip(shape)
                        .background(if (active) lc else colors.surfaceContainer)
                        .border(if (active) 1.5.dp else 1.dp, if (active) colors.panelFrame else colors.outlineVariant, shape)
                        .clickable {
                            val nextRaw = if (active) selectedLines - line.name else selectedLines + line.name
                            val ordered = fullMap.orderLinesForTrip(nextRaw, originName, destName, viaStations)
                            onUpdateLines(ordered)
                        }
                        .padding(horizontal = 8.dp, vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    if (!active) {
                        Box(modifier = Modifier.size(6.dp).background(lc))
                    }
                    RelayText(
                        text = line.shortName,
                        color = if (active) (if (line.usesDarkForeground) Color(0xFF1A1916) else Color.White) else colors.onSurface,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Bold
                    )
                }
            }
        }

        // Optional via / transfer stations
        FlowRow(
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            viaStations.forEach { st ->
                val shape = RoundedCornerShape(2.5.dp)
                Row(
                    modifier = Modifier
                        .clip(shape)
                        .background(colors.primaryContainer)
                        .border(1.dp, colors.panelFrame, shape)
                        .clickable { onRemoveViaStation(st) }
                        .padding(horizontal = 8.dp, vertical = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    RelayText("经 $st", color = colors.onPrimaryContainer, fontSize = 11.5.sp, fontWeight = FontWeight.SemiBold)
                    Icon(Icons.Filled.Close, contentDescription = "移除", tint = colors.onPrimaryContainer, modifier = Modifier.size(12.dp))
                }
            }
            RelayKeycapButton(
                title = "添加换乘站",
                icon = Icons.Filled.Add,
                onClick = onAddViaStation
            )
        }
    }
}

@Composable
fun StationSlotButton(
    label: String,
    stationName: String,
    modifier: Modifier = Modifier,
    onClick: () -> Unit
) {
    val colors = LocalRelayColors.current
    val shape = RoundedCornerShape(3.dp)
    Column(
        modifier = modifier
            .clip(shape)
            .background(colors.surfaceContainer)
            .border(1.dp, colors.panelFrame.copy(alpha = 0.8f), shape)
            .clickable(onClick = onClick)
            .padding(horizontal = 10.dp, vertical = 8.dp),
        verticalArrangement = Arrangement.spacedBy(2.dp)
    ) {
        RelayText(label, color = colors.supportingText, fontSize = 11.sp)
        RelayText(
            stationName,
            color = colors.onSurface,
            fontSize = 16.sp,
            fontWeight = FontWeight.Bold,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
    }
}

@Composable
fun ToggleChip(
    label: String,
    selected: Boolean,
    modifier: Modifier = Modifier,
    onClick: () -> Unit
) {
    val colors = LocalRelayColors.current
    val shape = RoundedCornerShape(2.5.dp)
    Row(
        modifier = modifier
            .clip(shape)
            .background(if (selected) colors.primaryContainer else colors.surfaceContainer)
            .border(if (selected) 1.3.dp else 0.9.dp, if (selected) colors.panelFrame else colors.outlineVariant, shape)
            .clickable(onClick = onClick)
            .padding(horizontal = 10.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        Box(
            modifier = Modifier
                .size(7.dp)
                .then(
                    if (selected) Modifier.background(colors.lampColor)
                    else Modifier.border(1.dp, colors.panelFrame.copy(alpha = 0.5f))
                )
        )
        RelayText(
            text = label,
            color = if (selected) colors.onPrimaryContainer else colors.onSurface,
            fontSize = 12.sp,
            fontWeight = if (selected) FontWeight.Bold else FontWeight.Normal,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
    }
}

// MARK: - Edit Ride Record Dialog

@Composable
fun EditRideRecordDialog(
    ride: PassRideRecord,
    viewModel: ToolboxViewModel,
    onSave: (PassRideRecord) -> Unit,
    onDismiss: () -> Unit
) {
    val colors = LocalRelayColors.current
    var originName by remember { mutableStateOf(ride.originName) }
    var destName by remember { mutableStateOf(ride.destName) }
    var singleFare by remember { mutableIntStateOf(ride.singleFare) }
    var hasBusBefore by remember { mutableStateOf(ride.hasBusBefore) }
    var hasBusAfter by remember { mutableStateOf(ride.hasBusAfter) }
    var busFare by remember { mutableDoubleStateOf(ride.busFare) }
    var selectedLines by remember { mutableStateOf(ride.actualLineNames) }
    var viaStations by remember { mutableStateOf(ride.viaStationNames) }
    var pickingTarget by remember { mutableStateOf<String?>(null) }

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    ) {
        Box(modifier = Modifier.fillMaxSize()) {
            RelayMosaicBackground()
            Column(modifier = Modifier.fillMaxSize()) {
                RelayTopHeaderBar(title = "编辑乘车记录") {
                    RelayKeycapButton(title = "取消", onClick = onDismiss)
                }

                Column(
                    modifier = Modifier
                        .fillMaxSize()
                        .verticalScroll(rememberScrollState())
                        .padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp)
                ) {
                    RelayCard {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            StationSlotButton("出发站", originName, Modifier.weight(1f)) { pickingTarget = "origin" }
                            RelaySquareIconButton(Icons.Filled.SwapHoriz, "交换", size = 36.dp) {
                                val t = originName; originName = destName; destName = t
                                selectedLines = viewModel.fullMap.orderLinesForTrip(selectedLines, originName, destName, viaStations)
                            }
                            StationSlotButton("目的站", destName, Modifier.weight(1f)) { pickingTarget = "dest" }
                        }

                        Spacer(modifier = Modifier.height(12.dp))

                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            RelayText("单程票价：¥$singleFare", fontSize = 15.sp, fontWeight = FontWeight.Bold)
                            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                RelaySquareIconButton(Icons.Filled.Remove, "减1", size = 30.dp, enabled = singleFare > 3) { singleFare-- }
                                RelaySquareIconButton(Icons.Filled.Add, "加1", size = 30.dp, enabled = singleFare < 30) { singleFare++ }
                            }
                        }

                        Spacer(modifier = Modifier.height(12.dp))

                        RideLinePickerStrip(
                            fullMap = viewModel.fullMap,
                            originName = originName,
                            destName = destName,
                            selectedLines = selectedLines,
                            viaStations = viaStations,
                            onUpdateLines = { selectedLines = it },
                            onAddViaStation = { pickingTarget = "via" },
                            onRemoveViaStation = { st ->
                                viaStations = viaStations - st
                                selectedLines = viewModel.fullMap.orderLinesForTrip(selectedLines, originName, destName, viaStations)
                            }
                        )

                        Spacer(modifier = Modifier.height(12.dp))

                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            ToggleChip("进站前公交", hasBusBefore, Modifier.weight(1f)) { hasBusBefore = !hasBusBefore }
                            ToggleChip("出站后公交", hasBusAfter, Modifier.weight(1f)) { hasBusAfter = !hasBusAfter }
                        }
                        if (hasBusBefore || hasBusAfter) {
                            Spacer(modifier = Modifier.height(8.dp))
                            Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                                RelayText("公交票价", color = colors.supportingText, fontSize = 12.sp)
                                listOf(1.0, 2.0, 3.0, 4.0).forEach { p ->
                                    ToggleChip("¥${p.toInt()}", busFare == p) { busFare = p }
                                }
                            }
                        }
                    }

                    RelayPrimaryButton(
                        title = "保存修改",
                        icon = Icons.Filled.Check,
                        enabled = originName != destName,
                        onClick = {
                            onSave(
                                ride.copy(
                                    originName = originName,
                                    destName = destName,
                                    singleFare = singleFare,
                                    hasBusBefore = hasBusBefore,
                                    hasBusAfter = hasBusAfter,
                                    busFare = busFare,
                                    actualLineNames = selectedLines,
                                    viaStationNames = viaStations
                                )
                            )
                        }
                    )
                }
            }
        }
    }

    pickingTarget?.let { target ->
        StationPickerDialog(
            title = when (target) {
                "origin" -> "选择出发站"
                "dest" -> "选择目的站"
                else -> "添加换乘站"
            },
            network = viewModel.network,
            onSelect = { chosen ->
                when (target) {
                    "origin" -> {
                        originName = chosen
                        val oId = viewModel.network.stationID(originName)
                        val dId = viewModel.network.stationID(destName)
                        if (oId != null && dId != null) {
                            viewModel.network.shortestRoute(oId, dId)?.let { singleFare = it.fare2026 }
                        }
                    }
                    "dest" -> {
                        destName = chosen
                        val oId = viewModel.network.stationID(originName)
                        val dId = viewModel.network.stationID(destName)
                        if (oId != null && dId != null) {
                            viewModel.network.shortestRoute(oId, dId)?.let { singleFare = it.fare2026 }
                        }
                    }
                    else -> if (chosen !in viaStations) viaStations = viaStations + chosen
                }
                selectedLines = viewModel.fullMap.orderLinesForTrip(selectedLines, originName, destName, viaStations)
            },
            onDismiss = { pickingTarget = null }
        )
    }
}

// MARK: - Purchased Pass Setup Dialog

@Composable
fun PurchasedPassSetupDialog(
    initialPass: PurchasedMetroPass,
    hasExistingLogs: Boolean,
    onSave: (Int, Double, Long, Int, Boolean, Boolean) -> Unit,
    onReset: () -> Unit,
    onDismiss: () -> Unit
) {
    val colors = LocalRelayColors.current
    var totalRides by remember { mutableIntStateOf(initialPass.totalRides) }
    var priceText by remember { mutableStateOf(formatYuan(initialPass.price)) }
    var validDays by remember { mutableIntStateOf(initialPass.validDays) }
    var activationDateMillis by remember { mutableLongStateOf(initialPass.activationDate) }
    var resetLogs by remember { mutableStateOf(false) }
    var archiveFirst by remember { mutableStateOf(false) }

    val actLocal = Instant.ofEpochMilli(activationDateMillis).atZone(ZoneId.systemDefault()).toLocalDate()
    val fmt = DateTimeFormatter.ofPattern("yyyy.MM.dd", Locale.CHINA)

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    ) {
        Box(modifier = Modifier.fillMaxSize()) {
            RelayMosaicBackground()
            Column(modifier = Modifier.fillMaxSize()) {
                RelayTopHeaderBar(title = "登记 / 修改电子计次票") {
                    RelayKeycapButton(title = "取消", onClick = onDismiss)
                }

                Column(
                    modifier = Modifier
                        .fillMaxSize()
                        .verticalScroll(rememberScrollState())
                        .padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp)
                ) {
                    RelayCard {
                        RelayText("快速选择官方档位", fontSize = 14.sp, fontWeight = FontWeight.Bold)
                        Spacer(modifier = Modifier.height(8.dp))
                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            MetroPassTier.entries.forEach { tier ->
                                val active = totalRides == tier.rides && priceText == formatYuan(tier.price)
                                val shape = RoundedCornerShape(2.5.dp)
                                Column(
                                    modifier = Modifier
                                        .weight(1f)
                                        .clip(shape)
                                        .background(if (active) colors.primary else colors.surfaceContainer)
                                        .border(1.dp, colors.panelFrame, shape)
                                        .clickable {
                                            totalRides = tier.rides
                                            priceText = formatYuan(tier.price)
                                            validDays = 30
                                        }
                                        .padding(vertical = 8.dp),
                                    horizontalAlignment = Alignment.CenterHorizontally
                                ) {
                                    RelayText(
                                        "${tier.rides}次",
                                        color = if (active) colors.onPrimary else colors.onSurface,
                                        fontSize = 13.sp,
                                        fontWeight = FontWeight.Bold
                                    )
                                    RelayText(
                                        "¥${tier.price.toInt()}",
                                        color = if (active) colors.onPrimary.copy(alpha = 0.85f) else colors.supportingText,
                                        fontSize = 11.sp
                                    )
                                }
                            }
                        }

                        Spacer(modifier = Modifier.height(14.dp))

                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            RelayText("次卡总次数：$totalRides 次", fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                RelaySquareIconButton(Icons.Filled.Remove, "减5", size = 30.dp, enabled = totalRides > 5) {
                                    totalRides = (totalRides - 5).coerceAtLeast(1)
                                }
                                RelaySquareIconButton(Icons.Filled.Add, "加5", size = 30.dp, enabled = totalRides < 200) {
                                    totalRides = (totalRides + 5).coerceAtMost(200)
                                }
                            }
                        }

                        Spacer(modifier = Modifier.height(10.dp))

                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            RelayText("实付购卡价格（元）", fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                            val inputShape = RoundedCornerShape(3.dp)
                            Box(
                                modifier = Modifier
                                    .clip(inputShape)
                                    .background(colors.surfaceContainer)
                                    .border(1.dp, colors.panelFrame, inputShape)
                                    .padding(horizontal = 10.dp, vertical = 6.dp)
                            ) {
                                BasicTextField(
                                    value = priceText,
                                    onValueChange = { priceText = it.filter { ch -> ch.isDigit() || ch == '.' } },
                                    singleLine = true,
                                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                                    textStyle = TextStyle(color = colors.onSurface, fontSize = 15.sp, fontFamily = RelayChineseFontFamily),
                                    cursorBrush = SolidColor(colors.primary)
                                )
                            }
                        }

                        Spacer(modifier = Modifier.height(12.dp))

                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Column {
                                RelayText("激活日期：${actLocal.format(fmt)}", fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                                RelayText("到期日：${actLocal.plusDays((validDays - 1).toLong()).format(fmt)}（共 $validDays 天）", color = colors.supportingText, fontSize = 11.5.sp)
                            }
                            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                RelayKeycapButton("-1天") {
                                    activationDateMillis = actLocal.minusDays(1).atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli()
                                }
                                RelayKeycapButton("今天") {
                                    activationDateMillis = LocalDate.now().atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli()
                                }
                                RelayKeycapButton("+1天") {
                                    activationDateMillis = actLocal.plusDays(1).atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli()
                                }
                            }
                        }

                        if (initialPass.isRegistered || hasExistingLogs) {
                            Spacer(modifier = Modifier.height(12.dp))
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                modifier = Modifier.clickable { archiveFirst = !archiveFirst }
                            ) {
                                Checkbox(
                                    checked = archiveFirst,
                                    onCheckedChange = { archiveFirst = it },
                                    colors = CheckboxDefaults.colors(checkedColor = colors.primary)
                                )
                                RelayText("保存新卡前，先将旧卡归档为纪念留存卡", fontSize = 12.5.sp)
                            }
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                modifier = Modifier.clickable { resetLogs = !resetLogs }
                            ) {
                                Checkbox(
                                    checked = resetLogs,
                                    onCheckedChange = { resetLogs = it },
                                    colors = CheckboxDefaults.colors(checkedColor = colors.primary)
                                )
                                RelayText("同时清空当前已登记的乘车记录（重新计次）", fontSize = 12.5.sp)
                            }
                        }
                    }

                    RelayPrimaryButton(
                        title = "保存次卡配置",
                        icon = Icons.Filled.Check,
                        onClick = {
                            val parsedPrice = priceText.toDoubleOrNull() ?: PurchasedMetroPass.suggestedPrice(totalRides)
                            onSave(totalRides, parsedPrice, activationDateMillis, validDays, resetLogs, archiveFirst)
                        }
                    )

                    if (initialPass.isRegistered) {
                        RelayKeycapButton(
                            title = "重置并清除当前次卡",
                            textColor = colors.signalRed,
                            modifier = Modifier.fillMaxWidth(),
                            onClick = onReset
                        )
                    }
                }
            }
        }
    }
}
