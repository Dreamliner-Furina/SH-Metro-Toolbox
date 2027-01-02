package com.shmetro.toolbox.ui.theme

import android.util.LruCache
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Row
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.sp
import com.shmetro.toolbox.R
import com.shmetro.toolbox.data.AppColorSchemeMode
import com.shmetro.toolbox.data.AppPreferences
import com.shmetro.toolbox.data.RelayAccentPalette
import com.shmetro.toolbox.data.RelayGridStyle

// MARK: - Fonts (Panel12RelayIndustrialR8 Chinese + Open-Source German DIN 1451 D-DIN Latin/Digits)

val RelayChineseFontFamily = FontFamily(
    Font(R.font.panel12_relay_industrial_r8, FontWeight.Normal),
    Font(R.font.panel12_relay_industrial_r8, FontWeight.Medium),
    Font(R.font.panel12_relay_industrial_r8, FontWeight.SemiBold),
    Font(R.font.panel12_relay_industrial_r8, FontWeight.Bold)
)

val DinFontFamily = FontFamily(
    Font(R.font.d_din, FontWeight.Normal),
    Font(R.font.d_din, FontWeight.Medium),
    Font(R.font.d_din_bold, FontWeight.SemiBold),
    Font(R.font.d_din_bold, FontWeight.Bold)
)

private fun isDinGlyph(ch: Char): Boolean {
    return (ch in '0'..'9') ||
        (ch in 'A'..'Z') ||
        (ch in 'a'..'z') ||
        ch == '-' || ch == '.' || ch == ':' || ch == '/' ||
        ch == '%' || ch == '+' || ch == ',' || ch == '#' || ch == '_'
}

private val relayStringCache = LruCache<String, AnnotatedString>(512)

/**
 * Mirrors iOS CoreText cascade (`D-DIN` / `D-DIN-Bold` for Latin & numerals cascading to
 * `Panel12RelayIndustrialR8-Regular` for CJK, ¥, arrows, and symbols) with bounded LRU caching
 * to eliminate span allocations during 120Hz scrolling.
 */
fun buildRelayAnnotatedString(text: String, boldLatin: Boolean = false): AnnotatedString {
    if (text.isEmpty()) return AnnotatedString("")
    val cacheKey = if (boldLatin) "B:$text" else "R:$text"
    relayStringCache.get(cacheKey)?.let { return it }

    val built = buildAnnotatedString {
        var i = 0
        while (i < text.length) {
            val din = isDinGlyph(text[i])
            var j = i + 1
            while (j < text.length && isDinGlyph(text[j]) == din) j++
            val run = text.substring(i, j)
            if (din) {
                pushStyle(
                    SpanStyle(
                        fontFamily = DinFontFamily,
                        fontWeight = if (boldLatin) FontWeight.Bold else FontWeight.Normal
                    )
                )
                append(run)
                pop()
            } else {
                pushStyle(SpanStyle(fontFamily = RelayChineseFontFamily, fontWeight = FontWeight.Normal))
                append(run)
                pop()
            }
            i = j
        }
    }
    relayStringCache.put(cacheKey, built)
    return built
}

@Composable
fun RelayText(
    text: String,
    modifier: Modifier = Modifier,
    color: Color = Color.Unspecified,
    fontSize: TextUnit = 14.sp,
    fontWeight: FontWeight = FontWeight.Normal,
    textAlign: TextAlign? = null,
    maxLines: Int = Int.MAX_VALUE,
    overflow: TextOverflow = TextOverflow.Clip,
    lineHeight: TextUnit = TextUnit.Unspecified
) {
    val boldLatin = fontWeight >= FontWeight.SemiBold
    val resolvedColor = if (color == Color.Unspecified) LocalContentColor.current else color
    val annotated = remember(text, boldLatin) { buildRelayAnnotatedString(text, boldLatin = boldLatin) }
    Text(
        text = annotated,
        modifier = modifier,
        color = resolvedColor,
        fontSize = fontSize,
        fontWeight = fontWeight,
        textAlign = textAlign,
        maxLines = maxLines,
        overflow = overflow,
        lineHeight = lineHeight,
        style = TextStyle(fontFamily = RelayChineseFontFamily)
    )
}

/**
 * Odometer-style vertical rolling numeric display inspired by Motion Primitives `SlidingNumber`
 * and React Bits `CountUp`: animates digit changes with interruptible spring slide while keeping
 * static text & symbols rock-steady.
 */
