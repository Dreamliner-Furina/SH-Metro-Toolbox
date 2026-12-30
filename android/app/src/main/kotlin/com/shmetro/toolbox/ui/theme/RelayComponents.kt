package com.shmetro.toolbox.ui.theme

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.ConfirmationNumber
import androidx.compose.material.icons.filled.CurrencyYen
import androidx.compose.material.icons.filled.DirectionsTransit
import androidx.compose.material.icons.filled.Map
import androidx.compose.material.icons.outlined.ConfirmationNumber
import androidx.compose.material.icons.outlined.CurrencyYen
import androidx.compose.material.icons.outlined.DirectionsTransit
import androidx.compose.material.icons.outlined.Map
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.shmetro.toolbox.data.RelayGridStyle
import kotlin.math.ceil
import kotlin.math.max

/**
 * Tactile mechanical keycap press detent (Cult UI / Motion Primitives inspired) with
 * crisp Android relay haptic click. Executes purely on GPU via `graphicsLayer`.
 */
fun Modifier.relayClickable(
    enabled: Boolean = true,
    pressedScale: Float = 0.968f,
    hapticTick: Boolean = true,
    onClick: () -> Unit
): Modifier = composed {
    val interactionSource = remember { MutableInteractionSource() }
    val haptics = rememberRelayHaptics()
    val pressed by interactionSource.collectIsPressedAsState()
    val scale by animateFloatAsState(
        targetValue = if (pressed && enabled) pressedScale else 1f,
        animationSpec = spring(dampingRatio = 0.72f, stiffness = 700f),
        label = "relayPressScale"
    )
    val alpha by animateFloatAsState(
        targetValue = if (pressed && enabled) 0.85f else 1f,
        animationSpec = tween(durationMillis = 80),
        label = "relayPressAlpha"
    )
    this
        .graphicsLayer {
            scaleX = scale
            scaleY = scale
            this.alpha = alpha
        }
        .clickable(
            interactionSource = interactionSource,
            indication = null,
            enabled = enabled,
            onClick = {
                if (hapticTick) haptics.lightTap()
                onClick()
            }
        )
}

/**
 * Centered max-width container matching iOS 680pt layout for crisp tablet & landscape presentation.
 */
@Composable
fun RelayCenteredColumnFrame(
    modifier: Modifier = Modifier,
    content: @Composable BoxScope.() -> Unit
) {
    Box(
        modifier = modifier.fillMaxWidth(),
        contentAlignment = Alignment.TopCenter
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .widthIn(max = 680.dp),
            content = content
        )
    }
}

/**
 * Flat 2D light-beige (or night-shift charcoal) square-grid mosaic dispatch desk background.
 */
@Composable
fun RelayMosaicBackground(
    modifier: Modifier = Modifier,
    tileSize: Dp = 36.dp
) {
    val colors = LocalRelayColors.current
    val isDark = colors.isDark
    val subtle = colors.gridStyle == RelayGridStyle.SUBTLE

    Canvas(modifier = modifier.fillMaxSize()) {
        drawRect(color = colors.canvas)
        val step = max(24f, tileSize.toPx())
        val cols = ceil(size.width / step).toInt() + 1
        val rows = ceil(size.height / step).toInt() + 1
        val seamColor = if (isDark) {
            Color(0xFF090807).copy(alpha = if (subtle) 0.36f else 0.56f)
        } else {
            Color(0xFF332E26).copy(alpha = if (subtle) 0.09f else 0.16f)
        }
        val strokePx = 0.85.dp.toPx()

        for (c in 0..cols) {
            val x = c * step
            drawLine(seamColor, Offset(x, 0f), Offset(x, size.height), strokeWidth = strokePx)
        }
        for (r in 0..rows) {
            val y = r * step
            drawLine(seamColor, Offset(0f, y), Offset(size.width, y), strokeWidth = strokePx)
        }
    }
}

/**
 * Flat square colored indicator block (solid ■ when lit, hollow □ when unlit).
 * Optional `pulse` isolates a gentle live-console breathe strictly on GPU `graphicsLayer`.
 */
