package com.shmetro.toolbox.ui.screens

import android.content.Context
import android.graphics.BitmapFactory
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
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.DirectionsTransit
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Storage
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
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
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
import com.shmetro.toolbox.ui.theme.RelayIndicatorSquare
import com.shmetro.toolbox.ui.theme.RelayInnerBox
import com.shmetro.toolbox.ui.theme.RelayKeycapButton
import com.shmetro.toolbox.ui.theme.RelayLineBadge
import com.shmetro.toolbox.ui.theme.RelayMetricTile
import com.shmetro.toolbox.ui.theme.RelayMosaicBackground
import com.shmetro.toolbox.ui.theme.RelayPrimaryButton
import com.shmetro.toolbox.ui.theme.RelaySectionHeader
import com.shmetro.toolbox.ui.theme.RelaySegmentedRow
import com.shmetro.toolbox.ui.theme.RelaySquareIconButton
import com.shmetro.toolbox.ui.theme.RelayText
import com.shmetro.toolbox.ui.theme.RelayTopHeaderBar
import com.shmetro.toolbox.viewmodel.ToolboxViewModel
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap

private object TrainHeadBitmapCache {
    private val cache = ConcurrentHashMap<String, ImageBitmap>()

    fun load(context: Context, assetName: String): ImageBitmap? {
        cache[assetName]?.let { return it }
        return runCatching {
            context.assets.open("train_heads/$assetName.png").use { stream ->
                BitmapFactory.decodeStream(stream)?.asImageBitmap()
            }
        }.getOrNull()?.also { bmp ->
            cache[assetName] = bmp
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
    val bitmap = remember(assetName) {
        assetName?.let { TrainHeadBitmapCache.load(context, it) }
    }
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
        if (bitmap != null) {
            Image(
                bitmap = bitmap,
                contentDescription = assetName,
                contentScale = ContentScale.Fit,
                filterQuality = FilterQuality.High,
                modifier = Modifier
                    .fillMaxSize()
                    .padding(inset)
                    .padding(bottom = if (showFrame) 2.dp else 0.dp)
            )
        } else {
            Icon(
                imageVector = Icons.Filled.DirectionsTransit,
                contentDescription = null,
                tint = lineColor,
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
    val fleet = MetroFleetDatabase

    var tabMode by remember { mutableStateOf(FleetTabMode.CATALOG) }
    var selectedLineName by remember { mutableStateOf(fleet.lineNamesOrdered.firstOrNull() ?: "1号线") }
    var query by remember { mutableStateOf("") }
    var detailMatch by remember { mutableStateOf<TrainLookupMatch?>(null) }

    val checkedNumbers = remember(state.trainCheckIns) {
        state.trainCheckIns.map { it.trainNumber.uppercase(Locale.US) }.toSet()
    }
    val checkedModelsCount = remember(state.trainCheckIns) {
        state.trainCheckIns.map { it.modelCode }.toSet().size
    }
    val searchPair = remember(query) { fleet.search(query) }
    val exactMatch = searchPair.first
    val matchedSeries = searchPair.second

    Column(modifier = Modifier.fillMaxSize()) {
        RelayTopHeaderBar(title = "在役车辆打卡") {
            RelaySquareIconButton(Icons.Filled.Storage, "备份与同步", onClick = onOpenBackup)
            RelaySquareIconButton(Icons.Filled.Settings, "外观与设置", onClick = onOpenSettings)
        }

        Column(
            modifier = Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 16.dp, vertical = 14.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            // 1. Summary Card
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

            // 2. Smart Train / Carriage Search Bar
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

                // Instant exact match or carriage match card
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
                                    detailMatch = exactMatch
                                }
                            } else {
                                RelayKeycapButton("打卡", icon = Icons.Filled.Add, textColor = colors.primary) {
                                    viewModel.checkInTrain(exactMatch.trainNumber, s.modelCode, s.lineName)
                                    onShowToast("已打卡 ${exactMatch.trainNumber} (${s.modelCode})")
                                }
                            }
                        }
                    }
                } else if (query.trim().length >= 3 && matchedSeries.isEmpty()) {
                    // Custom unlisted train entry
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

            // 3. Mode Switcher
            RelaySegmentedRow(
                items = FleetTabMode.entries,
                selected = tabMode,
                labelOf = {
                    if (it == FleetTabMode.MY_RECORDS) "${it.title} (${state.trainCheckIns.size})" else it.title
                },
                onSelect = { tabMode = it }
            )

            // 4. Body
            if (tabMode == FleetTabMode.CATALOG) {
                val activeSeriesList = if (query.trim().isNotEmpty() && matchedSeries.isNotEmpty()) {
                    matchedSeries
                } else {
                    // Line selector strip
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .horizontalScroll(rememberScrollState()),
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        fleet.lineNamesOrdered.forEach { ln ->
                            val visual = fleet.lineVisual(ln)
                            val lc = Color(visual?.first ?: 0xFF24221EL)
                            val darkText = visual?.second ?: false
                            val active = ln == selectedLineName
                            val shape = RoundedCornerShape(2.5.dp)
                            val short = ln.replace("号线", "")
                            Row(
                                modifier = Modifier
                                    .clip(shape)
                                    .background(if (active) lc else colors.card)
                                    .border(if (active) 1.5.dp else 1.dp, if (active) colors.panelFrame else colors.outlineVariant, shape)
                                    .clickable { selectedLineName = ln }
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
                    fleet.seriesByLine[selectedLineName].orEmpty()
                }

                activeSeriesList.forEach { series ->
                    TrainSeriesCard(
                        series = series,
                        checkedNumbers = checkedNumbers,
                        onTapTrain = { num ->
                            detailMatch = TrainLookupMatch(num, series)
                        }
                    )
                }
            } else {
                // My Train Footprints: strictly grouped by official line order & sorted by train number, NO dates/counts/notes!
                MyTrainFootprintsSection(
                    records = state.trainCheckIns,
                    onTapRecord = { rec ->
                        val matched = fleet.lookup(rec.trainNumber)
                        if (matched != null) {
                            detailMatch = matched
                        } else {
                            viewModel.removeTrainCheckIn(rec.trainNumber)
                            onShowToast("已取消打卡 ${rec.trainNumber}")
                        }
                    }
                )
            }

            Spacer(modifier = Modifier.height(20.dp))
        }
    }

    detailMatch?.let { match ->
        val isChecked = match.trainNumber.uppercase(Locale.US) in checkedNumbers
        TrainDetailDialog(
            match = match,
            isChecked = isChecked,
            onToggleCheckIn = {
                if (isChecked) {
                    viewModel.removeTrainCheckIn(match.trainNumber)
                    onShowToast("已取消打卡 ${match.trainNumber}")
                } else {
                    viewModel.checkInTrain(match.trainNumber, match.series.modelCode, match.series.lineName)
                    onShowToast("已打卡 ${match.trainNumber} (${match.series.modelCode})")
                }
                detailMatch = null
            },
            onDismiss = { detailMatch = null }
        )
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun TrainSeriesCard(
    series: MetroTrainSeries,
    checkedNumbers: Set<String>,
    onTapTrain: (String) -> Unit
) {
    val colors = LocalRelayColors.current
    val lc = Color(series.lineColorArgb)
    val checkedInSeries = series.trainNumbers.count { it.uppercase(Locale.US) in checkedNumbers }

    RelayCard(contentPadding = 14.dp) {
        Row(
            modifier = Modifier.fillMaxWidth(),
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
                    RelayText(
                        "$checkedInSeries / ${series.trainNumbers.size}",
                        color = if (checkedInSeries == series.trainNumbers.size) colors.signalGreen else colors.supportingText,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Bold
                    )
                }

                RelayText(
                    "${series.formation} · ${series.manufacturer} · ${series.introYear} · ${series.maxSpeedKmh}km/h",
                    color = colors.supportingText,
                    fontSize = 11.5.sp
                )
                RelayText(series.features, color = colors.onSurface, fontSize = 12.sp)
            }
        }
        Spacer(modifier = Modifier.height(10.dp))

        FlowRow(
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            series.trainNumbers.forEach { num ->
                val lit = num.uppercase(Locale.US) in checkedNumbers
                val shape = RoundedCornerShape(2.5.dp)
                Box(
                    modifier = Modifier
                        .clip(shape)
                        .background(if (lit) lc else colors.surfaceContainer)
                        .border(if (lit) 1.3.dp else 0.9.dp, if (lit) colors.panelFrame else colors.outlineVariant, shape)
                        .clickable { onTapTrain(num) }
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

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun MyTrainFootprintsSection(
    records: List<TrainCheckInRecord>,
    onTapRecord: (TrainCheckInRecord) -> Unit
) {
    val colors = LocalRelayColors.current
    val fleet = MetroFleetDatabase

    if (records.isEmpty()) {
        RelayCard {
            RelayText("还没有已打卡的列车，请在上方输入车号或切换「车型总览」点击车号打卡。", color = colors.supportingText, fontSize = 13.sp)
        }
        return
    }

    // Group strictly by official line order and sort by train number naturally
    val grouped = remember(records) {
        val map = records.groupBy { it.lineName }
        val knownLines = fleet.lineNamesOrdered.filter { it in map }
        val extraLines = map.keys.filterNot { it in knownLines }.sorted()
        (knownLines + extraLines).map { ln ->
            ln to map[ln].orEmpty().sortedWith { a, b -> fleet.naturalCompare(a.trainNumber, b.trainNumber) }
        }
    }

    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        grouped.forEach { (lineName, lineRecords) ->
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
                    RelayText("已乘 ${lineRecords.size} 列", color = colors.supportingText, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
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
                                .clip(shape)
                                .background(colors.surfaceContainer)
                                .border(1.dp, colors.panelFrame.copy(alpha = 0.8f), shape)
                                .clickable { onTapRecord(rec) }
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
