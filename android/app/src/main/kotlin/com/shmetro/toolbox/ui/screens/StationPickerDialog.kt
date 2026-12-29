package com.shmetro.toolbox.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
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
import com.shmetro.toolbox.data.MetroCompactNetwork
import com.shmetro.toolbox.ui.theme.LocalRelayColors
import com.shmetro.toolbox.ui.theme.RelayChineseFontFamily
import com.shmetro.toolbox.ui.theme.RelayKeycapButton
import com.shmetro.toolbox.ui.theme.RelayLineBadge
import com.shmetro.toolbox.ui.theme.RelayMosaicBackground
import com.shmetro.toolbox.ui.theme.RelayText
import com.shmetro.toolbox.ui.theme.RelayTopHeaderBar

@Composable
fun StationPickerDialog(
    title: String,
    network: MetroCompactNetwork,
    selectedStationName: String? = null,
    onSelect: (String) -> Unit,
    onDismiss: () -> Unit
) {
    val colors = LocalRelayColors.current
    var query by remember { mutableStateOf("") }
    var selectedLineID by remember { mutableStateOf<Int?>(null) }

    val results = remember(query, selectedLineID) {
        network.searchStations(query, selectedLineID)
    }

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    ) {
        Box(modifier = Modifier.fillMaxSize()) {
            RelayMosaicBackground()
            Column(modifier = Modifier.fillMaxSize()) {
                RelayTopHeaderBar(title = title) {
                    RelayKeycapButton(title = "关闭", onClick = onDismiss)
                }

                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp, vertical = 10.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    // Search bar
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
                        Icon(Icons.Filled.Search, contentDescription = null, tint = colors.supportingText, modifier = Modifier.size(18.dp))
                        Box(modifier = Modifier.weight(1f)) {
                            if (query.isEmpty()) {
                                RelayText("搜站名/拼音/首字母（如 人民广场、rmgc）", color = colors.supportingText, fontSize = 13.sp)
                            }
                            BasicTextField(
                                value = query,
                                onValueChange = { query = it },
                                singleLine = true,
                                textStyle = TextStyle(
                                    color = colors.onSurface,
                                    fontSize = 14.sp,
                                    fontFamily = RelayChineseFontFamily
                                ),
                                cursorBrush = SolidColor(colors.primary),
                                modifier = Modifier.fillMaxWidth()
                            )
                        }
                        if (query.isNotEmpty()) {
                            Icon(
                                Icons.Filled.Close,
                                contentDescription = "清除",
                                tint = colors.supportingText,
                                modifier = Modifier
                                    .size(18.dp)
                                    .clickable { query = "" }
                            )
                        }
                    }

                    // Line filter horizontal strip
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .horizontalScroll(rememberScrollState()),
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        val allShape = RoundedCornerShape(2.5.dp)
                        val allActive = selectedLineID == null
                        Box(
                            modifier = Modifier
                                .clip(allShape)
                                .background(if (allActive) colors.primary else colors.card)
                                .border(1.dp, colors.panelFrame, allShape)
                                .clickable { selectedLineID = null }
                                .padding(horizontal = 10.dp, vertical = 6.dp)
                        ) {
                            RelayText(
                                "全部线路",
                                color = if (allActive) colors.onPrimary else colors.onSurface,
                                fontSize = 12.sp,
                                fontWeight = FontWeight.Bold
                            )
                        }

                        for (line in network.lines) {
                            val active = selectedLineID == line.id
                            val lineShape = RoundedCornerShape(2.5.dp)
                            val lineColor = Color(line.colorArgb)
                            Box(
                                modifier = Modifier
                                    .clip(lineShape)
                                    .background(if (active) lineColor else colors.card)
                                    .border(if (active) 1.5.dp else 1.dp, if (active) colors.panelFrame else colors.outlineVariant, lineShape)
                                    .clickable { selectedLineID = if (active) null else line.id }
                                    .padding(horizontal = 9.dp, vertical = 6.dp)
                            ) {
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                                ) {
                                    if (!active) {
                                        Box(modifier = Modifier.size(6.dp).background(lineColor))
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
                    }
                }

                // Station results list
                LazyColumn(
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(horizontal = 16.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    items(results, key = { it.id }) { st ->
                        val isSelected = st.name == selectedStationName
                        val rowShape = RoundedCornerShape(3.dp)
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(rowShape)
                                .background(if (isSelected) colors.primaryContainer else colors.card)
                                .border(if (isSelected) 1.4.dp else 1.dp, if (isSelected) colors.panelFrame else colors.outlineVariant, rowShape)
                                .clickable {
                                    onSelect(st.name)
                                    onDismiss()
                                }
                                .padding(horizontal = 12.dp, vertical = 10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.SpaceBetween
                        ) {
                            Column(modifier = Modifier.weight(1f)) {
                                RelayText(
                                    text = st.name,
                                    color = if (isSelected) colors.onPrimaryContainer else colors.onSurface,
                                    fontSize = 15.sp,
                                    fontWeight = FontWeight.Bold
                                )
                                RelayText(
                                    text = st.initials.uppercase(),
                                    color = colors.supportingText,
                                    fontSize = 11.sp
                                )
                            }
                            Row(
                                horizontalArrangement = Arrangement.spacedBy(4.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                st.lineIDs.forEach { lid ->
                                    network.line(lid)?.let { line ->
                                        RelayLineBadge(
                                            label = line.shortName,
                                            colorArgb = line.colorArgb,
                                            darkText = line.usesDarkForeground
                                        )
                                    }
                                }
                            }
                        }
                    }
                    item { Spacer(modifier = Modifier.height(24.dp)) }
                }
            }
        }
    }
}
