package com.shmetro.toolbox.ui.screens

import android.content.Context
import android.graphics.BitmapFactory
import android.util.LruCache
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.Image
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
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.DirectionsTransit
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Storage
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.shmetro.toolbox.data.MetroFleetDatabase
import com.shmetro.toolbox.data.MetroTrainSeries
import com.shmetro.toolbox.data.TrainCheckInRecord
import com.shmetro.toolbox.data.TrainLookupMatch
import com.shmetro.toolbox.ui.theme.LocalRelayColors
import com.shmetro.toolbox.ui.theme.RelayCard
import com.shmetro.toolbox.ui.theme.RelayChineseFontFamily
import com.shmetro.toolbox.ui.theme.RelayHatchedProgressBar
import com.shmetro.toolbox.ui.theme.RelayInnerBox
import com.shmetro.toolbox.ui.theme.RelayKeycapButton
import com.shmetro.toolbox.ui.theme.RelayLineBadge
import com.shmetro.toolbox.ui.theme.RelayMetricTile
import com.shmetro.toolbox.ui.theme.RelayMosaicBackground
import com.shmetro.toolbox.ui.theme.RelayPrimaryButton
import com.shmetro.toolbox.ui.theme.RelayRollingText
import com.shmetro.toolbox.ui.theme.RelaySegmentedRow
import com.shmetro.toolbox.ui.theme.RelaySquareIconButton
import com.shmetro.toolbox.ui.theme.RelayText
import com.shmetro.toolbox.ui.theme.RelayTopHeaderBar
import com.shmetro.toolbox.ui.theme.relayClickable
import com.shmetro.toolbox.ui.theme.rememberRelayHaptics
import com.shmetro.toolbox.viewmodel.ToolboxViewModel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.util.Locale

private object TrainHeadBitmapCache {
    private val cache = LruCache<String, ImageBitmap>(64)

    fun peek(assetName: String): ImageBitmap? = synchronized(cache) { cache.get(assetName) }

    suspend fun loadAsync(context: Context, assetName: String): ImageBitmap? {
        peek(assetName)?.let { return it }
        return withContext(Dispatchers.IO) {
            runCatching {
                context.assets.open("train_heads/$assetName.png").use { stream ->
                    BitmapFactory.decodeStream(stream)?.asImageBitmap()
                }
            }.getOrNull()?.also { bmp ->
                synchronized(cache) { cache.put(assetName, bmp) }
            }
        }
    }
}

@Composable
private fun TrainHeadPlate(
    assetName: String?,
    lineColor: Color,
    size: Dp = 64.dp,
    showFrame: Boolean = true
) {
    val colors = LocalRelayColors.current
    val context = LocalContext.current
    val initialBitmap = remember(assetName) { assetName?.let { TrainHeadBitmapCache.peek(it) } }
    val bitmap by produceState(initialValue = initialBitmap, key1 = assetName) {
        if (assetName == null) {
            value = null
        } else if (value == null) {
            value = TrainHeadBitmapCache.loadAsync(context, assetName)
        }
    }
    val imgAlpha by animateFloatAsState(
        targetValue = if (bitmap != null) 1f else 0f,
        animationSpec = tween(durationMillis = 160),
        label = "headFadeIn"
    )

    val shape = RoundedCornerShape(if (size >= 80.dp) 4.dp else 3.dp)
    val inset = when {
        size >= 80.dp -> 6.dp
        size >= 48.dp -> 4.dp
        else -> 1.dp
    }

    Box(
        modifier = Modifier
            .size(size)
            .clip(shape)
            .then(
                if (showFrame) {
                    Modifier
                        .background(colors.surfaceContainer)
                        .border(1.dp, colors.panelFrame.copy(alpha = 0.8f), shape)
                } else {
                    Modifier
                }
            ),
        contentAlignment = Alignment.Center
    ) {
        val loaded = bitmap
        if (loaded != null) {
            Image(
                bitmap = loaded,
                contentDescription = assetName,
                contentScale = ContentScale.Fit,
                filterQuality = FilterQuality.High,
                modifier = Modifier
                    .fillMaxSize()
                    .graphicsLayer { alpha = imgAlpha }
                    .padding(inset)
                    .padding(bottom = if (showFrame) 2.dp else 0.dp)
            )
        } else {
            Icon(
                imageVector = Icons.Filled.DirectionsTransit,
                contentDescription = null,
                tint = lineColor.copy(alpha = if (assetName == null) 1f else 0.35f),
                modifier = Modifier.size((size.value * 0.42f).dp)
            )
        }

        if (showFrame) {
            Box(
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .fillMaxWidth()
                    .height(if (size >= 80.dp) 3.dp else 2.5.dp)
                    .background(lineColor)
            )
        }
    }
}

