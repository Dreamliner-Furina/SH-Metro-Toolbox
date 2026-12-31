package com.shmetro.toolbox.ui.screens

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Storage
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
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
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.shmetro.toolbox.data.FullMapLineInfo
import com.shmetro.toolbox.data.FullMapStation
import com.shmetro.toolbox.data.MetroLineTrackSection
import com.shmetro.toolbox.ui.theme.LocalRelayColors
import com.shmetro.toolbox.ui.theme.RelayCard
import com.shmetro.toolbox.ui.theme.RelayChineseFontFamily
import com.shmetro.toolbox.ui.theme.RelayHatchedProgressBar
import com.shmetro.toolbox.ui.theme.RelayInnerBox
import com.shmetro.toolbox.ui.theme.RelayKeycapButton
import com.shmetro.toolbox.ui.theme.RelayLineBadge
import com.shmetro.toolbox.ui.theme.RelayMetricTile
import com.shmetro.toolbox.ui.theme.RelayMosaicBackground
import com.shmetro.toolbox.ui.theme.RelayRollingText
import com.shmetro.toolbox.ui.theme.RelaySectionHeader
import com.shmetro.toolbox.ui.theme.RelaySegmentedRow
import com.shmetro.toolbox.ui.theme.RelaySquareIconButton
import com.shmetro.toolbox.ui.theme.RelayText
import com.shmetro.toolbox.ui.theme.RelayTopHeaderBar
import com.shmetro.toolbox.ui.theme.relayClickable
import com.shmetro.toolbox.ui.theme.rememberRelayHaptics
import com.shmetro.toolbox.viewmodel.ToolboxViewModel
import java.util.Locale

private enum class MapDisplayMode(val title: String) {
    LINE_DIAGRAM("线路打卡"),
    NETWORK_OVERVIEW("全网总览")
}

