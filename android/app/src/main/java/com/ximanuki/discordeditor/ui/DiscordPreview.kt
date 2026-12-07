package com.ximanuki.discordeditor.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.Image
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
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.InlineTextContent
import androidx.compose.foundation.text.appendInlineContent
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.SnapshotStateMap
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.Placeholder
import androidx.compose.ui.text.PlaceholderVerticalAlign
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextGeometricTransform
import androidx.compose.ui.text.withLink
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ximanuki.discordeditor.core.AnsiForeground
import com.ximanuki.discordeditor.core.AvatarPreset
import com.ximanuki.discordeditor.core.PreviewProfile
import com.ximanuki.discordeditor.core.AnsiSpan
import com.ximanuki.discordeditor.core.BlockNode
import com.ximanuki.discordeditor.core.DiscordTimestampFormatter
import com.ximanuki.discordeditor.core.InlineNode
import com.ximanuki.discordeditor.core.MarkdownParser
import kotlinx.coroutines.delay
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

/** Visible Japanese italic: a geometric skew (CJK fonts have no italic face). */
val JapaneseItalic = TextGeometricTransform(skewX = -0.22f)

private class PreviewContext(
    val palette: DiscordPalette,
    val now: Instant,
    val zone: ZoneId,
    val revealed: SnapshotStateMap<String, Boolean>,
    val onTimestampTap: (String) -> Unit,
)

/**
 * Live Discord message preview: author header + every block Discord renders
 * (headings, subtext, quotes, lists, fenced code, ANSI colour blocks, spoilers, links, timestamp chips).
 */
@Composable
fun DiscordPreview(
    text: String,
    palette: DiscordPalette,
    now: Instant,
    zone: ZoneId,
    modifier: Modifier = Modifier,
    authorName: String = PreviewProfile.DEFAULT_NAME,
    avatarImage: ImageBitmap? = null,
    avatarPreset: AvatarPreset = AvatarPreset.DEFAULT,
    onHeaderTap: (() -> Unit)? = null,
) {
    val blocks = remember(text) { MarkdownParser.parse(text) }
    val revealed = remember { mutableStateMapOf<String, Boolean>() }
    var tooltip by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(tooltip) {
        if (tooltip != null) {
            delay(2600)
            tooltip = null
        }
    }
    val ctx = PreviewContext(palette, now, zone, revealed) { tooltip = it }

    Box(modifier.background(palette.background)) {
        Column(
            Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(start = 14.dp, end = 14.dp, top = 10.dp, bottom = 12.dp),
        ) {
            val headerTap = if (onHeaderTap != null) {
                Modifier.clickable(onClickLabel = "プロフィールを変更", onClick = onHeaderTap)
            } else {
                Modifier
            }
            Row {
                PreviewAvatar(
                    avatarImage,
                    avatarPreset,
                    Modifier.clip(CircleShape).then(headerTap).semantics { contentDescription = "プレビューのアイコン" },
                )
                Spacer(Modifier.width(12.dp))
                Column(Modifier.weight(1f)) {
                    Row(verticalAlignment = Alignment.Bottom) {
                        BasicText(
                            PreviewProfile.normalizedName(authorName),
                            style = TextStyle(color = palette.username, fontSize = 15.sp, fontWeight = FontWeight.SemiBold),
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f, fill = false).clip(RoundedCornerShape(4.dp)).then(headerTap),
                        )
                        Spacer(Modifier.width(8.dp))
                        BasicText(
                            "今日 " + DateTimeFormatter.ofPattern("H:mm", Locale.JAPAN).format(now.atZone(zone)),
                            style = TextStyle(color = palette.muted, fontSize = 11.5.sp),
                            modifier = Modifier.padding(bottom = 1.dp),
                        )
                    }
                    Spacer(Modifier.height(2.dp))
                    if (blocks.isEmpty() || (blocks.size == 1 && blocks[0] == BlockNode.Blank)) {
                        BasicText("ここにプレビューが表示されます", style = TextStyle(color = palette.muted, fontSize = 14.sp))
                    } else {
                        Blocks(blocks, "b", ctx)
                    }
                }
            }
        }
        AnimatedVisibility(
            visible = tooltip != null,
            enter = fadeIn(),
            exit = fadeOut(),
            modifier = Modifier.align(Alignment.TopCenter).padding(top = 8.dp),
        ) {
            Box(
                Modifier
                    .background(Color(0xFF111214), RoundedCornerShape(8.dp))
                    .border(1.dp, Color(0x33FFFFFF), RoundedCornerShape(8.dp))
                    .padding(horizontal = 12.dp, vertical = 8.dp),
            ) {
                BasicText(tooltip.orEmpty(), style = TextStyle(color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.Medium))
            }
        }
    }
}