private enum class FleetTabMode(val title: String) {
    CATALOG("车型总览"),
    MY_RECORDS("我的车辆足迹")
}

private sealed interface InspectingTrain {
    data class Catalog(val match: TrainLookupMatch) : InspectingTrain
    data class Custom(val record: TrainCheckInRecord) : InspectingTrain
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun TrainCheckInScreen(
    viewModel: ToolboxViewModel,
    onOpenBackup: () -> Unit,
    onOpenSettings: () -> Unit,
    onShowToast: (String) -> Unit
) {
    val state by viewModel.state.collectAsState()
    val colors = LocalRelayColors.current
    val haptics = rememberRelayHaptics()
    val fleet = MetroFleetDatabase

    var tabMode by remember { mutableStateOf(FleetTabMode.CATALOG) }
    var selectedLineName by remember { mutableStateOf(fleet.lineNamesOrdered.firstOrNull() ?: "1号线") }
    var expandedSeriesIds by remember { mutableStateOf(setOf("01A02", "02A01", "11A01")) }
    var query by remember { mutableStateOf("") }
    var inspecting by remember { mutableStateOf<InspectingTrain?>(null) }
    val lineStripState = rememberLazyListState()

    LaunchedEffect(selectedLineName) {
        val idx = fleet.lineNamesOrdered.indexOf(selectedLineName)
        if (idx >= 0) {
            lineStripState.animateScrollToItem(idx)
        }
    }

    val checkedNumbers = remember(state.trainCheckIns) {
        state.trainCheckIns.map { it.trainNumber.uppercase(Locale.US) }.toSet()
    }
    val checkedModelsCount = remember(state.trainCheckIns) {
        state.trainCheckIns.map { it.modelCode }.toSet().size
    }
    val searchPair = remember(query) { fleet.search(query) }
    val exactMatch = searchPair.first
    val matchedSeries = searchPair.second

    val activeSeriesList = remember(query, matchedSeries, selectedLineName) {
        if (query.trim().isNotEmpty() && matchedSeries.isNotEmpty()) {
            matchedSeries
        } else {
            fleet.seriesByLine[selectedLineName].orEmpty()
        }
    }

    val groupedRecords = remember(state.trainCheckIns) {
        val map = state.trainCheckIns.groupBy { it.lineName }
        val knownLines = fleet.lineNamesOrdered.filter { it in map }
        val extraLines = map.keys.filterNot { it in knownLines }.sorted()
        (knownLines + extraLines).map { ln ->
            ln to map[ln].orEmpty().sortedWith { a, b -> fleet.naturalCompare(a.trainNumber, b.trainNumber) }
        }
    }

    Column(modifier = Modifier.fillMaxSize()) {
        RelayTopHeaderBar(title = "在役车辆打卡") {
            RelaySquareIconButton(Icons.Filled.Storage, "备份与同步", onClick = onOpenBackup)
            RelaySquareIconButton(Icons.Filled.Settings, "外观与设置", onClick = onOpenSettings)
        }

        // Virtualized 120fps LazyColumn centered up to 680dp for tablets & landscape
        Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
        LazyColumn(
            modifier = Modifier
                .fillMaxSize()
                .widthIn(max = 680.dp),
            contentPadding = PaddingValues(horizontal = 16.dp, vertical = 14.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            // 1. Summary Card
            item(key = "fleet_summary") {
                RelayCard {
                    RelayText("上海轨交在役车号库", fontSize = 19.sp, fontWeight = FontWeight.Bold)
                    RelayText(
                        "仅收录全路网在役运营车型，支持 4/5 位车号与 5/6 位车厢号自动识别",
                        color = colors.supportingText,
                        fontSize = 11.5.sp
                    )
                    Spacer(modifier = Modifier.height(12.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        RelayMetricTile(
                            title = "已打卡列车",
                            value = "${state.trainCheckIns.size} / ${fleet.totalTrainCount}",
                            subtitle = String.format(
                                Locale.US,
                                "覆盖全网 %.1f%%",
                                if (fleet.totalTrainCount > 0) state.trainCheckIns.size * 100.0 / fleet.totalTrainCount else 0.0
                            ),
                            tint = colors.signalGreen,
                            modifier = Modifier.weight(1f)
                        )
                        RelayMetricTile(
                            title = "已集齐车型",
                            value = "$checkedModelsCount / ${fleet.allSeries.size} 种",
                            subtitle = "${fleet.lineNamesOrdered.size} 条线路在役车型",
                            tint = colors.signalBlue,
                            modifier = Modifier.weight(1f)
                        )
                    }
                    Spacer(modifier = Modifier.height(10.dp))
                    RelayHatchedProgressBar(
                        progress = if (fleet.totalTrainCount > 0) state.trainCheckIns.size.toDouble() / fleet.totalTrainCount else 0.0,
                        fillColor = colors.lampColor
                    )
                }
            }

            // 2. Smart Search & Instant Carriage Recognition
            item(key = "fleet_search") {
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
                            if (query.isEmpty()) {
                                RelayText("输入车号/车厢号/车型（如 1152、110521、JC4001）", color = colors.supportingText, fontSize = 12.5.sp)
                            }
                            BasicTextField(
                                value = query,
                                onValueChange = { query = it },
                                singleLine = true,
                                textStyle = TextStyle(color = colors.onSurface, fontSize = 14.sp, fontFamily = RelayChineseFontFamily),
                                cursorBrush = SolidColor(colors.primary),
                                modifier = Modifier.fillMaxWidth()
                            )
                        }
                        if (query.isNotEmpty()) {
                            Icon(
                                Icons.Filled.Close,
                                contentDescription = "清除",
                                tint = colors.supportingText,
                                modifier = Modifier.size(17.dp).clickable { query = "" }
                            )
                        }
                    }

                    // Quick sample lookup pills when search is empty (parity with iOS)
                    if (query.isEmpty()) {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .horizontalScroll(rememberScrollState()),
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            RelayText("试试查：", color = colors.supportingText, fontSize = 11.sp)
                            listOf("1152", "0201", "0952", "14025", "JC4001", "T0105").forEach { sample ->
                                val chipShape = RoundedCornerShape(2.5.dp)
                                Box(
                                    modifier = Modifier
                                        .relayClickable(pressedScale = 0.95f) {
                                            query = sample
                                            tabMode = FleetTabMode.CATALOG
                                        }
                                        .clip(chipShape)
                                        .background(colors.surfaceContainer)
                                        .border(0.9.dp, colors.outlineVariant, chipShape)
                                        .padding(horizontal = 8.dp, vertical = 4.dp)
                                ) {
                                    RelayText(sample, color = colors.primary, fontSize = 11.5.sp, fontWeight = FontWeight.SemiBold)
                                }
                            }
                        }
                    }

                    AnimatedVisibility(
                        visible = exactMatch != null || (query.trim().length >= 3 && matchedSeries.isEmpty()),
                        enter = expandVertically(spring(dampingRatio = 0.85f, stiffness = 420f)) + fadeIn(tween(150)),
                        exit = shrinkVertically(tween(150)) + fadeOut(tween(120))
                    ) {
                        if (exactMatch != null) {
                            val isChecked = exactMatch.trainNumber.uppercase(Locale.US) in checkedNumbers
                            val s = exactMatch.series
                            RelayCard(contentPadding = 12.dp) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                                ) {
                                    TrainHeadPlate(
                                        assetName = exactMatch.headAssetName,
                                        lineColor = Color(s.lineColorArgb),
                                        size = 68.dp
                                    )
                                    Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                                            RelayLineBadge(s.lineName, s.lineColorArgb, s.usesDarkForeground)
                                            RelayText(exactMatch.trainNumber, fontSize = 17.sp, fontWeight = FontWeight.Bold)
                                            RelayText("· ${s.modelCode}", color = colors.supportingText, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                                        }
                                        exactMatch.matchedCarriageNumber?.let { car ->
                                            RelayText("已由车厢号 $car 自动识别所属列车", color = colors.signalGreen, fontSize = 11.5.sp, fontWeight = FontWeight.SemiBold)
                                        }
                                        RelayText("${s.formation} · ${s.manufacturer} · ${s.maxSpeedKmh}km/h", color = colors.supportingText, fontSize = 11.5.sp)
                                    }
                                    if (isChecked) {
                                        RelayKeycapButton("已打卡", icon = Icons.Filled.Check, textColor = colors.signalGreen) {
                                            inspecting = InspectingTrain.Catalog(exactMatch)
                                        }
                                    } else {
                                        RelayKeycapButton("打卡", icon = Icons.Filled.Add, textColor = colors.primary) {
                                            haptics.confirm()
                                            viewModel.checkInTrain(exactMatch.trainNumber, s.modelCode, s.lineName)
                                            onShowToast("已打卡 ${exactMatch.trainNumber} (${s.modelCode})")
                                        }
                                    }
                                }
                            }
                        } else if (query.trim().length >= 3 && matchedSeries.isEmpty()) {
                            val customNum = query.trim().uppercase(Locale.US)
                            val isChecked = customNum in checkedNumbers
                            RelayCard(contentPadding = 12.dp) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                                        RelayText("未收录的新车或特殊编号：$customNum", fontSize = 13.5.sp, fontWeight = FontWeight.Bold)
                                        RelayText("可归入当前所选线路（$selectedLineName）手动打卡", color = colors.supportingText, fontSize = 11.5.sp)
                                    }
                                    RelayKeycapButton(if (isChecked) "取消打卡" else "手动打卡") {
                                        if (isChecked) {
                                            viewModel.removeTrainCheckIn(customNum)
                                            onShowToast("已取消打卡 $customNum")
                                        } else {
                                            viewModel.checkInTrain(customNum, "自定义列车", selectedLineName)
                                            onShowToast("已手动打卡 $customNum")
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // 3. Spring-Sliding Mode Switcher
            item(key = "fleet_mode_bar") {
                RelaySegmentedRow(
                    items = FleetTabMode.entries,
                    selected = tabMode,
                    labelOf = {
                        if (it == FleetTabMode.MY_RECORDS) "${it.title} (${state.trainCheckIns.size})" else it.title
                    },
                    onSelect = { tabMode = it }
                )
            }

            // 4. Content items
            if (tabMode == FleetTabMode.CATALOG) {
                if (query.trim().isEmpty() || matchedSeries.isEmpty()) {
                    item(key = "fleet_line_strip") {
                        LazyRow(
                            state = lineStripState,
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            items(fleet.lineNamesOrdered, key = { it }) { ln ->
                                val visual = fleet.lineVisual(ln)
                                val lc = Color(visual?.first ?: 0xFF24221EL)
                                val darkText = visual?.second ?: false
                                val active = ln == selectedLineName
                                val shape = RoundedCornerShape(2.5.dp)
                                val short = ln.replace("号线", "")
                                val bg by animateColorAsState(if (active) lc else colors.card, tween(160), label = "lineBg_$ln")
                                Row(
                                    modifier = Modifier
                                        .relayClickable(pressedScale = 0.95f) {
                                            selectedLineName = ln
                                            fleet.seriesByLine[ln]?.firstOrNull()?.let { first ->
                                                expandedSeriesIds = expandedSeriesIds + first.id
                                            }
                                        }
                                        .clip(shape)
                                        .background(bg)
                                        .border(if (active) 1.5.dp else 1.dp, if (active) colors.panelFrame else colors.outlineVariant, shape)
                                        .padding(horizontal = 9.dp, vertical = 6.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                                ) {
                                    if (!active) Box(modifier = Modifier.size(6.dp).background(lc))
                                    RelayText(
                                        text = short,
                                        color = if (active) (if (darkText) Color(0xFF1A1916) else Color.White) else colors.onSurface,
                                        fontSize = 12.sp,
                                        fontWeight = FontWeight.Bold
                                    )
                                }
                            }
                        }
                    }
                }

                items(activeSeriesList, key = { "series_${it.id}" }) { series ->
                    val expanded = activeSeriesList.size <= 2 || series.id in expandedSeriesIds
                    TrainSeriesCard(
                        series = series,
                        expanded = expanded,
                        checkedNumbers = checkedNumbers,
                        onToggleExpand = {
                            expandedSeriesIds = if (series.id in expandedSeriesIds) {
                                expandedSeriesIds - series.id
                            } else {
                                expandedSeriesIds + series.id
                            }
                        },
                        onTapTrain = { num ->
                            if (num.uppercase(Locale.US) in checkedNumbers) {
                                inspecting = InspectingTrain.Catalog(TrainLookupMatch(num, series))
                            } else {
                                haptics.confirm()
                                viewModel.checkInTrain(num, series.modelCode, series.lineName)
                                onShowToast("已打卡 ${series.lineName} $num（${series.modelCode}）")
                            }
                        }
                    )
                }
            } else {
                if (state.trainCheckIns.isEmpty()) {
                    item(key = "fleet_empty_records") {
                        RelayCard {
                            RelayText(
                                "还没有已打卡的列车，请在上方输入车号或切换「车型总览」点击车号打卡。",
                                color = colors.supportingText,
                                fontSize = 13.sp
                            )
                        }
                    }
                } else {
                    items(groupedRecords, key = { "group_${it.first}" }) { (lineName, lineRecords) ->
                        MyTrainLineGroupCard(
                            lineName = lineName,
                            lineRecords = lineRecords,
                            onTapRecord = { rec ->
                                val matched = fleet.lookup(rec.trainNumber)
                                inspecting = if (matched != null) {
                                    InspectingTrain.Catalog(matched)
                                } else {
                                    InspectingTrain.Custom(rec)
                                }
                            }
                        )
                    }
                }
            }

            item(key = "fleet_bottom_pad") { Spacer(modifier = Modifier.height(16.dp)) }
        }
        }
    }

    when (val active = inspecting) {
        is InspectingTrain.Catalog -> {
            val match = active.match
            val isChecked = match.trainNumber.uppercase(Locale.US) in checkedNumbers
            TrainDetailDialog(
                match = match,
                isChecked = isChecked,
                onToggleCheckIn = {
                    if (isChecked) {
                        viewModel.removeTrainCheckIn(match.trainNumber)
                        onShowToast("已取消打卡 ${match.trainNumber}")
                    } else {
                        haptics.confirm()
                        viewModel.checkInTrain(match.trainNumber, match.series.modelCode, match.series.lineName)
                        onShowToast("已打卡 ${match.trainNumber} (${match.series.modelCode})")
                    }
                    inspecting = null
                },
                onDismiss = { inspecting = null }
            )
        }
        is InspectingTrain.Custom -> {
            CustomTrainDetailDialog(
                record = active.record,
                onRemove = {
                    viewModel.removeTrainCheckIn(active.record.trainNumber)
                    onShowToast("已取消打卡 ${active.record.trainNumber}")
                    inspecting = null
                },
                onDismiss = { inspecting = null }
            )
        }
        null -> Unit
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun TrainSeriesCard(
    series: MetroTrainSeries,
    expanded: Boolean,
    checkedNumbers: Set<String>,
    onToggleExpand: () -> Unit,
    onTapTrain: (String) -> Unit
) {
    val colors = LocalRelayColors.current
    val lc = Color(series.lineColorArgb)
    val checkedInSeries = remember(series.id, checkedNumbers) {
        series.trainNumbers.count { it.uppercase(Locale.US) in checkedNumbers }
    }
    val chevronRot by animateFloatAsState(
        targetValue = if (expanded) 180f else 0f,
        animationSpec = spring(dampingRatio = 0.8f, stiffness = 460f),
        label = "chevron_${series.id}"
    )

    RelayCard(contentPadding = 14.dp) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .clickable(onClick = onToggleExpand),
            verticalAlignment = Alignment.Top,
            horizontalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            TrainHeadPlate(
                assetName = series.headAssetName,
                lineColor = lc,
                size = 64.dp
            )

            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                        RelayLineBadge(series.modelCode, series.lineColorArgb, series.usesDarkForeground)
                        series.legacyCode?.let { legacy ->
                            RelayText(legacy, color = colors.supportingText, fontSize = 11.sp)
                        }
                    }
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                        RelayRollingText(
                            text = "$checkedInSeries/${series.trainNumbers.size}",
                            color = if (checkedInSeries == series.trainNumbers.size) colors.signalGreen else colors.supportingText,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Bold
                        )
                        Icon(
                            imageVector = Icons.Filled.KeyboardArrowDown,
                            contentDescription = null,
                            tint = colors.supportingText,
                            modifier = Modifier
                                .size(16.dp)
                                .graphicsLayer { rotationZ = chevronRot }
                        )
                    }
                }

