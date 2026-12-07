package com.ximanuki.discordeditor.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.ui.graphics.Color

/** Nothing-inspired monochrome chrome around the editor (true black, hairlines, one red accent). */
object Chrome {
    val background = Color(0xFF0B0B0C)
    val surface = Color(0xFF141416)
    val surfaceRaised = Color(0xFF1C1C1F)
    val hairline = Color(0xFF2A2A2E)
    val text = Color(0xFFF2F2F3)
    val textMuted = Color(0xFF8E8E93)
    val textFaint = Color(0xFF5E5E64)
    val segmentTrack = Color(0xFF18181B)
    val segmentSelected = Color(0xFF3A3A3F)
    val nothingRed = Color(0xFFD71921)
    val blurple = Color(0xFF5865F2)
    val blurplePressed = Color(0xFF4752C4)
    val blurpleSoft = Color(0x335865F2)
    val warning = Color(0xFFF0B232)
    val danger = Color(0xFFF23F43)
    /** Discord danger red; white bold text on it is 5.23:1. */
    val dangerFill = Color(0xFFDA373C)
    /** Danger text/icon on near-black surfaces. */
    val dangerText = Color(0xFFFF6B6E)
    val dangerSurface = Color(0xFF1E1214)
    val dangerBorder = Color(0x59DA373C)
    val ok = Color(0xFF23A55A)
    val scrim = Color(0x99000000)
}

/** Authentic Discord message colours for the live preview. */
@Immutable
data class DiscordPalette(
    val isDark: Boolean,
    val background: Color,
    val panel: Color,
    val codeBackground: Color,
    val codeBorder: Color,
    val text: Color,
    val header: Color,
    val muted: Color,
    val link: Color,
    val quoteBar: Color,
    val chip: Color,
    val chipText: Color,
    val spoilerHidden: Color,
    val spoilerRevealed: Color,
    val inlineCode: Color,
    val username: Color,
) {
    companion object {
        val Dark = DiscordPalette(
            isDark = true,
            background = Color(0xFF313338),
            panel = Color(0xFF2B2D31),
            codeBackground = Color(0xFF2B2D31),
            codeBorder = Color(0xFF1E1F22),
            text = Color(0xFFDBDEE1),
            header = Color(0xFFF2F3F5),
            muted = Color(0xFF949BA4),
            link = Color(0xFF00A8FC),
            quoteBar = Color(0xFF4E5058),
            chip = Color(0xFF3F4147),
            chipText = Color(0xFFDBDEE1),
            spoilerHidden = Color(0xFF1E1F22),
            spoilerRevealed = Color(0x1AFFFFFF),
            inlineCode = Color(0xFF1E1F22),
            username = Color(0xFFF2F3F5),
        )
        val Light = DiscordPalette(
            isDark = false,
            background = Color(0xFFFFFFFF),
            panel = Color(0xFFF2F3F5),
            codeBackground = Color(0xFFF2F3F5),
            codeBorder = Color(0xFFE3E5E8),
            text = Color(0xFF313338),
            header = Color(0xFF060607),
            muted = Color(0xFF5C5E66),
            link = Color(0xFF006CE7),
            quoteBar = Color(0xFFC4C9CE),
            chip = Color(0xFFE3E5E8),
            chipText = Color(0xFF313338),
            spoilerHidden = Color(0xFFB5BAC1),
            spoilerRevealed = Color(0x1A000000),
            inlineCode = Color(0xFFE3E5E8),
            username = Color(0xFF060607),
        )
    }
}

private val chromeScheme = darkColorScheme(
    primary = Chrome.blurple,
    onPrimary = Color.White,
    secondary = Chrome.segmentSelected,
    background = Chrome.background,
    onBackground = Chrome.text,
    surface = Chrome.surface,
    onSurface = Chrome.text,
    surfaceVariant = Chrome.surfaceRaised,
    onSurfaceVariant = Chrome.textMuted,
    surfaceContainerHigh = Chrome.surfaceRaised,
    surfaceContainer = Chrome.surface,
    surfaceContainerLow = Chrome.surface,
    outline = Chrome.hairline,
    outlineVariant = Chrome.hairline,
    error = Chrome.danger,
    scrim = Color.Black,
)

@Composable
fun DiscordEditorTheme(content: @Composable () -> Unit) {
    MaterialTheme(colorScheme = chromeScheme, content = content)
}