/**
 * Discord-style round avatar: the custom image (centre-cropped into the circle) or the preset colour with the white
 * chat bubble. Also used by the profile sheet's mini preview.
 */
@Composable
fun PreviewAvatar(image: ImageBitmap?, preset: AvatarPreset, modifier: Modifier = Modifier, size: Dp = 38.dp) {
    Box(
        modifier
            .size(size)
            .clip(CircleShape)
            .background(Brush.linearGradient(listOf(Color(0xFF000000 or preset.lightHex.toLong()), Color(0xFF000000 or preset.darkHex.toLong())))),
        contentAlignment = Alignment.Center,
    ) {
        if (image != null) {
            Image(image, contentDescription = null, contentScale = ContentScale.Crop, modifier = Modifier.matchParentSize().clip(CircleShape))
        } else {
            Icon(AppIcons.ChatBubble, contentDescription = null, tint = Color.White, modifier = Modifier.size(size * 0.47f))
        }
    }
}

private fun baseStyle(p: DiscordPalette) = TextStyle(color = p.text, fontSize = 15.sp, lineHeight = 22.sp)

@Composable
private fun Blocks(blocks: List<BlockNode>, key: String, ctx: PreviewContext) {
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
        blocks.forEachIndexed { index, block -> Block(block, "$key.$index", ctx) }
    }
}

@Composable
private fun Block(block: BlockNode, key: String, ctx: PreviewContext) {
    val p = ctx.palette
    val base = baseStyle(p)
    when (block) {
        is BlockNode.Paragraph -> RichText(block.inlines, base, key, ctx)
        is BlockNode.Heading -> {
            val (size, line) = when (block.level) {
                1 -> 22.sp to 28.sp
                2 -> 19.sp to 25.sp
                else -> 16.5.sp to 22.sp
            }
            RichText(
                block.inlines,
                base.copy(color = p.header, fontSize = size, lineHeight = line, fontWeight = FontWeight.Bold),
                key, ctx, Modifier.padding(top = 2.dp, bottom = 2.dp),
            )
        }
        is BlockNode.Subtext -> RichText(block.inlines, base.copy(color = p.muted, fontSize = 12.5.sp, lineHeight = 17.sp), key, ctx)
        is BlockNode.BulletItem -> ListRow("•", block.inlines, key, ctx)
        is BlockNode.NumberedItem -> ListRow("${block.number}.", block.inlines, key, ctx)
        is BlockNode.Quote -> {
            val bar = p.quoteBar
            Column(
                Modifier
                    .fillMaxWidth()
                    .drawBehind {
                        drawRoundRect(bar, Offset.Zero, Size(4.dp.toPx(), size.height), CornerRadius(2.dp.toPx()))
                    }
                    .padding(start = 14.dp, top = 1.dp, bottom = 1.dp),
            ) { Blocks(block.blocks, key, ctx) }
        }
        is BlockNode.CodeBlock -> CodeBox(p) {
            BasicText(block.code, style = monoStyle(p))
        }
        is BlockNode.AnsiBlock -> CodeBox(p) {
            BasicText(ansiAnnotated(block.spans, p), style = monoStyle(p))
        }
        BlockNode.Blank -> Spacer(Modifier.height(8.dp))
    }
}

private fun monoStyle(p: DiscordPalette) =
    TextStyle(color = p.text, fontSize = 13.sp, lineHeight = 19.sp, fontFamily = FontFamily.Monospace)

@Composable
private fun CodeBox(p: DiscordPalette, content: @Composable () -> Unit) {
    Box(
        Modifier
            .padding(vertical = 3.dp)
            .fillMaxWidth()
            .background(p.codeBackground, RoundedCornerShape(5.dp))
            .border(1.dp, p.codeBorder, RoundedCornerShape(5.dp))
            .padding(horizontal = 10.dp, vertical = 7.dp),
    ) { content() }
}

@Composable
private fun ListRow(marker: String, inlines: List<InlineNode>, key: String, ctx: PreviewContext) {
    Row(Modifier.padding(start = 4.dp)) {
        BasicText(marker, style = baseStyle(ctx.palette), modifier = Modifier.width(18.dp))
        RichText(inlines, baseStyle(ctx.palette), key, ctx, Modifier.weight(1f))
    }
}