                RelayText(
                    "${series.formation} · ${series.manufacturer} · ${series.introYear} · ${series.maxSpeedKmh}km/h",
                    color = colors.supportingText,
                    fontSize = 11.5.sp
                )
                RelayText(series.features, color = colors.onSurface, fontSize = 12.sp)
                if (series.trainNumbers.isNotEmpty()) {
                    Spacer(modifier = Modifier.height(2.dp))
                    RelayHatchedProgressBar(
                        progress = checkedInSeries.toDouble() / series.trainNumbers.size.toDouble(),
                        fillColor = if (checkedInSeries == series.trainNumbers.size) colors.signalGreen else lc
                    )
                }
            }
        }

        // Smooth Motion Primitives Disclosure / Accordion expand
        AnimatedVisibility(
            visible = expanded,
            enter = expandVertically(spring(dampingRatio = 0.86f, stiffness = 420f)) + fadeIn(tween(150)),
            exit = shrinkVertically(spring(dampingRatio = 0.9f, stiffness = 480f)) + fadeOut(tween(110))
        ) {
            Column {
                Spacer(modifier = Modifier.height(8.dp))
                RelayText(
                    "点按未打卡车号一键打卡，再次点按可查看详情或取消：",
                    color = colors.supportingText,
                    fontSize = 10.5.sp
                )
                Spacer(modifier = Modifier.height(6.dp))
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    series.trainNumbers.forEach { num ->
                        val lit = num.uppercase(Locale.US) in checkedNumbers
                        val tileBg by animateColorAsState(
                            targetValue = if (lit) lc else colors.surfaceContainer,
                            animationSpec = tween(durationMillis = 160),
                            label = "trainTile_$num"
                        )
                        val shape = RoundedCornerShape(2.5.dp)
                        Box(
                            modifier = Modifier
                                .relayClickable(pressedScale = 0.94f) { onTapTrain(num) }
                                .clip(shape)
                                .background(tileBg)
                                .border(if (lit) 1.3.dp else 0.9.dp, if (lit) colors.panelFrame else colors.outlineVariant, shape)
                                .padding(horizontal = 8.dp, vertical = 5.dp)
                        ) {
                            RelayText(
                                text = num,
                                color = if (lit) (if (series.usesDarkForeground) Color(0xFF1A1916) else Color.White) else colors.onSurface,
                                fontSize = 12.sp,
                                fontWeight = if (lit) FontWeight.Bold else FontWeight.Normal
                            )
                        }
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun MyTrainLineGroupCard(
    lineName: String,
    lineRecords: List<TrainCheckInRecord>,
    onTapRecord: (TrainCheckInRecord) -> Unit
) {
    val colors = LocalRelayColors.current
    val fleet = MetroFleetDatabase
    val visual = fleet.lineVisual(lineName)
    val colorArgb = visual?.first ?: 0xFF24221EL
    val darkText = visual?.second ?: false

    RelayCard(contentPadding = 12.dp) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            RelayLineBadge(lineName, colorArgb, darkText)
            RelayRollingText(
                text = "已乘 ${lineRecords.size} 列",
                color = colors.supportingText,
                fontSize = 12.sp,
                fontWeight = FontWeight.SemiBold
            )
        }
        Spacer(modifier = Modifier.height(10.dp))
        FlowRow(
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            lineRecords.forEach { rec ->
                val shape = RoundedCornerShape(2.5.dp)
                val recSeries = fleet.series(rec.modelCode)
                val headAsset = fleet.trainHeadAssetName(recSeries?.id, rec.modelCode, rec.trainNumber)
                Row(
                    modifier = Modifier
                        .relayClickable(pressedScale = 0.96f) { onTapRecord(rec) }
                        .clip(shape)
                        .background(colors.surfaceContainer)
                        .border(1.dp, colors.panelFrame.copy(alpha = 0.8f), shape)
                        .padding(horizontal = 8.dp, vertical = 5.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    TrainHeadPlate(
                        assetName = headAsset,
                        lineColor = Color(colorArgb),
                        size = 26.dp,
                        showFrame = false
                    )
                    RelayText(rec.trainNumber, fontSize = 13.sp, fontWeight = FontWeight.Bold)
                    RelayText(rec.modelCode, color = colors.supportingText, fontSize = 11.sp)
                }
            }
        }
    }
}

@Composable
private fun TrainDetailDialog(
    match: TrainLookupMatch,
    isChecked: Boolean,
    onToggleCheckIn: () -> Unit,
    onDismiss: () -> Unit
) {
    val colors = LocalRelayColors.current
    val s = match.series

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    ) {
        Box(modifier = Modifier.fillMaxSize()) {
            RelayMosaicBackground()
            Column(modifier = Modifier.fillMaxSize()) {
                RelayTopHeaderBar(title = "列车技术档案 · ${match.trainNumber}") {
                    RelayKeycapButton("关闭", onClick = onDismiss)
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
                            horizontalArrangement = Arrangement.spacedBy(14.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            TrainHeadPlate(
                                assetName = match.headAssetName,
                                lineColor = Color(s.lineColorArgb),
                                size = 108.dp
                            )
                            Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
                                RelayLineBadge(s.lineName, s.lineColorArgb, s.usesDarkForeground)
                                RelayText(match.trainNumber, fontSize = 24.sp, fontWeight = FontWeight.Bold)
                                RelayText(s.modelCode, color = colors.supportingText, fontSize = 15.sp, fontWeight = FontWeight.Bold)
                            }
                        }
                        Spacer(modifier = Modifier.height(12.dp))
                        RelayInnerBox(modifier = Modifier.fillMaxWidth()) {
                            Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                SpecRow("所属线路", s.lineName)
                                SpecRow("车型代码", s.modelCode + (s.legacyCode?.let { "（原 $it）" } ?: ""))
                                SpecRow("编组形式", s.formation)
                                SpecRow("制造厂商", s.manufacturer)
                                SpecRow("上线年份", "${s.introYear} 年")
                                SpecRow("最高时速", "${s.maxSpeedKmh} km/h")
                                SpecRow("同批号段", s.rangeLabel)
                            }
                        }
                        Spacer(modifier = Modifier.height(10.dp))
                        RelayText(s.features, fontSize = 13.sp)
                    }

                    RelayPrimaryButton(
                        title = if (isChecked) "取消打卡该列车" else "打卡已乘坐该列车",
                        icon = if (isChecked) Icons.Filled.Close else Icons.Filled.Check,
                        onClick = onToggleCheckIn
                    )
                }
            }
        }
    }
}