@Composable
fun RelayIndicatorSquare(
    isLit: Boolean,
    color: Color,
    size: Dp = 7.dp,
    onDarkSurface: Boolean = false,
    pulse: Boolean = false
) {
    val colors = LocalRelayColors.current
    val clamped = size.coerceIn(5.dp, 9.dp)
    val unlitStroke = if (onDarkSurface) Color.White.copy(alpha = 0.5f) else colors.panelFrame.copy(alpha = 0.5f)

    val pulseAlpha = if (pulse && isLit) {
        val inf = rememberInfiniteTransition(label = "relayLampPulse")
        val anim by inf.animateFloat(
            initialValue = 1f,
            targetValue = 0.55f,
            animationSpec = infiniteRepeatable(
                animation = tween(durationMillis = 1400, easing = FastOutSlowInEasing),
                repeatMode = RepeatMode.Reverse
            ),
            label = "relayLampAlpha"
        )
        anim
    } else {
        1f
    }

    Box(
        modifier = Modifier
            .size(clamped)
            .graphicsLayer { alpha = pulseAlpha }
            .then(
                if (isLit) Modifier.background(color)
                else Modifier.border(1.dp, unlitStroke)
            )
    )
}

/**
 * Flat single-line architectural progress bar with 45° diagonal hatching and smooth spring
 * interpolation when progress or status tint updates.
 */
@Composable
fun RelayHatchedProgressBar(
    progress: Double,
    modifier: Modifier = Modifier,
    fillColor: Color? = null
) {
    val colors = LocalRelayColors.current
    val targetProgress = progress.coerceIn(0.0, 1.0).toFloat()
    val animatedProgress by animateFloatAsState(
        targetValue = targetProgress,
        animationSpec = spring(dampingRatio = 0.84f, stiffness = 260f),
        label = "hatchedProgress"
    )
    val resolvedFill by animateColorAsState(
        targetValue = fillColor ?: colors.lampColor,
        animationSpec = tween(durationMillis = 220),
        label = "hatchedFillColor"
    )

    Canvas(
        modifier = modifier
            .fillMaxWidth()
            .height(10.dp)
    ) {
        val inset = 0.5.dp.toPx()
        val rectTopLeft = Offset(inset, inset)
        val rectSize = Size(size.width - inset * 2f, size.height - inset * 2f)

        drawRect(color = colors.card, topLeft = rectTopLeft, size = rectSize)

        if (animatedProgress > 0.0001f) {
            val rawW = rectSize.width * animatedProgress
            val minW = 10.dp.toPx()
            val fillW = if (animatedProgress >= 0.999f) {
                rectSize.width
            } else {
                rawW.coerceAtLeast(minW).coerceAtMost(rectSize.width)
            }
            val fillRight = rectTopLeft.x + fillW

            drawRect(
                color = resolvedFill.copy(alpha = 0.15f),
                topLeft = rectTopLeft,
                size = Size(fillW, rectSize.height)
            )

            clipRect(
                left = rectTopLeft.x,
                top = rectTopLeft.y,
                right = fillRight,
                bottom = rectTopLeft.y + rectSize.height
            ) {
                val spacing = 5.dp.toPx()
                val h = rectSize.height
                val hatchStroke = 1.25.dp.toPx()
                var x = rectTopLeft.x - h
                while (x <= fillRight + h) {
                    drawLine(
                        color = resolvedFill,
                        start = Offset(x, rectTopLeft.y + h),
                        end = Offset(x + h, rectTopLeft.y),
                        strokeWidth = hatchStroke
                    )
                    x += spacing
                }
            }

            if (animatedProgress < 0.999f) {
                drawLine(
                    color = resolvedFill,
                    start = Offset(fillRight, rectTopLeft.y),
                    end = Offset(fillRight, rectTopLeft.y + rectSize.height),
                    strokeWidth = 1.2.dp.toPx()
                )
            }
        }

        drawRect(
            color = colors.panelFrame,
            topLeft = rectTopLeft,
            size = rectSize,
            style = Stroke(width = 1.05.dp.toPx())
        )
    }
}