/** ANSI spans → coloured text with Discord's palette (bold, underline, fg, bg). */
/**
 * Foreground colour as drawn on [p]'s code surface. On the dark `#2B2D31` block the Solarized red and pink
 * fall below 4.5:1, so they are lifted to `#F87171` / `#F472B6` (≥ 4.5:1); the escape codes themselves are unchanged.
 */
fun ansiForegroundColor(fg: AnsiForeground, p: DiscordPalette): Color = when {
    p != DiscordPalette.Dark -> Color(fg.color.argb)
    fg == AnsiForeground.RED -> Color(0xFFF87171)
    fg == AnsiForeground.PINK -> Color(0xFFF472B6)
    else -> Color(fg.color.argb)
}

fun ansiAnnotated(spans: List<AnsiSpan>, p: DiscordPalette): AnnotatedString = AnnotatedString.Builder().apply {
    for (span in spans) {
        val s = span.style
        withStyle(
            SpanStyle(
                color = s.foreground?.let { ansiForegroundColor(it, p) } ?: p.text,
                background = s.background?.let { Color(it.color.argb) } ?: Color.Unspecified,
                fontWeight = if (s.bold) FontWeight.Bold else null,
                textDecoration = if (s.underline) TextDecoration.Underline else null,
            ),
        ) { append(span.text) }
    }
}.toAnnotatedString()

private const val OPENING_BRACKETS = "（「『【〔［｛〈《"
private const val CLOSING_BRACKETS = "）」』】〕］｝〉》、。，．"

private enum class DecoKind { SPOILER_HIDDEN, SPOILER_REVEALED, CODE }

private data class Deco(val start: Int, val end: Int, val kind: DecoKind)

private class InlineRender(
    val text: AnnotatedString,
    val decos: List<Deco>,
    val timestamps: List<Pair<String, InlineNode.Timestamp>>,
)

/** Builds the annotated string for inline nodes; spoilers and code get drawn backgrounds, timestamps become chips. */
private fun buildInline(nodes: List<InlineNode>, key: String, ctx: PreviewContext): InlineRender {
    val b = AnnotatedString.Builder()
    val decos = mutableListOf<Deco>()
    val timestamps = mutableListOf<Pair<String, InlineNode.Timestamp>>()
    var spoilerCount = 0
    val chipRanges = mutableListOf<Pair<Int, Int>>()
    val p = ctx.palette

    fun walk(list: List<InlineNode>, hidden: Boolean) {
        for (node in list) when (node) {
            is InlineNode.Text -> b.append(node.text)
            is InlineNode.Bold -> b.withStyle(SpanStyle(fontWeight = FontWeight.Bold)) { walk(node.children, hidden) }
            is InlineNode.Italic -> b.withStyle(SpanStyle(fontStyle = FontStyle.Italic, textGeometricTransform = JapaneseItalic)) { walk(node.children, hidden) }
            is InlineNode.Underline -> b.withStyle(SpanStyle(textDecoration = TextDecoration.Underline)) { walk(node.children, hidden) }
            is InlineNode.Strikethrough -> b.withStyle(SpanStyle(textDecoration = TextDecoration.LineThrough)) { walk(node.children, hidden) }
            is InlineNode.Code -> {
                val start = b.length
                b.withStyle(SpanStyle(fontFamily = FontFamily.Monospace, fontSize = 13.5.sp)) { append(node.code) }
                decos.add(Deco(start, b.length, DecoKind.CODE))
            }
            is InlineNode.Link -> {
                b.withLink(LinkAnnotation.Url(node.url, TextLinkStyles(SpanStyle(color = p.link)))) {
                    walk(node.label, hidden)
                }
            }
            is InlineNode.Timestamp -> {
                val id = "ts:$key:${timestamps.size}"
                timestamps.add(id to node)
                val start = b.length
                b.appendInlineContent(id, node.plainText)
                chipRanges.add(start to b.length)
            }
            is InlineNode.Spoiler -> {
                val spoilerKey = "$key#${spoilerCount++}"
                val isRevealed = ctx.revealed[spoilerKey] == true
                val start = b.length
                b.withLink(
                    LinkAnnotation.Clickable(spoilerKey) { ctx.revealed[spoilerKey] = !isRevealed },
                ) {
                    if (isRevealed) walk(node.children, hidden) else withStyle(SpanStyle(color = Color.Transparent)) { walk(node.children, true) }
                }
                decos.add(Deco(start, b.length, if (isRevealed) DecoKind.SPOILER_REVEALED else DecoKind.SPOILER_HIDDEN))
            }
        }
    }
    walk(nodes, hidden = false)
    // Full-width brackets hugging a chip carry half an em of side bearing, which reads as "（   5日後   ）".
    // Half-width alternates ("halt") keep the glyphs but drop that extra space next to the chip only.
    val plain = b.toAnnotatedString().text
    for ((start, end) in chipRanges) {
        if (start > 0 && plain[start - 1] in OPENING_BRACKETS) b.addStyle(SpanStyle(fontFeatureSettings = "halt"), start - 1, start)
        if (end < plain.length && plain[end] in CLOSING_BRACKETS) b.addStyle(SpanStyle(fontFeatureSettings = "halt"), end, end + 1)
    }
    return InlineRender(b.toAnnotatedString(), decos, timestamps)
}