@Composable
fun MetroMapScreen(
    viewModel: ToolboxViewModel,
    onOpenBackup: () -> Unit,
    onOpenSettings: () -> Unit,
    onShowToast: (String) -> Unit
) {
    val state by viewModel.state.collectAsState()
    val colors = LocalRelayColors.current
    val haptics = rememberRelayHaptics()
    val fullMap = viewModel.fullMap
    val checkedSet = remember(state.checkedInSegments) { state.checkedInSegments.toSet() }
    val summary = remember(checkedSet) { viewModel.footprintSummary() }

    var displayMode by remember { mutableStateOf(MapDisplayMode.LINE_DIAGRAM) }
    var selectedLineID by remember { mutableIntStateOf(if (fullMap.lines.size > 1) 1 else 0) } // Default Line 2
    var rangeAnchorStationID by remember { mutableStateOf<Int?>(null) }
    var highlightedStationID by remember { mutableStateOf<Int?>(null) }
    var stationQuery by remember { mutableStateOf("") }
    var showingVisitedStations by remember { mutableStateOf(false) }
    var confirmingClear by remember { mutableStateOf(false) }

    val lineStripState = rememberLazyListState()
    val mainListState = rememberLazyListState()
    val selectedLine = fullMap.line(selectedLineID) ?: fullMap.lines.firstOrNull()

    LaunchedEffect(selectedLineID) {
        val idx = fullMap.lines.indexOfFirst { it.id == selectedLineID }
        if (idx >= 0) {
            lineStripState.animateScrollToItem(idx)
        }
    }

    LaunchedEffect(highlightedStationID, selectedLineID, displayMode) {
        if (displayMode == MapDisplayMode.LINE_DIAGRAM && highlightedStationID != null) {
            // Scroll down to line schematic card so highlighted station is immediately visible
            mainListState.animateScrollToItem(4)
        }
    }

    val searchResults = remember(stationQuery) {
        val q = stationQuery.trim().lowercase().replace(" ", "")
        if (q.isEmpty()) emptyList()
        else fullMap.stations
            .filter { st ->
                st.name.lowercase().contains(q) || st.initials.contains(q) || st.fullPinyin.contains(q)
            }
            .sortedWith(
                compareByDescending<FullMapStation> { it.name.lowercase().startsWith(q) || it.initials == q }
                    .thenByDescending { it.lineIDs.size }
                    .thenBy { it.id }
            )
            .take(8)
    }

    Column(modifier = Modifier.fillMaxSize()) {
        RelayTopHeaderBar(title = "全路网线路打卡") {
            RelaySquareIconButton(Icons.Filled.Storage, "备份与同步", onClick = onOpenBackup)
            RelaySquareIconButton(Icons.Filled.Settings, "外观与设置", onClick = onOpenSettings)
        }

        Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
        LazyColumn(
            state = mainListState,
            modifier = Modifier
                .fillMaxSize()
                .widthIn(max = 680.dp),
            contentPadding = PaddingValues(horizontal = 16.dp, vertical = 14.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            item(key = "map_summary") {
            // 1. Footprint Summary Hero Card
            RelayCard {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.Top,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                        RelayText("全路网轨交足迹", fontSize = 19.sp, fontWeight = FontWeight.Bold)
                        RelayText("次卡乘车记录自动同步 · 本页可手动补登", color = colors.supportingText, fontSize = 11.5.sp)
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        if (state.rideLogs.isNotEmpty() || state.archivedPasses.isNotEmpty()) {
                            RelayKeycapButton("同步次卡", textColor = colors.primary) {
                                val added = viewModel.syncAllPassRidesToFullMap()
                                onShowToast(if (added > 0) "已从次卡记录同步新增 $added 个路段" else "全部次卡乘车记录均已同步")
                            }
                        }
                        if (summary.checkedSegmentCount > 0) {
                            RelayKeycapButton("清空", textColor = colors.signalRed) {
                                confirmingClear = true
                            }
                        }
                    }
                }

                Spacer(modifier = Modifier.height(12.dp))

                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        RelayMetricTile(
                            title = "已点亮路段",
                            value = "${summary.checkedSegmentCount} / ${summary.totalSegmentCount}",
                            subtitle = String.format(Locale.US, "覆盖全网 %.1f%%", summary.segmentProgress * 100.0),
                            tint = colors.primary,
                            modifier = Modifier.weight(1f)
                        )
                        RelayMetricTile(
                            title = "已打卡里程",
                            value = String.format(Locale.US, "%.1f km", summary.checkedDistanceKm),
                            subtitle = String.format(Locale.US, "全网总长 %.0f km", summary.totalDistanceKm),
                            tint = colors.signalTeal,
                            modifier = Modifier.weight(1f)
                        )
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        RelayMetricTile(
                            title = "已到达站点",
                            value = "${summary.visitedStationIDs.size} / ${fullMap.stations.size} 站",
                            subtitle = if (summary.visitedStationIDs.isEmpty()) "点按下方路段点亮" else "点击查看已到站点清单 ›",
                            tint = colors.signalAmber,
                            modifier = Modifier.weight(1f),
                            onClick = { showingVisitedStations = true }
                        )
                        RelayMetricTile(
                            title = "已乘坐线路",
                            value = "${summary.riddenLineIDs.size} / ${fullMap.lines.size} 条",
                            subtitle = if (summary.completedLineIDs.isEmpty()) {
                                "19 条地铁 + 5 条市域/磁浮"
                            } else {
                                "探索度 100% 共 ${summary.completedLineIDs.size} 条"
                            },
                            tint = colors.signalGreen,
                            modifier = Modifier.weight(1f)
                        )
                    }
                }

                Spacer(modifier = Modifier.height(12.dp))

                RelayInnerBox(modifier = Modifier.fillMaxWidth()) {
                    Column(
                        modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        RelayHatchedProgressBar(
                            progress = summary.segmentProgress,
                            fillColor = if (summary.segmentProgress >= 0.999) colors.signalGreen else colors.lampColor
                        )
                        RelayText(
                            "次卡乘车记录会自动同步至此，本页用于补登其他乘车路段，全部本机存储",
                            color = colors.supportingText,
                            fontSize = 11.sp
                        )
                    }
                }
            }
            }

            item(key = "map_search") {
            // 2. Quick Station Search & Jump Bar
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                val searchShape = RoundedCornerShape(3.dp)
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(searchShape)
                        .background(colors.card)
                        .border(1.1.dp, colors.panelFrame, searchShape)
                        .padding(horizontal = 12.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Icon(Icons.Filled.Search, contentDescription = null, tint = colors.supportingText, modifier = Modifier.size(17.dp))
                    Box(modifier = Modifier.weight(1f)) {
                        if (stationQuery.isEmpty()) {
                            RelayText("搜站直达线路（如 人民广场、金山卫、rmgc）", color = colors.supportingText, fontSize = 13.sp)
                        }
                        BasicTextField(
                            value = stationQuery,
                            onValueChange = { stationQuery = it },
                            singleLine = true,
                            textStyle = TextStyle(color = colors.onSurface, fontSize = 14.sp, fontFamily = RelayChineseFontFamily),
                            cursorBrush = SolidColor(colors.primary),
                            modifier = Modifier.fillMaxWidth()
                        )
                    }
                    if (stationQuery.isNotEmpty()) {
                        Icon(
                            Icons.Filled.Close,
                            contentDescription = "清除",
                            tint = colors.supportingText,
                            modifier = Modifier.size(17.dp).clickable { stationQuery = "" }
                        )
                    }
                }

                if (searchResults.isNotEmpty()) {
                    RelayCard(contentPadding = 0.dp) {
                        searchResults.forEachIndexed { idx, st ->
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(horizontal = 12.dp, vertical = 9.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.SpaceBetween
                            ) {
                                Column(modifier = Modifier.weight(1f)) {
                                    RelayText(st.name, fontSize = 14.sp, fontWeight = FontWeight.Bold)
                                    RelayText(st.initials.uppercase(), color = colors.supportingText, fontSize = 10.5.sp)
                                }
                                Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                                    st.lineIDs.forEach { lid ->
                                        fullMap.line(lid)?.let { line ->
                                            RelayLineBadge(
                                                label = line.shortName,
                                                colorArgb = line.colorArgb,
                                                darkText = line.usesDarkForeground,
                                                modifier = Modifier.clickable {
                                                    stationQuery = ""
                                                    selectedLineID = lid
                                                    displayMode = MapDisplayMode.LINE_DIAGRAM
                                                    rangeAnchorStationID = null
                                                    highlightedStationID = st.id
                                                    onShowToast("已定位至 ${line.name} · ${st.name}")
                                                }
                                            )
                                        }
                                    }
                                }
                            }
                            if (idx < searchResults.lastIndex) {
                                Box(modifier = Modifier.fillMaxWidth().height(0.8.dp).background(colors.outlineVariant))
                            }
                        }
                    }
                }
            }
            }

            item(key = "map_mode") {
            // 3. Mode Switcher
            RelaySegmentedRow(
                items = MapDisplayMode.entries,
                selected = displayMode,
                labelOf = { it.title },
                onSelect = {
                    displayMode = it
                    rangeAnchorStationID = null
                }
            )
            }

            // 4. Content: Line Diagram OR 24-Line Network Overview
            if (displayMode == MapDisplayMode.LINE_DIAGRAM) {
                item(key = "map_line_strip") {
                    // Auto-scrolling LazyRow 24-line badge selector strip
                    LazyRow(
                        state = lineStripState,
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        items(fullMap.lines, key = { it.id }) { line ->
                            val active = line.id == selectedLineID
                            val pct = fullMap.explorationPercentage(line.id, checkedSet)
                            val lc = Color(line.colorArgb)
                            val shape = RoundedCornerShape(3.dp)
                            Column(
                                modifier = Modifier
                                    .relayClickable(pressedScale = 0.95f) {
                                        selectedLineID = line.id
                                        rangeAnchorStationID = null
                                        highlightedStationID = null
                                    }
                                    .clip(shape)
                                    .background(if (active) lc else colors.card)
                                    .border(if (active) 1.5.dp else 1.dp, if (active) colors.panelFrame else colors.outlineVariant, shape)
                                    .padding(horizontal = 10.dp, vertical = 7.dp),
                                horizontalAlignment = Alignment.CenterHorizontally,
                                verticalArrangement = Arrangement.spacedBy(2.dp)
                            ) {
                                RelayText(
                                    text = line.shortName,
                                    color = if (active) (if (line.usesDarkForeground) Color(0xFF1A1916) else Color.White) else colors.onSurface,
                                    fontSize = 13.sp,
                                    fontWeight = FontWeight.Bold
                                )
                                RelayText(
                                    text = "$pct%",
                                    color = if (active) {
                                        (if (line.usesDarkForeground) Color(0xFF1A1916) else Color.White).copy(alpha = 0.85f)
                                    } else {
                                        explorationBadgeColor(pct, lc, colors.signalGreen, colors.supportingText)
                                    },
                                    fontSize = 10.sp,
                                    fontWeight = FontWeight.Bold
                                )
                            }
                        }
                    }
                }

                selectedLine?.let { line ->
                    item(key = "map_schematic_${line.id}") {
                    LineSchematicCard(
                        line = line,
                        viewModel = viewModel,
                        checkedSet = checkedSet,
                        rangeAnchorStationID = rangeAnchorStationID,
                        highlightedStationID = highlightedStationID,
                        onTapSegment = { key ->
                            haptics.selection()
                            viewModel.toggleSegmentCheckIn(key)
                            rangeAnchorStationID = null
                        },
                        onTapStation = { stationID ->
                            val anchor = rangeAnchorStationID
                            if (anchor == null) {
                                haptics.lightTap()
                                rangeAnchorStationID = stationID
                                highlightedStationID = stationID
                            } else if (anchor == stationID) {
                                haptics.lightTap()
                                rangeAnchorStationID = null
                            } else {
                                val (marked, count) = viewModel.toggleLineRangeCheckIn(line.id, anchor, stationID)
                                rangeAnchorStationID = null
                                highlightedStationID = stationID
                                val aName = fullMap.station(anchor)?.name ?: ""
                                val bName = fullMap.station(stationID)?.name ?: ""
                                if (count > 0) {
                                    haptics.confirm()
                                    onShowToast(if (marked) "已点亮 $aName ↔ $bName（$count 段）" else "已取消 $aName ↔ $bName（$count 段）")
                                }
                            }
                        },
                        onJumpToLine = { targetLineID, stationID ->
                            haptics.selection()
                            selectedLineID = targetLineID
                            rangeAnchorStationID = null
                            highlightedStationID = stationID
                            val targetLineName = fullMap.line(targetLineID)?.name ?: ""
                            val stName = fullMap.station(stationID)?.name ?: ""
                            onShowToast("已切换至 $targetLineName · $stName")
                        },
                        onSelectAllLine = { checked ->
                            haptics.confirm()
                            viewModel.setEntireLineCheckIn(line.id, checked)
                            rangeAnchorStationID = null
                            onShowToast(if (checked) "已全选 ${line.name}" else "已清空 ${line.name}")
                        }
                    )
                    }
                }
            } else {
                // Grouped 24-line Network Overview Matrix (19 Metro vs 5 Suburban/Maglev)
                val metroLines = fullMap.lines.filter { it.kind.isPassEligible }
                val extendedLines = fullMap.lines.filter { !it.kind.isPassEligible }

                item(key = "map_overview_metro_header") {
                    RelaySectionHeader(title = "常规轨道交通（${metroLines.size} 条 · 适用次卡）")
                }
                items(metroLines, key = { "overview_${it.id}" }) { line ->
                    NetworkOverviewLineCard(
                        line = line,
                        viewModel = viewModel,
                        checkedSet = checkedSet,
                        onSelectLine = { lid ->
                            selectedLineID = lid
                            displayMode = MapDisplayMode.LINE_DIAGRAM
                            rangeAnchorStationID = null
                        }
                    )
                }

                item(key = "map_overview_ext_header") {
                    RelaySectionHeader(title = "市域铁路、磁浮与崇明线（${extendedLines.size} 条 · 非次卡线）")
                }
                items(extendedLines, key = { "overview_${it.id}" }) { line ->
                    NetworkOverviewLineCard(
                        line = line,
                        viewModel = viewModel,
                        checkedSet = checkedSet,
                        onSelectLine = { lid ->
                            selectedLineID = lid
                            displayMode = MapDisplayMode.LINE_DIAGRAM
                            rangeAnchorStationID = null
                        }
                    )
                }
            }

            item(key = "map_bottom_pad") { Spacer(modifier = Modifier.height(16.dp)) }
        }
        }
    }

    if (showingVisitedStations) {
        VisitedStationsDialog(
            viewModel = viewModel,
            visitedIDs = summary.visitedStationIDs,
            onJump = { st, lid ->
                showingVisitedStations = false
                selectedLineID = lid
                displayMode = MapDisplayMode.LINE_DIAGRAM
                highlightedStationID = st.id
            },
            onDismiss = { showingVisitedStations = false }
        )
    }

    if (confirmingClear) {
        AlertDialog(
            onDismissRequest = { confirmingClear = false },
            title = { RelayText("清空全部全路网线路打卡记录？", fontSize = 16.sp, fontWeight = FontWeight.Bold) },
            text = { RelayText("将清空全路网已点亮路段（不影响次卡乘车记录与留存卡，随时可点「同步次卡」重新导入）。", fontSize = 13.sp) },
            confirmButton = {
                TextButton(onClick = {
                    viewModel.clearAllMapCheckIns()
                    rangeAnchorStationID = null
                    highlightedStationID = null
                    confirmingClear = false
                    onShowToast("已清空全部全路网打卡")
                }) {
                    RelayText("确认清空", color = colors.signalRed, fontWeight = FontWeight.Bold)
                }
            },
            dismissButton = {
                TextButton(onClick = { confirmingClear = false }) {
                    RelayText("取消")
                }
            }
        )
    }
}