@Composable
fun RelayCard(
    modifier: Modifier = Modifier,
    cornerRadius: Dp = 4.dp,
    contentPadding: Dp = 16.dp,
    content: @Composable ColumnScope.() -> Unit
) {
    val colors = LocalRelayColors.current
    val shape = RoundedCornerShape(cornerRadius.coerceAtMost(4.dp))
    Column(
        modifier = modifier
            .fillMaxWidth()
            .clip(shape)
            .background(colors.card)
            .border(1.15.dp, colors.panelFrame, shape)
            .padding(contentPadding),
        content = content
    )
}

@Composable
fun RelayInnerBox(
    modifier: Modifier = Modifier,
    cornerRadius: Dp = 3.dp,
    content: @Composable BoxScope.() -> Unit
) {
    val colors = LocalRelayColors.current
    val shape = RoundedCornerShape(cornerRadius.coerceAtMost(3.dp))
    Box(
        modifier = modifier
            .clip(shape)
            .background(colors.surfaceContainer)
            .border(0.9.dp, colors.outlineVariant, shape),
        content = content
    )
}

@Composable
fun RelayPrimaryButton(
    title: String,
    icon: ImageVector? = null,
    modifier: Modifier = Modifier,
    height: Dp = 44.dp,
    enabled: Boolean = true,
    onClick: () -> Unit
) {
    val colors = LocalRelayColors.current
    val shape = RoundedCornerShape(2.5.dp)
    Box(
        modifier = modifier
            .fillMaxWidth()
            .height(height)
            .relayClickable(enabled = enabled, pressedScale = 0.975f, onClick = onClick)
            .clip(shape)
            .background(colors.primary.copy(alpha = if (enabled) 1f else 0.45f))
            .border(1.2.dp, colors.panelFrame, shape),
        contentAlignment = Alignment.Center
    ) {
        Row(
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            RelayIndicatorSquare(isLit = enabled, color = colors.lampColor, size = 7.dp, onDarkSurface = true)
            if (icon != null) {
                Icon(
                    imageVector = icon,
                    contentDescription = null,
                    tint = colors.onPrimary,
                    modifier = Modifier.size(16.dp)
                )
            }
            RelayText(
                text = title,
                color = colors.onPrimary,
                fontSize = 14.sp,
                fontWeight = FontWeight.Bold
            )
        }
    }
}

