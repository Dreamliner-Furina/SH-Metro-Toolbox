package com.shmetro.toolbox.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.Storage
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.shmetro.toolbox.data.AppColorSchemeMode
import com.shmetro.toolbox.data.RelayAccentPalette
import com.shmetro.toolbox.data.RelayGridStyle
import com.shmetro.toolbox.ui.theme.LocalRelayColors
import com.shmetro.toolbox.ui.theme.RelayCard
import com.shmetro.toolbox.ui.theme.RelayHatchedProgressBar
import com.shmetro.toolbox.ui.theme.RelayIndicatorSquare
import com.shmetro.toolbox.ui.theme.RelayKeycapButton
import com.shmetro.toolbox.ui.theme.RelayMosaicBackground
import com.shmetro.toolbox.ui.theme.RelaySectionHeader
import com.shmetro.toolbox.ui.theme.RelaySegmentedRow
import com.shmetro.toolbox.ui.theme.RelayText
import com.shmetro.toolbox.ui.theme.RelayTopHeaderBar
import com.shmetro.toolbox.ui.theme.paletteColors
import com.shmetro.toolbox.viewmodel.ToolboxViewModel

@Composable
fun SettingsScreen(
    viewModel: ToolboxViewModel,
    onOpenBackup: () -> Unit,
    onOpenPolicy: () -> Unit,
    onClose: () -> Unit
) {
    val state by viewModel.state.collectAsState()
    val prefs = state.preferences
    val colors = LocalRelayColors.current

    Column(modifier = Modifier.fillMaxSize()) {
        RelayTopHeaderBar(title = "外观与设置") {
            RelayKeycapButton("完成", onClick = onClose)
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
                verticalArrangement = Arrangement.spacedBy(18.dp)
            ) {
            // 1. Live Domino-67 Relay Console Plaque Preview
            RelayCard {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                        RelayIndicatorSquare(isLit = true, color = colors.lampColor, size = 8.dp)
                        RelayText("上海地铁继电调度台风格", fontSize = 17.sp, fontWeight = FontWeight.Bold)
                    }
                    val codeShape = RoundedCornerShape(3.dp)
                    Box(
                        modifier = Modifier
                            .clip(codeShape)
                            .background(colors.primaryContainer)
                            .border(0.9.dp, colors.panelFrame.copy(alpha = 0.65f), codeShape)
                            .padding(horizontal = 7.dp, vertical = 3.dp)
                    ) {
                        RelayText(prefs.relayPalette.codeLabel, color = colors.onPrimaryContainer, fontSize = 11.sp, fontWeight = FontWeight.Bold)
                    }
                }

                Spacer(modifier = Modifier.height(12.dp))

                // Miniature Domino-67 panel plaque
                val previewShape = RoundedCornerShape(3.dp)
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(previewShape)
                        .border(1.1.dp, colors.panelFrame, previewShape)
                ) {
                    RelayMosaicBackground(modifier = Modifier.matchParentSize(), tileSize = 22.dp)
                    Column(
                        modifier = Modifier.fillMaxWidth().padding(10.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(10.dp)
                        ) {
                            Column(
                                modifier = Modifier.width(48.dp),
                                horizontalAlignment = Alignment.CenterHorizontally,
                                verticalArrangement = Arrangement.spacedBy(3.dp)
                            ) {
                                RelayText("屏蔽门", color = colors.supportingText, fontSize = 10.sp)
                                RelayIndicatorSquare(isLit = false, color = colors.lampColor, size = 8.dp)
                            }
                            Column(
                                modifier = Modifier
                                    .weight(1f)
                                    .clip(RoundedCornerShape(2.dp))
                                    .background(colors.card)
                                    .border(1.35.dp, colors.panelFrame, RoundedCornerShape(2.dp))
                                    .padding(vertical = 7.dp),
                                horizontalAlignment = Alignment.CenterHorizontally,
                                verticalArrangement = Arrangement.spacedBy(2.dp)
                            ) {
                                RelayText("申通工具箱", fontSize = 15.sp, fontWeight = FontWeight.Bold)
                                RelayText("N12-1204G · 11Z1", color = colors.supportingText, fontSize = 10.5.sp)
                            }
                            Column(
                                modifier = Modifier.width(48.dp),
                                horizontalAlignment = Alignment.CenterHorizontally,
                                verticalArrangement = Arrangement.spacedBy(3.dp)
                            ) {
                                RelayText("开通", color = colors.supportingText, fontSize = 10.sp)
                                RelayIndicatorSquare(isLit = true, color = colors.lampColor, size = 8.dp)
                            }
                        }

                        RelayHatchedProgressBar(progress = 0.65, fillColor = colors.lampColor)
                    }
                }

                Spacer(modifier = Modifier.height(10.dp))
                RelayText(
                    "中文字形：控制盘体二代工业修订八版（Panel12RelayIndustrialR8）· 英文与编号：开源 D-DIN（DIN 1451）",
                    color = colors.supportingText,
                    fontSize = 11.sp
                )
            }

            // 2. 6 Signal Accent Palettes (2 rows x 3 columns)
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                RelaySectionHeader(title = "面板信号配色")
                RelayCard(contentPadding = 12.dp) {
                    val palettes = RelayAccentPalette.entries
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        palettes.chunked(3).forEach { rowItems ->
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                rowItems.forEach { pal ->
                                    val selected = prefs.relayPalette == pal
                                    val pColors = pal.paletteColors(colors.isDark)
                                    val shape = RoundedCornerShape(3.dp)
                                    Column(
                                        modifier = Modifier
                                            .weight(1f)
                                            .clip(shape)
                                            .background(if (selected) pColors.primaryContainer else colors.surfaceContainer)
                                            .border(if (selected) 1.5.dp else 0.9.dp, if (selected) colors.panelFrame else colors.outlineVariant, shape)
                                            .clickable { viewModel.setPalette(pal) }
                                            .padding(vertical = 9.dp, horizontal = 6.dp),
                                        horizontalAlignment = Alignment.CenterHorizontally,
                                        verticalArrangement = Arrangement.spacedBy(6.dp)
                                    ) {
                                        Row(
                                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                                            verticalAlignment = Alignment.CenterVertically
                                        ) {
                                            RelayIndicatorSquare(isLit = selected, color = pColors.lamp, size = 7.dp)
                                            Box(
                                                modifier = Modifier
                                                    .size(width = 20.dp, height = 11.dp)
                                                    .clip(RoundedCornerShape(1.5.dp))
                                                    .background(pColors.primary)
                                                    .border(0.9.dp, colors.panelFrame, RoundedCornerShape(1.5.dp))
                                            )
                                        }
                                        RelayText(
                                            pal.title,
                                            fontSize = 12.sp,
                                            fontWeight = if (selected) FontWeight.Bold else FontWeight.Normal,
                                            maxLines = 1
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // 3. Grid Density
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                RelaySectionHeader(title = "方格底纹浓度")
                RelaySegmentedRow(
                    items = RelayGridStyle.entries,
                    selected = prefs.gridStyle,
                    labelOf = { it.title },
                    onSelect = { viewModel.setGridStyle(it) }
                )
            }

            // 4. Appearance Mode
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                RelaySectionHeader(title = "外观模式")
                RelaySegmentedRow(
                    items = AppColorSchemeMode.entries,
                    selected = prefs.colorScheme,
                    labelOf = { it.title },
                    onSelect = { viewModel.setColorScheme(it) }
                )
            }

            // 5. Data & Policy
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                RelaySectionHeader(title = "数据与规则")
                RelayCard(contentPadding = 0.dp) {
                    SettingsNavRow(
                        icon = Icons.Filled.Storage,
                        title = "本机备份与跨设备同步",
                        subtitle = "单文件导出申通工具箱备份.json，与 iOS/macOS 互通",
                        onClick = onOpenBackup
                    )
                    Box(modifier = Modifier.fillMaxWidth().height(0.85.dp).background(colors.outlineVariant))
                    SettingsNavRow(
                        icon = Icons.Filled.Info,
                        title = "2026 官方票价与次卡规则",
                        subtitle = "阶梯票价、4 档次卡、满 90 元 9 折与公交换乘",
                        onClick = onOpenPolicy
                    )
                }
            }

            // 6. Industrial Version Nameplate
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(top = 2.dp),
                horizontalArrangement = Arrangement.Center,
                verticalAlignment = Alignment.CenterVertically
            ) {
                RelayText(
                    text = "申通工具箱 v1.0.0 · 24 线全路网 · 57 款在役车型 · 100% 离线",
                    color = colors.supportingText,
                    fontSize = 11.sp
                )
            }

            Spacer(modifier = Modifier.height(16.dp))
            }
        }
    }
}

@Composable
private fun SettingsNavRow(
    icon: ImageVector,
    title: String,
    subtitle: String,
    onClick: () -> Unit
) {
    val colors = LocalRelayColors.current
    val shape = RoundedCornerShape(3.dp)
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
                .clip(shape)
                .background(colors.surfaceContainer)
                .border(1.dp, colors.panelFrame.copy(alpha = 0.75f), shape),
            contentAlignment = Alignment.Center
        ) {
            Icon(icon, contentDescription = null, tint = colors.onSurface, modifier = Modifier.size(16.dp))
        }
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            RelayText(title, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
            RelayText(subtitle, color = colors.supportingText, fontSize = 11.5.sp)
        }
        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, contentDescription = null, tint = colors.supportingText, modifier = Modifier.size(18.dp))
    }
}
