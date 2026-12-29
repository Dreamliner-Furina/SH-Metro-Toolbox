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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Archive
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CheckboxDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.shmetro.toolbox.data.ArchivedMetroPass
import com.shmetro.toolbox.data.PassRideRecord
import com.shmetro.toolbox.data.formatYuan
import com.shmetro.toolbox.ui.theme.LocalRelayColors
import com.shmetro.toolbox.ui.theme.RelayCard
import com.shmetro.toolbox.ui.theme.RelayChineseFontFamily
import com.shmetro.toolbox.ui.theme.RelayInnerBox
import com.shmetro.toolbox.ui.theme.RelayKeycapButton
import com.shmetro.toolbox.ui.theme.RelayLineBadge
import com.shmetro.toolbox.ui.theme.RelayMetricTile
import com.shmetro.toolbox.ui.theme.RelayMosaicBackground
import com.shmetro.toolbox.ui.theme.RelayPrimaryButton
import com.shmetro.toolbox.ui.theme.RelaySectionHeader
import com.shmetro.toolbox.ui.theme.RelaySquareIconButton
import com.shmetro.toolbox.ui.theme.RelayText
import com.shmetro.toolbox.ui.theme.RelayTopHeaderBar
import com.shmetro.toolbox.viewmodel.ToolboxViewModel

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ArchivePassDialog(
    viewModel: ToolboxViewModel,
    onArchived: (String) -> Unit,
    onDismiss: () -> Unit
) {
    val colors = LocalRelayColors.current
    val state = viewModel.current
    val pass = state.purchasedPass
    val actLocal = pass.activationLocalDate()
    val defaultTitle = "${actLocal.year}年${actLocal.monthValue}月 · ${pass.totalRides}次卡"

    var title by remember { mutableStateOf(defaultTitle) }
    var note by remember { mutableStateOf("") }
    var resetAfter by remember { mutableStateOf(true) }

    val (stations, lines) = remember(state.rideLogs) { viewModel.currentPassFootprint() }

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    ) {
        Box(modifier = Modifier.fillMaxSize()) {
            RelayMosaicBackground()
            Column(modifier = Modifier.fillMaxSize()) {
                RelayTopHeaderBar(title = "生成次卡到期留存卡") {
                    RelayKeycapButton("取消", onClick = onDismiss)
                }

                Column(
                    modifier = Modifier
                        .fillMaxSize()
                        .verticalScroll(rememberScrollState())
                        .padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp)
                ) {
                    RelayCard {
                        RelayText("留存卡片标题", fontSize = 12.sp, color = colors.supportingText)
                        Spacer(modifier = Modifier.height(4.dp))
                        RelayInputField(value = title, onValueChange = { title = it }, placeholder = defaultTitle)

                        Spacer(modifier = Modifier.height(12.dp))
                        RelayText("纪念备注（可选）", fontSize = 12.sp, color = colors.supportingText)
                        Spacer(modifier = Modifier.height(4.dp))
                        RelayInputField(value = note, onValueChange = { note = it }, placeholder = "如：早高峰通勤打卡纪念")

                        Spacer(modifier = Modifier.height(12.dp))
                        RelayText(
                            "本期乘车足迹：已乘 ${state.rideLogs.size} 次 · 到达 ${stations.size} 座车站 · 经过 ${lines.size} 条线路",
                            color = colors.supportingText,
                            fontSize = 12.sp
                        )
                        if (lines.isNotEmpty()) {
                            Spacer(modifier = Modifier.height(6.dp))
                            FlowRow(
                                horizontalArrangement = Arrangement.spacedBy(4.dp),
                                verticalArrangement = Arrangement.spacedBy(4.dp)
                            ) {
                                lines.forEach { ln ->
                                    val info = viewModel.fullMap.lineID(ln)?.let { viewModel.fullMap.line(it) }
                                    if (info != null) RelayLineBadge(info.shortName, info.colorArgb, info.usesDarkForeground)
                                }
                            }
                        }

                        Spacer(modifier = Modifier.height(10.dp))
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            modifier = Modifier.clickable { resetAfter = !resetAfter }
                        ) {
                            Checkbox(
                                checked = resetAfter,
                                onCheckedChange = { resetAfter = it },
                                colors = CheckboxDefaults.colors(checkedColor = colors.primary)
                            )
                            RelayText("留存后清空当前次卡与记录，方便开启下一张新卡", fontSize = 12.5.sp)
                        }
                    }

                    RelayPrimaryButton(
                        title = "保存为纪念留存卡",
                        icon = Icons.Filled.Archive,
                        onClick = {
                            val created = viewModel.archiveCurrentPass(title, note, resetAfter)
                            if (created != null) onArchived(created.title) else onDismiss()
                        }
                    )
                }
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ArchivedPassDetailDialog(
    archived: ArchivedMetroPass,
    viewModel: ToolboxViewModel,
    onShowToast: (String) -> Unit,
    onDeleted: () -> Unit,
    onDismiss: () -> Unit
) {
    val colors = LocalRelayColors.current
    var editingMeta by remember { mutableStateOf(false) }
    var editTitle by remember(archived.title) { mutableStateOf(archived.title) }
    var editNote by remember(archived.note) { mutableStateOf(archived.note) }
    var editingRide by remember { mutableStateOf<PassRideRecord?>(null) }

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    ) {
        Box(modifier = Modifier.fillMaxSize()) {
            RelayMosaicBackground()
            Column(modifier = Modifier.fillMaxSize()) {
                RelayTopHeaderBar(title = "次卡留存详情") {
                    RelayKeycapButton("完成", onClick = onDismiss)
                }

                Column(
                    modifier = Modifier
                        .fillMaxSize()
                        .verticalScroll(rememberScrollState())
                        .padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp)
                ) {
                    RelayCard {
                        if (editingMeta) {
                            RelayText("修改标题与备注", fontSize = 13.sp, fontWeight = FontWeight.Bold)
                            Spacer(modifier = Modifier.height(6.dp))
                            RelayInputField(value = editTitle, onValueChange = { editTitle = it }, placeholder = "卡片标题")
                            Spacer(modifier = Modifier.height(8.dp))
                            RelayInputField(value = editNote, onValueChange = { editNote = it }, placeholder = "备注信息")
                            Spacer(modifier = Modifier.height(10.dp))
                            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                RelayKeycapButton("取消", modifier = Modifier.weight(1f)) { editingMeta = false }
                                RelayPrimaryButton(
                                    title = "保存",
                                    icon = Icons.Filled.Check,
                                    height = 34.dp,
                                    modifier = Modifier.weight(1f)
                                ) {
                                    viewModel.updateArchivedPass(archived.id, editTitle, editNote)
                                    editingMeta = false
                                    onShowToast("已更新留存卡备注")
                                }
                            }
                        } else {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.Top
                            ) {
                                Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                                    RelayText(archived.title, fontSize = 19.sp, fontWeight = FontWeight.Bold)
                                    RelayText(archived.periodText(), color = colors.supportingText, fontSize = 12.sp)
                                    if (archived.note.isNotEmpty()) {
                                        RelayText(archived.note, color = colors.onSurface, fontSize = 13.sp)
                                    }
                                }
                                RelayKeycapButton("编辑", icon = Icons.Filled.Edit) { editingMeta = true }
                            }
                        }

                        Spacer(modifier = Modifier.height(12.dp))
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            RelayMetricTile(
                                title = "使用次数",
                                value = "${archived.usedRides} / ${archived.totalRides}",
                                subtitle = "有效期 ${archived.validDays} 天",
                                tint = colors.signalGreen,
                                modifier = Modifier.weight(1f)
                            )
                            RelayMetricTile(
                                title = "次卡乘车花费",
                                value = "¥${formatYuan(archived.passTotalWithBus)}",
                                subtitle = if (archived.isBrokenEven) "净省 ¥${formatYuan(archived.netSavingsVsPass)}" else "常规 ¥${formatYuan(archived.normalTotalWithBus)}",
                                tint = colors.signalAmber,
                                modifier = Modifier.weight(1f)
                            )
                        }
                    }

                    // Lines & stations reached
                    RelayCard {
                        RelaySectionHeader(title = "乘坐线路（${archived.riddenLineNames.size} 条）")
                        Spacer(modifier = Modifier.height(8.dp))
                        if (archived.riddenLineNames.isEmpty()) {
                            RelayText("未标注具体线路（可在下方单笔记录中补充）", color = colors.supportingText, fontSize = 12.sp)
                        } else {
                            FlowRow(
                                horizontalArrangement = Arrangement.spacedBy(5.dp),
                                verticalArrangement = Arrangement.spacedBy(5.dp)
                            ) {
                                archived.riddenLineNames.forEach { ln ->
                                    val info = viewModel.fullMap.lineID(ln)?.let { viewModel.fullMap.line(it) }
                                    if (info != null) RelayLineBadge(info.name, info.colorArgb, info.usesDarkForeground)
                                    else RelayText(ln, fontSize = 12.sp)
                                }
                            }
                        }

                        Spacer(modifier = Modifier.height(14.dp))
                        RelaySectionHeader(title = "到达车站（${archived.visitedStationNames.size} 座）")
                        Spacer(modifier = Modifier.height(8.dp))
                        FlowRow(
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                            verticalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            archived.visitedStationNames.forEach { st ->
                                RelayInnerBox {
                                    RelayText(
                                        st,
                                        fontSize = 12.sp,
                                        fontWeight = FontWeight.Medium,
                                        modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp)
                                    )
                                }
                            }
                        }
                    }

                    // Individual preserved rides (editable!)
                    if (archived.rideLogs.isNotEmpty()) {
                        RelaySectionHeader(title = "保留的乘车行程（${archived.rideLogs.size} 次）")
                        archived.rideLogs.forEach { ride ->
                            RelayCard(contentPadding = 12.dp) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                        RelayText("${ride.originName} → ${ride.destName}  ¥${ride.singleFare}", fontSize = 14.sp, fontWeight = FontWeight.Bold)
                                        if (ride.actualLineNames.isNotEmpty()) {
                                            FlowRow(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                                ride.actualLineNames.forEach { ln ->
                                                    val info = viewModel.fullMap.lineID(ln)?.let { viewModel.fullMap.line(it) }
                                                    if (info != null) RelayLineBadge(info.shortName, info.colorArgb, info.usesDarkForeground)
                                                }
                                            }
                                        }
                                    }
                                    RelaySquareIconButton(Icons.Filled.Edit, "编辑行程", size = 30.dp) { editingRide = ride }
                                }
                            }
                        }
                    }

                    RelayKeycapButton(
                        title = "删除这张留存卡",
                        textColor = colors.signalRed,
                        modifier = Modifier.fillMaxWidth(),
                        onClick = {
                            viewModel.deleteArchivedPass(archived.id)
                            onDeleted()
                        }
                    )
                }
            }
        }
    }

    editingRide?.let { r ->
        EditRideRecordDialog(
            ride = r,
            viewModel = viewModel,
            onSave = { updated ->
                viewModel.updateArchivedPassRide(archived.id, updated)
                editingRide = null
                onShowToast("已更新留存行程并同步全路网")
            },
            onDismiss = { editingRide = null }
        )
    }
}

@Composable
fun RelayInputField(
    value: String,
    onValueChange: (String) -> Unit,
    placeholder: String,
    modifier: Modifier = Modifier
) {
    val colors = LocalRelayColors.current
    val shape = RoundedCornerShape(3.dp)
    Box(
        modifier = modifier
            .fillMaxWidth()
            .clip(shape)
            .background(colors.surfaceContainer)
            .border(1.dp, colors.panelFrame.copy(alpha = 0.8f), shape)
            .padding(horizontal = 10.dp, vertical = 9.dp)
    ) {
        if (value.isEmpty()) {
            RelayText(placeholder, color = colors.supportingText, fontSize = 13.sp)
        }
        BasicTextField(
            value = value,
            onValueChange = onValueChange,
            singleLine = true,
            textStyle = TextStyle(color = colors.onSurface, fontSize = 14.sp, fontFamily = RelayChineseFontFamily),
            cursorBrush = SolidColor(colors.primary),
            modifier = Modifier.fillMaxWidth()
        )
    }
}