@Composable
fun RelayRollingText(
    text: String,
    modifier: Modifier = Modifier,
    color: Color = Color.Unspecified,
    fontSize: TextUnit = 18.sp,
    fontWeight: FontWeight = FontWeight.Bold
) {
    val resolvedColor = if (color == Color.Unspecified) LocalContentColor.current else color
    val boldLatin = fontWeight >= FontWeight.SemiBold
    Row(modifier = modifier, verticalAlignment = Alignment.CenterVertically) {
        text.forEachIndexed { idx, ch ->
            if (ch.isDigit()) {
                AnimatedContent(
                    targetState = ch,
                    transitionSpec = {
                        val up = targetState >= initialState
                        (slideInVertically(
                            animationSpec = spring(
                                dampingRatio = 0.82f,
                                stiffness = Spring.StiffnessMediumLow
                            )
                        ) { h -> if (up) h / 2 else -h / 2 } + fadeIn()) togetherWith
                            (slideOutVertically(
                                animationSpec = spring(
                                    dampingRatio = 0.86f,
                                    stiffness = Spring.StiffnessMedium
                                )
                            ) { h -> if (up) -h / 2 else h / 2 } + fadeOut()) using
                            SizeTransform(clip = true)
                    },
                    label = "digit_$idx"
                ) { digit ->
                    Text(
                        text = digit.toString(),
                        color = resolvedColor,
                        fontSize = fontSize,
                        fontWeight = if (boldLatin) FontWeight.Bold else FontWeight.Normal,
                        maxLines = 1,
                        style = TextStyle(fontFamily = DinFontFamily)
                    )
                }
            } else {
                val annotated = remember(ch, boldLatin) {
                    buildRelayAnnotatedString(ch.toString(), boldLatin = boldLatin)
                }
                Text(
                    text = annotated,
                    color = resolvedColor,
                    fontSize = fontSize,
                    fontWeight = fontWeight,
                    maxLines = 1,
                    style = TextStyle(fontFamily = RelayChineseFontFamily)
                )
            }
        }
    }
}

// MARK: - Unified Shanghai Metro Relay Dispatch Console Theme

@Immutable
data class RelayColors(
    val isDark: Boolean,
    val palette: RelayAccentPalette,
    val gridStyle: RelayGridStyle,
    val canvas: Color,
    val card: Color,
    val surfaceContainer: Color,
    val surfaceContainerHigh: Color,
    val navigationBarSurface: Color,
    val primary: Color,
    val onPrimary: Color,
    val primaryContainer: Color,
    val onPrimaryContainer: Color,
    val onSurface: Color,
    val supportingText: Color,
    val panelFrame: Color,
    val trackRail: Color,
    val outlineVariant: Color,
    val lampColor: Color,
    val signalGreen: Color,
    val signalAmber: Color,
    val signalRed: Color,
    val signalBlue: Color,
    val signalTeal: Color
) {
    val metricValueColor: Color
        get() = if (palette == RelayAccentPalette.RELAY_BLACK) onSurface else primary
}

fun RelayAccentPalette.paletteColors(isDark: Boolean): QuadPalette {
    return when (this) {
        RelayAccentPalette.RELAY_BLACK -> if (!isDark) {
            QuadPalette(Color(0xFF1E1D1A), Color(0xFFF5F1E6), Color(0xFFDFD9C9), Color(0xFF1B1A17), Color(0xFF26A85E))
        } else {
            QuadPalette(Color(0xFFE6DFCF), Color(0xFF1A1916), Color(0xFF36332C), Color(0xFFEFEAE0), Color(0xFF4CD084))
        }
        RelayAccentPalette.SIGNAL_RED -> if (!isDark) {
            QuadPalette(Color(0xFFC2242B), Color(0xFFF9F6EE), Color(0xFFF2DBDA), Color(0xFF7A161B), Color(0xFFE0313A))
        } else {
            QuadPalette(Color(0xFFEA646A), Color(0xFF171613), Color(0xFF3E2122), Color(0xFFF6BFC2), Color(0xFFF2686E))
        }
        RelayAccentPalette.SIGNAL_GREEN -> if (!isDark) {
            QuadPalette(Color(0xFF1C7B47), Color(0xFFF9F6EE), Color(0xFFD8EBDD), Color(0xFF114E2B), Color(0xFF26A85E))
        } else {
            QuadPalette(Color(0xFF4BC780), Color(0xFF171613), Color(0xFF1E3527), Color(0xFFBBE8CC), Color(0xFF4CD084))
        }
        RelayAccentPalette.SIGNAL_AMBER -> if (!isDark) {
            QuadPalette(Color(0xFFBD5E15), Color(0xFFF9F6EE), Color(0xFFF2E2D0), Color(0xFF743708), Color(0xFFE2761B))
        } else {
            QuadPalette(Color(0xFFF09648), Color(0xFF171613), Color(0xFF3D2A1A), Color(0xFFF7CEA8), Color(0xFFF59F4E))
        }
        RelayAccentPalette.SIGNAL_BLUE -> if (!isDark) {
            QuadPalette(Color(0xFF1B558A), Color(0xFFF9F6EE), Color(0xFFD8E5F0), Color(0xFF103558), Color(0xFF2A78BF))
        } else {
            QuadPalette(Color(0xFF6AAAE4), Color(0xFF171613), Color(0xFF1D2F40), Color(0xFFC2DDF4), Color(0xFF6BB0EB))
        }
        RelayAccentPalette.MAGLEV_TEAL -> if (!isDark) {
            QuadPalette(Color(0xFF007482), Color(0xFFF9F6EE), Color(0xFFD4EAEB), Color(0xFF0A464F), Color(0xFF0B95A6))
        } else {
            QuadPalette(Color(0xFF4FC5D4), Color(0xFF171613), Color(0xFF183438), Color(0xFFBCE8EE), Color(0xFF52D1E0))
        }
    }
}