@Composable
fun RelayKeycapButton(
    title: String,
    modifier: Modifier = Modifier,
    icon: ImageVector? = null,
    textColor: Color = Color.Unspecified,
    onClick: () -> Unit
) {
    val colors = LocalRelayColors.current
    val shape = RoundedCornerShape(2.5.dp)
    val resolvedText = if (textColor == Color.Unspecified) colors.onSurface else textColor
    Row(
        modifier = modifier
            .height(30.dp)
            .relayClickable(pressedScale = 0.96f, onClick = onClick)
            .clip(shape)
            .background(colors.card)
            .border(1.05.dp, colors.panelFrame.copy(alpha = 0.85f), shape)
            .padding(horizontal = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(4.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        if (icon != null) {
            Icon(icon, contentDescription = null, tint = resolvedText, modifier = Modifier.size(13.dp))
        }
        RelayText(
            text = title,
            color = resolvedText,
            fontSize = 12.sp,
            fontWeight = FontWeight.SemiBold,
            maxLines = 1
        )
    }
}

@Composable
fun RelaySquareIconButton(
    icon: ImageVector,
    contentDescription: String,
    modifier: Modifier = Modifier,
    size: Dp = 35.dp,
    enabled: Boolean = true,
    iconRotationDegrees: Float = 0f,
    onClick: () -> Unit
) {
    val colors = LocalRelayColors.current
    val shape = RoundedCornerShape(2.5.dp)
    val animatedRot by animateFloatAsState(
        targetValue = iconRotationDegrees,
        animationSpec = spring(dampingRatio = 0.72f, stiffness = 420f),
        label = "squareBtnRot"
    )
    Box(
        modifier = modifier
            .size(size)
            .relayClickable(enabled = enabled, pressedScale = 0.94f, onClick = onClick)
            .clip(shape)
            .background(colors.card)
            .border(1.05.dp, colors.panelFrame.copy(alpha = if (enabled) 1f else 0.35f), shape),
        contentAlignment = Alignment.Center
    ) {
        Icon(
            imageVector = icon,
            contentDescription = contentDescription,
            tint = if (enabled) colors.onSurface else colors.supportingText.copy(alpha = 0.45f),
            modifier = Modifier
                .size(if (size >= 34.dp) 17.dp else 14.dp)
                .graphicsLayer { rotationZ = animatedRot }
        )
    }
}

@Composable
fun RelayMetricTile(
    title: String,
    value: String,
    subtitle: String,
    tint: Color,
    modifier: Modifier = Modifier,
    rollingDigits: Boolean = true,
    onClick: (() -> Unit)? = null
) {
    val colors = LocalRelayColors.current
    val shape = RoundedCornerShape(3.dp)
    Column(
        modifier = modifier
            .fillMaxWidth()
            .then(if (onClick != null) Modifier.relayClickable(pressedScale = 0.975f, onClick = onClick) else Modifier)
            .clip(shape)
            .background(colors.surfaceContainer)
            .border(1.dp, colors.panelFrame.copy(alpha = 0.72f), shape)
            .padding(horizontal = 10.dp, vertical = 9.dp),
        verticalArrangement = Arrangement.spacedBy(3.dp)
    ) {
        Row(
            horizontalArrangement = Arrangement.spacedBy(5.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Box(modifier = Modifier.size(6.dp).background(tint))
            RelayText(
                text = title,
                color = colors.supportingText,
                fontSize = 11.sp,
                fontWeight = FontWeight.Medium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
        if (rollingDigits && value.length <= 16) {
            RelayRollingText(
                text = value,
                color = colors.metricValueColor,
                fontSize = 18.sp,
                fontWeight = FontWeight.Bold
            )
        } else {
            RelayText(
                text = value,
                color = colors.metricValueColor,
                fontSize = 18.sp,
                fontWeight = FontWeight.Bold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
        RelayText(
            text = subtitle,
            color = colors.supportingText,
            fontSize = 11.sp,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
    }
}

@Composable
fun RelaySectionHeader(
    title: String,
    trailing: (@Composable () -> Unit)? = null
) {
    val colors = LocalRelayColors.current
    Row(
        modifier = Modifier.fillMaxWidth().padding(horizontal = 2.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween
    ) {
        Row(
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Box(modifier = Modifier.size(6.dp).background(colors.panelFrame))
            RelayText(
                text = title,
                color = colors.onSurface,
                fontSize = 13.sp,
                fontWeight = FontWeight.Bold
            )
        }
        trailing?.invoke()
    }
}

@Composable
fun RelayLineBadge(
    label: String,
    colorArgb: Long,
    darkText: Boolean,
    modifier: Modifier = Modifier
) {
    val shape = RoundedCornerShape(2.5.dp)
    Box(
        modifier = modifier
            .clip(shape)
            .background(Color(colorArgb))
            .padding(horizontal = 6.dp, vertical = 2.dp),
        contentAlignment = Alignment.Center
    ) {
        RelayText(
            text = label,
            color = if (darkText) Color(0xFF1A1916) else Color.White,
            fontSize = 11.sp,
            fontWeight = FontWeight.Bold,
            maxLines = 1
        )
    }
}

/**
 * Spring-sliding segmented control inspired by Motion Primitives `AnimatedBackground`
 * and Animate UI `Sliding Tabs`: active plate glides across slots with interruptible spring physics.
 */
@Composable
fun <T> RelaySegmentedRow(
    items: List<T>,
    selected: T,
    labelOf: (T) -> String,
    onSelect: (T) -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = LocalRelayColors.current
    val haptics = rememberRelayHaptics()
    val outerShape = RoundedCornerShape(3.dp)
    val innerShape = RoundedCornerShape(2.5.dp)
    val selectedIdx = items.indexOf(selected).coerceAtLeast(0)

    BoxWithConstraints(
        modifier = modifier
            .fillMaxWidth()
            .clip(outerShape)
            .background(colors.card)
            .border(1.1.dp, colors.panelFrame, outerShape)
            .padding(4.dp)
    ) {
        val count = max(1, items.size)
        val slotWidth = maxWidth / count
        val indicatorOffset by animateDpAsState(
            targetValue = slotWidth * selectedIdx,
            animationSpec = spring(dampingRatio = 0.82f, stiffness = 480f),
            label = "segmentedSlideOffset"
        )

        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(IntrinsicSize.Min)
        ) {
            // Sliding spring active plate
            Box(
                modifier = Modifier
                    .offset(x = indicatorOffset)
                    .width(slotWidth)
                    .fillMaxHeight()
                    .clip(innerShape)
                    .background(colors.primary)
            )

            Row(modifier = Modifier.fillMaxWidth()) {
                for (item in items) {
                    val active = item == selected
                    val textColor by animateColorAsState(
                        targetValue = if (active) colors.onPrimary else colors.onSurface,
                        animationSpec = tween(durationMillis = 160),
                        label = "segmentedTextColor"
                    )
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .clickable(
                                interactionSource = remember { MutableInteractionSource() },
                                indication = null
                            ) {
                                if (!active) {
                                    haptics.selection()
                                    onSelect(item)
                                }
                            }
                            .padding(vertical = 8.dp, horizontal = 6.dp),
                        contentAlignment = Alignment.Center
                    ) {
                        RelayText(
                            text = labelOf(item),
                            color = textColor,
                            fontSize = 13.sp,
                            fontWeight = if (active) FontWeight.Bold else FontWeight.Normal,
                            maxLines = 1
                        )
                    }
                }
            }
        }
    }
}

@Composable
fun RelayTopHeaderBar(
    title: String,
    showBack: Boolean = false,
    onBack: (() -> Unit)? = null,
    trailing: @Composable RowScope.() -> Unit = {}
) {
    val colors = LocalRelayColors.current
    Box(modifier = Modifier.fillMaxWidth()) {
        RelayMosaicBackground(modifier = Modifier.matchParentSize())
        Column(modifier = Modifier.fillMaxWidth().statusBarsPadding()) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(if (showBack) 50.dp else 54.dp)
                    .padding(horizontal = 16.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                if (showBack && onBack != null) {
                    RelaySquareIconButton(
                        icon = Icons.AutoMirrored.Filled.ArrowBack,
                        contentDescription = "返回",
                        size = 34.dp,
                        onClick = onBack
                    )
                } else {
                    RelayIndicatorSquare(isLit = true, color = colors.lampColor, size = 8.dp, pulse = true)
                }

                RelayText(
                    text = title,
                    color = colors.onSurface,
                    fontSize = if (showBack) 18.sp else 22.sp,
                    fontWeight = FontWeight.Bold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f)
                )

                Row(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    content = trailing
                )
            }
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(1.5.dp)
                    .background(colors.panelFrame)
            )
        }
    }
}

@Composable
fun RelayToastBanner(message: String, modifier: Modifier = Modifier) {
    val colors = LocalRelayColors.current
    val shape = RoundedCornerShape(2.5.dp)
    Surface(
        modifier = modifier,
        shape = shape,
        color = colors.primary,
        border = BorderStroke(1.1.dp, colors.panelFrame),
        shadowElevation = 0.dp
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 14.dp, vertical = 9.dp),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Icon(
                imageVector = Icons.Filled.CheckCircle,
                contentDescription = null,
                tint = colors.onPrimary,
                modifier = Modifier.size(15.dp)
            )
            RelayText(
                text = message,
                color = colors.onPrimary,
                fontSize = 13.sp,
                fontWeight = FontWeight.SemiBold
            )
        }
    }
}

// MARK: - Flush Bottom Navigation Bar with Spring-Sliding Top Selection Rail (Zero Bottom Gap)

enum class MetroTab(
    val title: String,
    val selectedIcon: ImageVector,
    val unselectedIcon: ImageVector
) {
    PASS_HOME("首页", Icons.Filled.ConfirmationNumber, Icons.Outlined.ConfirmationNumber),
    FARE_CALCULATOR("票价", Icons.Filled.CurrencyYen, Icons.Outlined.CurrencyYen),
    METRO_MAP("线路图", Icons.Filled.Map, Icons.Outlined.Map),
    FLEET("车辆", Icons.Filled.DirectionsTransit, Icons.Outlined.DirectionsTransit)
}

@Composable
fun RelayBottomNavBar(
    selected: MetroTab,
    onSelect: (MetroTab) -> Unit
) {
    val colors = LocalRelayColors.current
    val haptics = rememberRelayHaptics()
    val tabs = MetroTab.entries
    val selectedIdx = tabs.indexOf(selected).coerceAtLeast(0)

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(colors.navigationBarSurface)
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(1.5.dp)
                .background(colors.panelFrame)
        )
        BoxWithConstraints(modifier = Modifier.fillMaxWidth()) {
            val slotWidth = maxWidth / tabs.size
            val railOffset by animateDpAsState(
                targetValue = slotWidth * selectedIdx,
                animationSpec = spring(dampingRatio = 0.82f, stiffness = 460f),
                label = "bottomBarRailOffset"
            )

            Box(modifier = Modifier.fillMaxWidth().height(IntrinsicSize.Min)) {
                Row(modifier = Modifier.fillMaxWidth().height(IntrinsicSize.Min)) {
                    tabs.forEachIndexed { idx, tab ->
                        val active = tab == selected
                        val bgColor by animateColorAsState(
                            targetValue = if (active) colors.card else colors.navigationBarSurface,
                            animationSpec = tween(durationMillis = 160),
                            label = "tabBg_$idx"
                        )
                        val contentColor by animateColorAsState(
                            targetValue = if (active) colors.onSurface else colors.supportingText,
                            animationSpec = tween(durationMillis = 160),
                            label = "tabContent_$idx"
                        )
                        val iconScale by animateFloatAsState(
                            targetValue = if (active) 1.06f else 1f,
                            animationSpec = spring(dampingRatio = 0.72f, stiffness = 500f),
                            label = "tabIconScale_$idx"
                        )

                        if (idx > 0) {
                            Box(
                                modifier = Modifier
                                    .width(0.85.dp)
                                    .fillMaxHeight()
                                    .background(colors.outlineVariant)
                            )
                        }
                        Column(
                            modifier = Modifier
                                .weight(1f)
                                .background(bgColor)
                                .clickable(
                                    interactionSource = remember { MutableInteractionSource() },
                                    indication = null
                                ) {
                                    if (!active) {
                                        haptics.selection()
                                        onSelect(tab)
                                    } else {
                                        haptics.lightTap()
                                    }
                                }
                                .navigationBarsPadding(),
                            horizontalAlignment = Alignment.CenterHorizontally
                        ) {
                            Spacer(modifier = Modifier.height(9.5.dp))
                            Icon(
                                imageVector = if (active) tab.selectedIcon else tab.unselectedIcon,
                                contentDescription = tab.title,
                                tint = contentColor,
                                modifier = Modifier
                                    .size(19.dp)
                                    .graphicsLayer {
                                        scaleX = iconScale
                                        scaleY = iconScale
                                    }
                            )
                            Spacer(modifier = Modifier.height(3.dp))
                            Row(
                                horizontalArrangement = Arrangement.spacedBy(4.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                if (active) {
                                    Box(modifier = Modifier.size(5.dp).background(colors.lampColor))
                                }
                                RelayText(
                                    text = tab.title,
                                    color = contentColor,
                                    fontSize = 11.5.sp,
                                    fontWeight = if (active) FontWeight.Bold else FontWeight.Normal,
                                    maxLines = 1
                                )
                            }
                            Spacer(modifier = Modifier.height(8.dp))
                        }
                    }
                }

                // Spring-sliding top selection rail pinned cleanly to the top edge of the active slot
                Box(
                    modifier = Modifier
                        .align(Alignment.TopStart)
                        .offset(x = railOffset)
                        .width(slotWidth)
                        .height(2.5.dp)
                        .background(colors.primary)
                )
            }
        }
    }
}