@Composable
private fun CustomTrainDetailDialog(
    record: TrainCheckInRecord,
    onRemove: () -> Unit,
    onDismiss: () -> Unit
) {
    val colors = LocalRelayColors.current
    val fleet = MetroFleetDatabase
    val visual = fleet.lineVisual(record.lineName)
    val lineColor = Color(visual?.first ?: 0xFF24221EL)
    val headAsset = fleet.trainHeadAssetName(null, record.modelCode, record.trainNumber)

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    ) {
        Box(modifier = Modifier.fillMaxSize()) {
            RelayMosaicBackground()
            Column(modifier = Modifier.fillMaxSize()) {
                RelayTopHeaderBar(title = "自定义列车档案 · ${record.trainNumber}") {
                    RelayKeycapButton("关闭", onClick = onDismiss)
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
                            horizontalArrangement = Arrangement.spacedBy(14.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            TrainHeadPlate(assetName = headAsset, lineColor = lineColor, size = 96.dp)
                            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                RelayLineBadge(record.lineName, visual?.first ?: 0xFF24221EL, visual?.second ?: false)
                                RelayText(record.trainNumber, fontSize = 22.sp, fontWeight = FontWeight.Bold)
                                RelayText(record.modelCode, color = colors.supportingText, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                            }
                        }
                    }
                    RelayPrimaryButton(
                        title = "取消打卡该列车",
                        icon = Icons.Filled.Close,
                        onClick = onRemove
                    )
                }
            }
        }
    }
}

@Composable
private fun SpecRow(label: String, value: String) {
    val colors = LocalRelayColors.current
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween
    ) {
        RelayText(label, color = colors.supportingText, fontSize = 12.sp)
        RelayText(value, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold)
    }
}