data class QuadPalette(
    val primary: Color,
    val onPrimary: Color,
    val primaryContainer: Color,
    val onPrimaryContainer: Color,
    val lamp: Color
)

fun buildRelayColors(preferences: AppPreferences, isDark: Boolean): RelayColors {
    val p = preferences.relayPalette.paletteColors(isDark)
    return if (!isDark) {
        RelayColors(
            isDark = false,
            palette = preferences.relayPalette,
            gridStyle = preferences.gridStyle,
            canvas = Color(0xFFEAE5D8),
            card = Color(0xFFF5F1E6),
            surfaceContainer = Color(0xFFE5DFD0),
            surfaceContainerHigh = Color(0xFFDCD5C4),
            navigationBarSurface = Color(0xFFE7E1D2),
            primary = p.primary,
            onPrimary = p.onPrimary,
            primaryContainer = p.primaryContainer,
            onPrimaryContainer = p.onPrimaryContainer,
            onSurface = Color(0xFF1D1C19),
            supportingText = Color(0xFF575248),
            panelFrame = Color(0xFF24221E),
            trackRail = Color(0xFF1B1A17),
            outlineVariant = Color(0xFFB2AA99),
            lampColor = p.lamp,
            signalGreen = Color(0xFF229954),
            signalAmber = Color(0xFFCC6B16),
            signalRed = Color(0xFFC2242B),
            signalBlue = Color(0xFF1B558A),
            signalTeal = Color(0xFF007482)
        )
    } else {
        RelayColors(
            isDark = true,
            palette = preferences.relayPalette,
            gridStyle = preferences.gridStyle,
            canvas = Color(0xFF1E1D1A),
            card = Color(0xFF272521),
            surfaceContainer = Color(0xFF1B1A17),
            surfaceContainerHigh = Color(0xFF312F29),
            navigationBarSurface = Color(0xFF21201C),
            primary = p.primary,
            onPrimary = p.onPrimary,
            primaryContainer = p.primaryContainer,
            onPrimaryContainer = p.onPrimaryContainer,
            onSurface = Color(0xFFECE7DB),
            supportingText = Color(0xFFA8A194),
            panelFrame = Color(0xFF585349),
            trackRail = Color(0xFF100F0D),
            outlineVariant = Color(0xFF3E3B34),
            lampColor = p.lamp,
            signalGreen = Color(0xFF4CD084),
            signalAmber = Color(0xFFF09648),
            signalRed = Color(0xFFEA646A),
            signalBlue = Color(0xFF6AAAE4),
            signalTeal = Color(0xFF4FC5D4)
        )
    }
}

val LocalRelayColors = staticCompositionLocalOf {
    buildRelayColors(AppPreferences(), isDark = false)
}

@Composable
fun resolveIsDark(mode: AppColorSchemeMode): Boolean = when (mode) {
    AppColorSchemeMode.LIGHT -> false
    AppColorSchemeMode.DARK -> true
    AppColorSchemeMode.SYSTEM -> isSystemInDarkTheme()
}

@Composable
fun RelayToolboxTheme(
    preferences: AppPreferences,
    content: @Composable () -> Unit
) {
    val isDark = resolveIsDark(preferences.colorScheme)
    val relay = buildRelayColors(preferences, isDark)
    val m3Scheme = if (isDark) {
        darkColorScheme(
            primary = relay.primary,
            onPrimary = relay.onPrimary,
            primaryContainer = relay.primaryContainer,
            onPrimaryContainer = relay.onPrimaryContainer,
            background = relay.canvas,
            onBackground = relay.onSurface,
            surface = relay.card,
            onSurface = relay.onSurface,
            surfaceVariant = relay.surfaceContainer,
            onSurfaceVariant = relay.supportingText,
            outline = relay.panelFrame,
            outlineVariant = relay.outlineVariant
        )
    } else {
        lightColorScheme(
            primary = relay.primary,
            onPrimary = relay.onPrimary,
            primaryContainer = relay.primaryContainer,
            onPrimaryContainer = relay.onPrimaryContainer,
            background = relay.canvas,
            onBackground = relay.onSurface,
            surface = relay.card,
            onSurface = relay.onSurface,
            surfaceVariant = relay.surfaceContainer,
            onSurfaceVariant = relay.supportingText,
            outline = relay.panelFrame,
            outlineVariant = relay.outlineVariant
        )
    }

    CompositionLocalProvider(
        LocalRelayColors provides relay,
        LocalContentColor provides relay.onSurface
    ) {
        MaterialTheme(
            colorScheme = m3Scheme,
            content = content
        )
    }
}