@Composable
private fun RichText(nodes: List<InlineNode>, style: TextStyle, key: String, ctx: PreviewContext, modifier: Modifier = Modifier) {
    val render = buildInline(nodes, key, ctx)
    var layout by remember { mutableStateOf<TextLayoutResult?>(null) }
    val measurer = rememberTextMeasurer()
    val density = LocalDensity.current
    val p = ctx.palette
    val chipStyle = style.copy(fontSize = style.fontSize * 0.92f, color = p.chipText, fontWeight = FontWeight.Medium, lineHeight = style.lineHeight)
    val chipPadding = 4.dp
    val inlineContent = render.timestamps.associate { (id, ts) ->
        val label = DiscordTimestampFormatter.format(ts.unix, ts.style, ctx.now, ctx.zone)
        val tooltip = DiscordTimestampFormatter.tooltip(ts.unix, ctx.zone)
        val widthPx = measurer.measure(label, chipStyle, softWrap = false, maxLines = 1).size.width + with(density) { (chipPadding * 2).toPx() }
        val width = with(density) { widthPx.toSp() }
        val height = style.lineHeight * 0.92f
        id to InlineTextContent(Placeholder(width, height, PlaceholderVerticalAlign.TextCenter)) {
            TimestampChip(label, chipStyle, p) { ctx.onTimestampTap(tooltip) }
        }
    }
    BasicText(
        render.text,
        style = style,
        inlineContent = inlineContent,
        onTextLayout = { layout = it },
        modifier = modifier.drawBehind { layout?.let { drawDecorations(it, render.decos, p, 2.dp) } },
    )
}

@Composable
fun TimestampChip(label: String, style: TextStyle, p: DiscordPalette, onTap: () -> Unit) {
    Box(
        Modifier
            .fillMaxSize()
            .clip(RoundedCornerShape(4.dp))
            .background(p.chip)
            .clickable(onClick = onTap),
        contentAlignment = Alignment.Center,
    ) {
        BasicText(label, style = style.copy(lineHeight = style.fontSize * 1.15f), softWrap = false, maxLines = 1)
    }
}

private fun DrawScope.drawDecorations(layout: TextLayoutResult, decos: List<Deco>, p: DiscordPalette, padH: Dp) {
    val pad = padH.toPx()
    val inset = 1.5.dp.toPx()
    val radius = CornerRadius(4.dp.toPx())
    val textLength = layout.layoutInput.text.length
    for (deco in decos) {
        if (deco.end <= deco.start) continue
        val color = when (deco.kind) {
            DecoKind.SPOILER_HIDDEN -> p.spoilerHidden
            DecoKind.SPOILER_REVEALED -> p.spoilerRevealed
            DecoKind.CODE -> p.inlineCode
        }
        val firstLine = layout.getLineForOffset(deco.start.coerceAtMost(textLength - 1))
        val lastLine = layout.getLineForOffset((deco.end - 1).coerceAtMost(textLength - 1))
        for (line in firstLine..lastLine) {
            val s = maxOf(deco.start, layout.getLineStart(line))
            val e = minOf(deco.end, layout.getLineEnd(line, visibleEnd = true))
            if (e <= s) continue
            val left = layout.getBoundingBox(s).left - pad
            val right = layout.getBoundingBox(e - 1).right + pad
            val top = layout.getLineTop(line) + inset
            val bottom = layout.getLineBottom(line) - inset
            drawRoundRect(color, Offset(left, top), Size(right - left, bottom - top), radius)
        }
    }
}