/**
 * Strictly follows user requirement:
 * - 100% -> signalGreen
 * - 0%   -> supportingText
 * - 1..99% -> ALWAYS the line's own official color (NO theme fallback override for Line 3/15/16!)
 */
private fun explorationBadgeColor(
    pct: Int,
    lineColor: Color,
    green: Color,
    muted: Color
): Color = when {
    pct >= 100 -> green
    pct <= 0 -> muted
    else -> lineColor
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun LineSchematicCard(
    line: FullMapLineInfo,
    viewModel: ToolboxViewModel,
    checkedSet: Set<String>,
    rangeAnchorStationID: Int?,
    highlightedStationID: Int?,
    onTapSegment: (String) -> Unit,
    onTapStation: (Int) -> Unit,
    onJumpToLine: (Int, Int) -> Unit,
    onSelectAllLine: (Boolean) -> Unit
) {
    val colors = LocalRelayColors.current
    val fullMap = viewModel.fullMap
    val lineColor = Color(line.colorArgb)
    val segs = fullMap.segments(line.id)
    val litCount = segs.count { it.key in checkedSet }
    val pct = fullMap.explorationPercentage(line.id, checkedSet)
    val sections = fullMap.sections(line.id)

    RelayCard {
        // Line Header with Exploration % badge (ALWAYS "探索度 XX%", never "全线贯通")
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween
        ) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.weight(1f)
            ) {
                RelayLineBadge(line.name, line.colorArgb, line.usesDarkForeground)
                line.kind.badgeText?.let { kindTag ->
                    RelayInnerBox {
                        RelayText(
                            kindTag,
                            color = colors.supportingText,
                            fontSize = 10.5.sp,
                            modifier = Modifier.padding(horizontal = 6.dp, vertical = 2.dp)
                        )
                    }
                }
                RelayRollingText(
                    text = "探索度 $pct%",
                    color = explorationBadgeColor(pct, lineColor, colors.signalGreen, colors.supportingText),
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Bold
                )
            }
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                RelayKeycapButton("全选本线") { onSelectAllLine(true) }
                if (litCount > 0) {
                    RelayKeycapButton("清空", textColor = colors.signalRed) { onSelectAllLine(false) }
                }
            }
        }

        Spacer(modifier = Modifier.height(6.dp))
        RelayText(
            text = if (rangeAnchorStationID != null) {
                val anchorName = fullMap.station(rangeAnchorStationID)?.name ?: ""
                "已选区间起点「$anchorName」，请再点击本线另一站以批量点亮/取消区间"
            } else {
                "点按相邻站之间的轨道段单段打卡；依次点选两座车站可批量打卡整段区间（已点亮 $litCount/${segs.size} 段）"
            },
            color = if (rangeAnchorStationID != null) colors.primary else colors.supportingText,
            fontSize = 11.5.sp
        )

        Spacer(modifier = Modifier.height(10.dp))
        RelayHatchedProgressBar(
            progress = if (segs.isNotEmpty()) litCount.toDouble() / segs.size.toDouble() else 0.0,
            fillColor = if (pct >= 100) colors.signalGreen else lineColor
        )
        Spacer(modifier = Modifier.height(14.dp))

        // Render each track section (linear, loop, or main + branch)
        sections.forEachIndexed { secIdx, section ->
            if (secIdx > 0) {
                Spacer(modifier = Modifier.height(16.dp))
            }
            TrackSectionVerticalDiagram(
                section = section,
                line = line,
                lineColor = lineColor,
                viewModel = viewModel,
                checkedSet = checkedSet,
                rangeAnchorStationID = rangeAnchorStationID,
                highlightedStationID = highlightedStationID,
                onTapSegment = onTapSegment,
                onTapStation = onTapStation,
                onJumpToLine = onJumpToLine
            )
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun TrackSectionVerticalDiagram(
    section: MetroLineTrackSection,
    line: FullMapLineInfo,
    lineColor: Color,
    viewModel: ToolboxViewModel,
    checkedSet: Set<String>,
    rangeAnchorStationID: Int?,
    highlightedStationID: Int?,
    onTapSegment: (String) -> Unit,
    onTapStation: (Int) -> Unit,
    onJumpToLine: (Int, Int) -> Unit
) {
    val colors = LocalRelayColors.current
    val fullMap = viewModel.fullMap

    Column(verticalArrangement = Arrangement.spacedBy(0.dp)) {
        RelayText(
            text = section.title,
            color = colors.supportingText,
            fontSize = 12.sp,
            fontWeight = FontWeight.Bold,
            modifier = Modifier.padding(bottom = 8.dp)
        )

        section.stationIDs.forEachIndexed { idx, stID ->
            val st = fullMap.station(stID) ?: return@forEachIndexed
            val isAnchor = rangeAnchorStationID == stID
            val isHighlighted = highlightedStationID == stID
            val adjacentChecked = section.segments.any { (it.fromID == stID || it.toID == stID) && it.key in checkedSet }

            // Station Row
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(3.dp))
                    .background(
                        when {
                            isAnchor -> colors.primaryContainer
                            isHighlighted -> colors.surfaceContainerHigh
                            else -> Color.Transparent
                        }
                    )
                    .clickable { onTapStation(stID) }
                    .padding(horizontal = 6.dp, vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                // Station Node Circle
                Box(
                    modifier = Modifier
                        .size(16.dp)
                        .clip(CircleShape)
                        .background(if (adjacentChecked || isAnchor) lineColor else colors.card)
                        .border(2.dp, if (isAnchor) colors.panelFrame else lineColor, CircleShape)
                )

                RelayText(
                    text = st.name,
                    color = if (isAnchor) colors.onPrimaryContainer else colors.onSurface,
                    fontSize = 14.5.sp,
                    fontWeight = if (adjacentChecked || isAnchor || st.isTransfer) FontWeight.Bold else FontWeight.Normal,
                    modifier = Modifier.weight(1f)
                )

                // Other transfer lines (tap to jump!)
                val otherLines = st.lineIDs.filter { it != line.id }
                if (otherLines.isNotEmpty()) {
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        otherLines.forEach { otherID ->
                            fullMap.line(otherID)?.let { otherLine ->
                                RelayLineBadge(
                                    label = otherLine.shortName,
                                    colorArgb = otherLine.colorArgb,
                                    darkText = otherLine.usesDarkForeground,
                                    modifier = Modifier.clickable { onJumpToLine(otherID, stID) }
                                )
                            }
                        }
                    }
                }
            }

            // Segment connector to next station (or wrap-around for Line 4 loop)
            val seg = section.segments.getOrNull(idx)
            if (seg != null) {
                val isLit = seg.key in checkedSet
                val trackWidth by animateDpAsState(
                    targetValue = if (isLit) 5.dp else 3.dp,
                    animationSpec = spring(dampingRatio = 0.78f, stiffness = 460f),
                    label = "trackW_${seg.key}"
                )
                val trackColor by animateColorAsState(
                    targetValue = if (isLit) lineColor else colors.outlineVariant,
                    animationSpec = tween(durationMillis = 180),
                    label = "trackC_${seg.key}"
                )
                val boxBg by animateColorAsState(
                    targetValue = if (isLit) lineColor.copy(alpha = 0.14f) else colors.surfaceContainer.copy(alpha = 0.55f),
                    animationSpec = tween(durationMillis = 180),
                    label = "segBg_${seg.key}"
                )
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .relayClickable(pressedScale = 0.985f) { onTapSegment(seg.key) }
                        .padding(horizontal = 6.dp, vertical = 2.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    Box(
                        modifier = Modifier
                            .width(16.dp)
                            .height(26.dp),
                        contentAlignment = Alignment.Center
                    ) {
                        Box(
                            modifier = Modifier
                                .width(trackWidth)
                                .height(26.dp)
                                .background(trackColor)
                        )
                    }

                    val segLabel = if (section.isLoop && idx == section.stationIDs.lastIndex) {
                        val firstName = fullMap.station(section.stationIDs.first())?.name ?: ""
                        "环线闭合段 → $firstName · ${String.format(Locale.US, "%.1f", seg.distanceKm)} km"
                    } else {
                        "${String.format(Locale.US, "%.1f", seg.distanceKm)} km"
                    }

                    Row(
                        modifier = Modifier
                            .weight(1f)
                            .clip(RoundedCornerShape(2.5.dp))
                            .background(boxBg)
                            .border(0.8.dp, if (isLit) lineColor else colors.outlineVariant.copy(alpha = 0.6f), RoundedCornerShape(2.5.dp))
                            .padding(horizontal = 8.dp, vertical = 4.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        RelayText(
                            text = segLabel,
                            color = if (isLit) colors.onSurface else colors.supportingText,
                            fontSize = 11.sp
                        )
                        RelayText(
                            text = if (isLit) "已点亮" else "点击打卡",
                            color = if (isLit) lineColor else colors.supportingText,
                            fontSize = 11.sp,
                            fontWeight = FontWeight.Bold
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun NetworkOverviewLineCard(
    line: FullMapLineInfo,
    viewModel: ToolboxViewModel,
    checkedSet: Set<String>,
    onSelectLine: (Int) -> Unit
) {
    val colors = LocalRelayColors.current
    val fullMap = viewModel.fullMap
    val segs = fullMap.segments(line.id)
    val litSegs = segs.filter { it.key in checkedSet }
    val lit = litSegs.size
    val checkedKm = litSegs.sumOf { it.distanceKm }
    val totalKm = segs.sumOf { it.distanceKm }
    val pct = fullMap.explorationPercentage(line.id, checkedSet)
    val lc = Color(line.colorArgb)
    val shape = RoundedCornerShape(3.5.dp)

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .relayClickable(pressedScale = 0.985f) { onSelectLine(line.id) }
            .clip(shape)
            .background(colors.card)
            .border(1.1.dp, colors.panelFrame, shape)
            .padding(12.dp),
        verticalArrangement = Arrangement.spacedBy(7.dp)
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween
        ) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                RelayLineBadge(line.name, line.colorArgb, line.usesDarkForeground)
                line.kind.badgeText?.let { tag ->
                    RelayText(tag, color = colors.supportingText, fontSize = 11.sp)
                }
            }
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                RelayText(
                    "$lit/${segs.size} 段 · ${String.format(Locale.US, "%.1f/%.0f km", checkedKm, totalKm)}",
                    color = colors.supportingText,
                    fontSize = 11.sp
                )
                RelayRollingText(
                    text = "探索度 $pct%",
                    color = explorationBadgeColor(pct, lc, colors.signalGreen, colors.supportingText),
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Bold
                )
            }
        }
        RelayHatchedProgressBar(
            progress = if (segs.isNotEmpty()) lit.toDouble() / segs.size.toDouble() else 0.0,
            fillColor = if (pct >= 100) colors.signalGreen else lc
        )
    }
}

@Composable
private fun VisitedStationsDialog(
    viewModel: ToolboxViewModel,
    visitedIDs: Set<Int>,
    onJump: (FullMapStation, Int) -> Unit,
    onDismiss: () -> Unit
) {
    val colors = LocalRelayColors.current
    val fullMap = viewModel.fullMap
    val stations = remember(visitedIDs) {
        visitedIDs.sorted().mapNotNull { fullMap.station(it) }
    }

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    ) {
        Box(modifier = Modifier.fillMaxSize()) {
            RelayMosaicBackground()
            Column(modifier = Modifier.fillMaxSize()) {
                RelayTopHeaderBar(title = "已到达站点清单（${stations.size} 站）") {
                    RelayKeycapButton("关闭", onClick = onDismiss)
                }

                if (stations.isEmpty()) {
                    Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                        RelayText("暂未点亮任何车站路段", color = colors.supportingText, fontSize = 14.sp)
                    }
                } else {
                    LazyColumn(
                        modifier = Modifier.fillMaxSize().padding(16.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        items(stations, key = { it.id }) { st ->
                            val shape = RoundedCornerShape(3.dp)
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clip(shape)
                                    .background(colors.card)
                                    .border(1.dp, colors.panelFrame, shape)
                                    .padding(horizontal = 12.dp, vertical = 10.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.SpaceBetween
                            ) {
                                RelayText(st.name, fontSize = 14.5.sp, fontWeight = FontWeight.Bold)
                                Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                                    st.lineIDs.forEach { lid ->
                                        fullMap.line(lid)?.let { line ->
                                            RelayLineBadge(
                                                label = line.shortName,
                                                colorArgb = line.colorArgb,
                                                darkText = line.usesDarkForeground,
                                                modifier = Modifier.clickable { onJump(st, lid) }
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
