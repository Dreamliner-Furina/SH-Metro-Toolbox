package com.shmetro.toolbox.ui.screens

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.Upload
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.shmetro.toolbox.data.MetroBackup
import com.shmetro.toolbox.data.MetroBackupSummary
import com.shmetro.toolbox.ui.theme.LocalRelayColors
import com.shmetro.toolbox.ui.theme.RelayCard
import com.shmetro.toolbox.ui.theme.RelayInnerBox
import com.shmetro.toolbox.ui.theme.RelayKeycapButton
import com.shmetro.toolbox.ui.theme.RelayMetricTile
import com.shmetro.toolbox.ui.theme.RelayPrimaryButton
import com.shmetro.toolbox.ui.theme.RelayText
import com.shmetro.toolbox.ui.theme.RelayTopHeaderBar
import com.shmetro.toolbox.viewmodel.ToolboxViewModel
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

@Composable
fun BackupSyncScreen(
    viewModel: ToolboxViewModel,
    onBack: () -> Unit,
    onShowToast: (String) -> Unit
) {
    val state by viewModel.state.collectAsState()
    val fileSize by viewModel.storageFileSizeBytes.collectAsState()
    val loadError by viewModel.loadError.collectAsState()
    val colors = LocalRelayColors.current

    var pendingImport by remember { mutableStateOf<Pair<MetroBackup, MetroBackupSummary>?>(null) }
    var errorMessage by remember { mutableStateOf<String?>(null) }

    val exportLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.CreateDocument("application/json")
    ) { uri ->
        if (uri != null) {
            viewModel.exportBackupToUri(uri)
                .onSuccess { summary ->
                    onShowToast("已导出备份：${summary.overviewText}")
                }
                .onFailure { err ->
                    errorMessage = err.message ?: "导出失败"
                }
        }
    }

    val importLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.OpenDocument()
    ) { uri ->
        if (uri != null) {
            viewModel.inspectBackupFromUri(uri)
                .onSuccess { parsed -> pendingImport = parsed }
                .onFailure { err -> errorMessage = err.message ?: "备份文件解析失败" }
        }
    }

    val timeFmt = remember { DateTimeFormatter.ofPattern("yyyy.MM.dd HH:mm", Locale.CHINA) }
    val savedAtText = state.lastSavedAt?.let {
        Instant.ofEpochMilli(it).atZone(ZoneId.systemDefault()).format(timeFmt)
    } ?: "尚未写入"

    Column(modifier = Modifier.fillMaxSize()) {
        RelayTopHeaderBar(
            title = "本机备份与跨设备同步",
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
            loadError?.let { err ->
                RelayCard {
                    RelayText("本机存储异常提醒", color = colors.signalRed, fontSize = 15.sp, fontWeight = FontWeight.Bold)
                    Spacer(modifier = Modifier.height(4.dp))
                    RelayText(err, color = colors.supportingText, fontSize = 12.sp)
                    Spacer(modifier = Modifier.height(8.dp))
                    RelayKeycapButton("重新尝试读取", onClick = { viewModel.reloadFromDisk() })
                }
            }

            RelayCard {
                RelayText("当前本机数据概览", fontSize = 18.sp, fontWeight = FontWeight.Bold)
                RelayText(
                    "全部数据 100% 存储于手机本地沙盒，零云端上传，零账号绑定",
                    color = colors.supportingText,
                    fontSize = 11.5.sp
                )
                Spacer(modifier = Modifier.height(12.dp))
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        RelayMetricTile(
                            title = "乘车与留存",
                            value = "${state.rideLogs.size} 笔 / ${state.archivedPasses.size} 卡",
                            subtitle = "本期记录 / 历史留存",
                            tint = colors.signalGreen,
                            modifier = Modifier.weight(1f)
                        )
                        RelayMetricTile(
                            title = "打卡足迹",
                            value = "${state.checkedInSegments.size} 段 / ${state.trainCheckIns.size} 列",
                            subtitle = "全路网路段 / 列车车号",
                            tint = colors.signalBlue,
                            modifier = Modifier.weight(1f)
                        )
                    }
                }
                Spacer(modifier = Modifier.height(10.dp))
                RelayInnerBox(modifier = Modifier.fillMaxWidth()) {
                    Column(modifier = Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                        RelayText(
                            "离线内置路网：${viewModel.network.lines.size} 条计价线 ${viewModel.network.stations.size} 站 · ${viewModel.fullMap.lines.size} 条全路网 ${viewModel.fullMap.stations.size} 站",
                            color = colors.supportingText,
                            fontSize = 11.5.sp
                        )
                        RelayText(
                            "离线在役车型库：${viewModel.fleet.allSeries.size} 种车型 · ${viewModel.fleet.totalTrainCount} 列列车",
                            color = colors.supportingText,
                            fontSize = 11.5.sp
                        )
                        RelayText("最近本机写入：$savedAtText", color = colors.supportingText, fontSize = 11.5.sp)
                        fileSize?.let { bytes ->
                            RelayText(
                                String.format(Locale.US, "本机数据体积：%.1f KB", bytes / 1024.0),
                                color = colors.supportingText,
                                fontSize = 11.5.sp
                            )
                        }
                    }
                }
            }

            RelayCard {
                RelayText("单文件跨平台备份（iOS / macOS / Android 互通）", fontSize = 16.sp, fontWeight = FontWeight.Bold)
                RelayText(
                    "导出为「申通工具箱备份.json」，可通过微信、隔空投送、网盘或数据线在苹果与安卓设备之间直接互导。",
                    color = colors.supportingText,
                    fontSize = 12.sp
                )
                Spacer(modifier = Modifier.height(14.dp))
                RelayPrimaryButton(
                    title = "导出 JSON 备份文件",
                    icon = Icons.Filled.Upload,
                    onClick = { exportLauncher.launch(MetroBackup.FILE_NAME) }
                )
                Spacer(modifier = Modifier.height(10.dp))
                RelayKeycapButton(
                    title = "从 JSON 备份文件恢复",
                    icon = Icons.Filled.Download,
                    modifier = Modifier.fillMaxWidth().height(40.dp),
                    onClick = { importLauncher.launch(arrayOf("application/json", "*/*")) }
                )
            }

            Spacer(modifier = Modifier.height(16.dp))
            }
        }
    }

    pendingImport?.let { (backup, summary) ->
        val expTime = Instant.ofEpochMilli(summary.exportedAt).atZone(ZoneId.systemDefault()).format(timeFmt)
        AlertDialog(
            onDismissRequest = { pendingImport = null },
            title = { RelayText("确认从备份恢复？", fontSize = 16.sp, fontWeight = FontWeight.Bold) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    RelayText("导出时间：$expTime", fontSize = 12.5.sp)
                    RelayText("次卡状态：${summary.purchasedPassText}", fontSize = 12.5.sp)
                    RelayText(summary.overviewText, fontSize = 12.5.sp)
                    Spacer(modifier = Modifier.height(4.dp))
                    RelayText("恢复后将覆盖本机现有记录。", color = colors.signalRed, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    viewModel.restoreBackup(backup)
                    pendingImport = null
                    onShowToast("已成功恢复备份数据")
                }) {
                    RelayText("确认覆盖恢复", color = colors.primary, fontWeight = FontWeight.Bold)
                }
            },
            dismissButton = {
                TextButton(onClick = { pendingImport = null }) {
                    RelayText("取消")
                }
            }
        )
    }

    errorMessage?.let { msg ->
        AlertDialog(
            onDismissRequest = { errorMessage = null },
            title = { RelayText("备份操作提示", fontSize = 16.sp, fontWeight = FontWeight.Bold) },
            text = { RelayText(msg, fontSize = 13.sp) },
            confirmButton = {
                TextButton(onClick = { errorMessage = null }) {
                    RelayText("知道了", fontWeight = FontWeight.Bold)
                }
            }
        )
    }
}
