package com.ximanuki.discordeditor.ui

import androidx.compose.foundation.gestures.animateScrollBy
import androidx.compose.foundation.layout.heightIn
import androidx.compose.runtime.key
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.selection.LocalTextSelectionColors
import androidx.compose.foundation.text.selection.TextSelectionColors
import androidx.compose.material3.DrawerValue
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalNavigationDrawer
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.rememberDrawerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.isAltPressed
import androidx.compose.ui.input.key.isCtrlPressed
import androidx.compose.ui.input.key.isMetaPressed
import androidx.compose.ui.input.key.isShiftPressed
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ximanuki.discordeditor.EditorController
import com.ximanuki.discordeditor.EditorMode
import com.ximanuki.discordeditor.PreviewTheme
import com.ximanuki.discordeditor.ShortcutAction
import com.ximanuki.discordeditor.Shortcuts
import com.ximanuki.discordeditor.core.CharacterLimitStatus
import com.ximanuki.discordeditor.core.FormattingCommand
import com.ximanuki.discordeditor.core.InlineStyle
import com.ximanuki.discordeditor.core.LinePrefix
import com.ximanuki.discordeditor.core.MessageLimit
import kotlinx.coroutines.launch
import java.util.Locale

/** Android-framework side effects the screen needs (clipboard, share sheet, SAF). No-ops in tests. */
interface PlatformActions {
    fun copy(text: String) {}
    fun share(text: String) {}
    fun exportLibrary() {}
    fun importLibrary() {}
    fun clipboardText(): String? = null
    fun pickPreviewAvatar() {}

    object None : PlatformActions
}

@Composable
fun EditorScreen(
    controller: EditorController,
    actions: PlatformActions,
    modifier: Modifier = Modifier,
    autoFocusEditor: Boolean = false,
) {
    val drawerState = rememberDrawerState(if (controller.drawerOpen) DrawerValue.Open else DrawerValue.Closed)
    val scope = rememberCoroutineScope()
    val snackbar = remember { SnackbarHostState() }
    val haptics = LocalHapticFeedback.current
    val focusManager = LocalFocusManager.current
    val keyboard = LocalSoftwareKeyboardController.current

    // Drawer or sheet on top: end any IME composition in the editor before the document can change underneath it.
    val overlayOpen = controller.drawerOpen || controller.sheet != null || drawerState.targetValue == DrawerValue.Open
    LaunchedEffect(overlayOpen) {
        if (overlayOpen) {
            focusManager.clearFocus(force = true)
            keyboard?.hide()
        }
    }

    LaunchedEffect(controller.drawerOpen) {
        if (controller.drawerOpen && !drawerState.isOpen) drawerState.open()
        if (!controller.drawerOpen && drawerState.isOpen) drawerState.close()
    }
    LaunchedEffect(drawerState.currentValue) { controller.drawerOpen = drawerState.currentValue == DrawerValue.Open }
    LaunchedEffect(controller.message) {
        controller.message?.let {
            snackbar.showSnackbar(it)
            controller.message = null
        }
    }

    val copy: () -> Unit = {
        actions.copy(controller.value.text)
        haptics.performHapticFeedback(HapticFeedbackType.Confirm)
        controller.message = "コピーしました · ${String.format(Locale.US, "%,d", controller.characterCount.count)} 文字"
    }

    DiscordEditorTheme {
        ModalNavigationDrawer(
            drawerState = drawerState,
            gesturesEnabled = drawerState.isOpen,
            scrimColor = Chrome.scrim,
            drawerContent = {
                LibraryDrawer(controller, actions, onClose = { scope.launch { drawerState.close() } })
            },
        ) {
            Box(modifier.fillMaxSize().background(Chrome.background)) {
                BoxWithConstraints(
                    Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding().imePadding(),
                ) {
                    val wide = maxWidth >= 600.dp
                    Column(Modifier.fillMaxSize()) {
                        TopBar(controller, onMenu = {
                            focusManager.clearFocus(force = true)
                            keyboard?.hide()
                            scope.launch { drawerState.open() }
                        })
                        Segmented(
                            options = EditorMode.entries.map { it.label },
                            selected = controller.mode.ordinal,
                            onSelect = { controller.mode = EditorMode.entries[it] },
                            modifier = Modifier.padding(horizontal = 12.dp).padding(bottom = 8.dp).fillMaxWidth(),
                            height = 34.dp,
                        )
                        Hairline()
                        Box(Modifier.weight(1f).fillMaxWidth()) {
                            Panes(controller, wide, autoFocusEditor, copy, actions)
                        }
                        if (controller.mode != EditorMode.PREVIEW) {
                            if (controller.selectedCount > 0) SelectionPill(controller.selectedCount)
                            FormattingRibbon(controller, actions)
                        }
                        BottomBar(controller, onCopy = copy, onShare = { actions.share(controller.value.text) })
                    }
                }
                SheetHost(controller, actions)
                SnackbarHost(
                    snackbar,
                    Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(bottom = 132.dp),
                )
                DialogHost(controller)
            }
        }
    }
}

@Composable
private fun Panes(controller: EditorController, wide: Boolean, autoFocus: Boolean, onCopy: () -> Unit, actions: PlatformActions) {
    val palette = if (controller.previewTheme == PreviewTheme.DARK) DiscordPalette.Dark else DiscordPalette.Light
    val editor = @Composable { m: Modifier -> EditorPane(controller, m, autoFocus, onCopy, actions) }
    val preview = @Composable { m: Modifier ->
        DiscordPreview(
            controller.value.text, palette, controller.clock(), controller.zone, m,
            authorName = controller.previewDisplayName,
            avatarImage = controller.avatarImage,
            avatarPreset = controller.avatarPreset,
            onHeaderTap = controller::openProfileSheet,
        )
    }
    when (controller.mode) {
        EditorMode.INPUT -> editor(Modifier.fillMaxSize())
        EditorMode.PREVIEW -> preview(Modifier.fillMaxSize())
        EditorMode.SPLIT -> if (wide) {
            Row(Modifier.fillMaxSize()) {
                editor(Modifier.weight(1f).fillMaxHeight())
                Box(Modifier.width(1.dp).fillMaxHeight().background(Chrome.hairline))
                preview(Modifier.weight(1f).fillMaxHeight())
            }
        } else {
            Column(Modifier.fillMaxSize()) {
                editor(Modifier.weight(0.36f).fillMaxWidth())
                PaneLabel(
                    "プレビュー · ${if (controller.previewTheme == PreviewTheme.DARK) "Discord Dark" else "Discord Light"}",
                    trailing = { ProfileChip(controller) },
                )
                preview(Modifier.weight(0.64f).fillMaxWidth())
            }
        }
    }
}

@Composable
private fun PaneLabel(text: String, trailing: (@Composable () -> Unit)? = null) {
    Row(
        Modifier.fillMaxWidth().background(Chrome.background).padding(start = 12.dp, end = 12.dp)
            .height(if (trailing != null) 30.dp else 22.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(5.dp).clip(CircleShape).background(Chrome.textFaint))
        Spacer(Modifier.width(6.dp))
        BasicText(
            text,
            style = TextStyle(color = Chrome.textMuted, fontSize = 10.5.sp, letterSpacing = 0.6.sp, fontFamily = FontFamily.Monospace),
            modifier = Modifier.weight(1f),
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
        trailing?.invoke()
    }
}

/** Quiet chip at the right end of the preview band: mini avatar + "プロフィール", opens the profile sheet. */
@Composable
private fun ProfileChip(controller: EditorController) {
    val shape = RoundedCornerShape(50)
    Row(
        Modifier
            .height(24.dp)
            .clip(shape)
            .border(1.dp, Chrome.hairline, shape)
            .clickable(onClick = controller::openProfileSheet)
            .semantics { contentDescription = "プレビューのプロフィールを変更" }
            .padding(start = 3.dp, end = 7.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        PreviewAvatar(controller.avatarImage, controller.avatarPreset, size = 18.dp)
        Spacer(Modifier.width(5.dp))
        BasicText("プロフィール", style = TextStyle(color = Chrome.text.copy(alpha = 0.85f), fontSize = 11.sp, fontWeight = FontWeight.Medium))
        Spacer(Modifier.width(2.dp))
        Icon(AppIcons.ChevronRight, contentDescription = null, tint = Chrome.textMuted, modifier = Modifier.size(11.dp))
    }
}

@Composable
private fun EditorPane(controller: EditorController, modifier: Modifier, autoFocus: Boolean, onCopy: () -> Unit, actions: PlatformActions) {
    val focus = remember { FocusRequester() }
    val transformation = remember { EditorSyntaxTransformation() }
    LaunchedEffect(autoFocus) { if (autoFocus) focus.requestFocus() }
    val selectionColors = TextSelectionColors(handleColor = Chrome.blurple, backgroundColor = Chrome.blurple.copy(alpha = 0.38f))
    CompositionLocalProvider(LocalTextSelectionColors provides selectionColors) {
        Box(modifier.background(EditorBackground)) {
          // A new document gets a new text field (and IME session), so stale composition never crosses drafts.
          key(controller.documentGeneration) {
            BasicTextField(
                value = controller.value,
                onValueChange = controller::onValueChange,
                textStyle = TextStyle(color = Chrome.text, fontSize = 14.sp, lineHeight = 21.sp),
                cursorBrush = SolidColor(Chrome.blurple),
                visualTransformation = transformation,
                modifier = Modifier
                    .fillMaxSize()
                    // No bottom padding outside the scroll viewport: text runs to the pane edge under the fade below.
                    .padding(start = 14.dp, end = 14.dp, top = 10.dp)
                    .focusRequester(focus)
                    .onFocusChanged { if (it.isFocused) controller.onEditorFocused() }
                    .semantics { contentDescription = "Markdown エディタ" }
                    .onPreviewKeyEvent { event ->
                        if (event.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                        if (controller.drawerOpen || controller.sheet != null || controller.dialog != null) return@onPreviewKeyEvent false
                        val action = Shortcuts.resolve(event.key, event.isCtrlPressed || event.isMetaPressed, event.isShiftPressed, event.isAltPressed)
                            ?: return@onPreviewKeyEvent false
                        when (action) {
                            is ShortcutAction.Format -> controller.apply(action.command)
                            ShortcutAction.OpenLink -> controller.openLinkDialog(actions.clipboardText())
                            ShortcutAction.OpenAnsi -> controller.openAnsiSheet()
                            ShortcutAction.OpenTimestamp -> controller.openTimestampSheet()
                            ShortcutAction.Copy -> onCopy()
                        }
                        true
                    },
                decorationBox = { inner ->
                    if (controller.value.text.isEmpty()) {
                        BasicText("ここに Discord のメッセージを書く…", style = TextStyle(color = Chrome.textFaint, fontSize = 14.sp))
                    }
                    inner()
                },
            )
          }
            Box(
                Modifier
                    .align(Alignment.BottomCenter)
                    .fillMaxWidth()
                    .height(12.dp)
                    .background(Brush.verticalGradient(listOf(EditorBackground.copy(alpha = 0f), EditorBackground))),
            )
        }
    }
}

@Composable
private fun TopBar(controller: EditorController, onMenu: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().height(56.dp).padding(start = 4.dp, end = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            Modifier.size(48.dp).clip(CircleShape).clickable(onClick = onMenu).semantics { contentDescription = "下書き・定型文" },
            contentAlignment = Alignment.Center,
        ) {
            Icon(AppIcons.Menu, contentDescription = null, tint = Chrome.text, modifier = Modifier.size(22.dp))
        }
        Column(Modifier.weight(1f).padding(start = 2.dp)) {
            BasicText(
                controller.title,
                style = TextStyle(color = Chrome.text, fontSize = 16.sp, fontWeight = FontWeight.SemiBold),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(6.dp).clip(CircleShape).background(Chrome.nothingRed))
                Spacer(Modifier.width(5.dp))
                BasicText(
                    when {
                        controller.isDemo -> "デモ · 保存しません"
                        !controller.persistenceEnabled -> "読み取り専用 · 保存しません"
                        else -> "下書き · 自動保存"
                    },
                    style = TextStyle(color = Chrome.textMuted, fontSize = 11.sp, letterSpacing = 0.3.sp),
                )
            }
        }
        Segmented(
            options = PreviewTheme.entries.map { it.label },
            selected = controller.previewTheme.ordinal,
            onSelect = { controller.previewTheme = PreviewTheme.entries[it] },
            modifier = Modifier.width(122.dp),
            height = 30.dp,
            fontSize = 12.sp,
        )
    }
}

/** Neutral (non-blurple) segmented control used for mode, preview theme, limit and drawer tabs. */
@Composable
fun Segmented(
    options: List<String>,
    selected: Int,
    onSelect: (Int) -> Unit,
    modifier: Modifier = Modifier,
    height: Dp = 32.dp,
    fontSize: TextUnit = 13.sp,
) {
    Row(
        modifier
            .height(height)
            .clip(RoundedCornerShape(10.dp))
            .background(Chrome.segmentTrack)
            .border(1.dp, Chrome.hairline, RoundedCornerShape(10.dp))
            .padding(3.dp),
    ) {
        options.forEachIndexed { index, label ->
            val isSelected = index == selected
            Box(
                Modifier
                    .weight(1f)
                    .fillMaxHeight()
                    .clip(RoundedCornerShape(7.dp))
                    .background(if (isSelected) Chrome.segmentSelected else Color.Transparent)
                    .clickable { onSelect(index) }
                    .semantics { contentDescription = label },
                contentAlignment = Alignment.Center,
            ) {
                BasicText(
                    label,
                    style = TextStyle(
                        color = if (isSelected) Chrome.text else Chrome.textMuted,
                        fontSize = fontSize,
                        fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Normal,
                    ),
                    maxLines = 1,
                )
            }
        }
    }
}

@Composable
fun Hairline(modifier: Modifier = Modifier) {
    Box(modifier.fillMaxWidth().height(1.dp).background(Chrome.hairline))
}

@Composable
private fun SelectionPill(count: Int) {
    Box(Modifier.fillMaxWidth().background(Chrome.background).padding(top = 6.dp, bottom = 2.dp), contentAlignment = Alignment.Center) {
        Row(
            Modifier
                .clip(RoundedCornerShape(50))
                .background(Color(0xFF1B1D3A))
                .border(1.dp, Chrome.blurple.copy(alpha = 0.7f), RoundedCornerShape(50))
                .padding(horizontal = 14.dp, vertical = 6.dp)
                .semantics { contentDescription = "選択中ピル" },
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(Modifier.size(6.dp).clip(CircleShape).background(Chrome.blurple))
            Spacer(Modifier.width(7.dp))
            BasicText(
                "選択中: ${String.format(Locale.US, "%,d", count)} 文字 · タップで装飾オン／オフ",
                style = TextStyle(color = Color(0xFFD5D8FF), fontSize = 12.5.sp, fontWeight = FontWeight.Medium),
            )
        }
    }
}

private data class RibbonItem(
    val label: String,
    val description: String,
    val active: Boolean,
    val style: TextStyle = TextStyle(),
    val minWidth: Dp = 44.dp,
    val groupStart: Boolean = false,
    val onClick: () -> Unit,
)

@Composable
private fun FormattingRibbon(controller: EditorController, actions: PlatformActions) {
    val state = controller.formattingState
    val inline = state.inline
    val items = listOf(
        RibbonItem("B", "太字", InlineStyle.BOLD in inline, TextStyle(fontWeight = FontWeight.Black)) { controller.toggle(InlineStyle.BOLD) },
        RibbonItem("I", "斜体", InlineStyle.ITALIC in inline, TextStyle(textGeometricTransform = JapaneseItalic, fontWeight = FontWeight.Medium)) { controller.toggle(InlineStyle.ITALIC) },
        RibbonItem("U", "下線", InlineStyle.UNDERLINE in inline, TextStyle(textDecoration = TextDecoration.Underline)) { controller.toggle(InlineStyle.UNDERLINE) },
        RibbonItem("S", "取り消し線", InlineStyle.STRIKETHROUGH in inline, TextStyle(textDecoration = TextDecoration.LineThrough)) { controller.toggle(InlineStyle.STRIKETHROUGH) },
        RibbonItem("伏", "伏せ字", InlineStyle.SPOILER in inline) { controller.toggle(InlineStyle.SPOILER) },
        RibbonItem("</>", "コード", InlineStyle.CODE in inline, TextStyle(fontFamily = FontFamily.Monospace, fontSize = 13.sp)) { controller.toggle(InlineStyle.CODE) },
        RibbonItem(state.headingLevel?.let { "H$it" } ?: "H", "見出し", state.headingLevel != null, TextStyle(fontWeight = FontWeight.Bold), groupStart = true) {
            controller.apply(FormattingCommand.CycleHeading)
        },
        RibbonItem("-#", "サブテキスト", LinePrefix.SUBTEXT in state.lines, TextStyle(fontFamily = FontFamily.Monospace, fontSize = 13.sp)) { controller.toggle(LinePrefix.SUBTEXT) },
        RibbonItem("引用", "引用", LinePrefix.QUOTE in state.lines, minWidth = 48.dp) { controller.toggle(LinePrefix.QUOTE) },
        RibbonItem("箇条書き", "箇条書き", LinePrefix.BULLET in state.lines, minWidth = 64.dp) { controller.toggle(LinePrefix.BULLET) },
        RibbonItem("リンク", "リンク", state.link != null, minWidth = 56.dp, groupStart = true) { controller.openLinkDialog(actions.clipboardText()) },
        RibbonItem("色", "ANSI カラー", state.inAnsiBlock) { controller.openAnsiSheet() },
        RibbonItem("日時", "日時スタンプ", state.onTimestamp, minWidth = 48.dp) { controller.openTimestampSheet() },
        RibbonItem("解除", "装飾を解除", false, minWidth = 48.dp, groupStart = true) { controller.apply(FormattingCommand.ClearFormatting) },
    )
    val scroll = rememberScrollState()
    val scope = rememberCoroutineScope()
    val density = LocalDensity.current
    Box(Modifier.fillMaxWidth().background(Chrome.background)) {
        Row(
            Modifier
                .fillMaxWidth()
                .horizontalScroll(scroll)
                .padding(start = 12.dp, end = RibbonTail, top = 6.dp, bottom = 6.dp),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            items.forEach { item ->
                if (item.groupStart) {
                    Box(Modifier.padding(horizontal = 3.dp).width(1.dp).height(22.dp).background(Chrome.hairline))
                }
                RibbonButton(item)
            }
        }
        // Scroll cue: a fade into an opaque tail with a chevron, so a partially visible button is never shown sliced.
        if (scroll.canScrollForward) {
            Row(Modifier.align(Alignment.CenterEnd).height(52.dp)) {
                Box(
                    Modifier.width(28.dp).fillMaxHeight()
                        .background(Brush.horizontalGradient(listOf(Chrome.background.copy(alpha = 0f), Chrome.background))),
                )
                Box(
                    Modifier
                        .width(RibbonTail)
                        .fillMaxHeight()
                        .background(Chrome.background)
                        .clickable { scope.launch { scroll.animateScrollBy(with(density) { 220.dp.toPx() }) } }
                        .semantics { contentDescription = "装飾ボタンの続き" },
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(AppIcons.ChevronRight, null, tint = Chrome.textMuted, modifier = Modifier.size(20.dp))
                }
            }
        }
    }
}

private val RibbonTail = 32.dp
private val EditorBackground = Color(0xFF101012)

@Composable
private fun RibbonButton(item: RibbonItem) {
    val shape = RoundedCornerShape(10.dp)
    Box(
        Modifier
            .height(44.dp)
            .widthIn(min = item.minWidth)
            .clip(shape)
            .background(if (item.active) Chrome.blurple else Chrome.surfaceRaised)
            .border(1.dp, if (item.active) Chrome.blurple else Chrome.hairline, shape)
            .clickable(onClick = item.onClick)
            .semantics { contentDescription = item.description + if (item.active) "（オン）" else "" }
            .padding(horizontal = 10.dp),
        contentAlignment = Alignment.Center,
    ) {
        BasicText(
            item.label,
            style = item.style.merge(
                TextStyle(
                    color = if (item.active) Color.White else Chrome.text,
                    fontSize = if (item.style.fontSize == TextUnit.Unspecified) 14.sp else item.style.fontSize,
                ),
            ),
            maxLines = 1,
        )
    }
}

@Composable
private fun BottomBar(controller: EditorController, onCopy: () -> Unit, onShare: () -> Unit) {
    val count = controller.characterCount
    val statusColor = when (count.status) {
        CharacterLimitStatus.NORMAL -> Chrome.text
        CharacterLimitStatus.WARNING -> Chrome.warning
        CharacterLimitStatus.OVER -> Chrome.danger
    }
    val barColor = when (count.status) {
        CharacterLimitStatus.NORMAL -> Chrome.blurple
        CharacterLimitStatus.WARNING -> Chrome.warning
        CharacterLimitStatus.OVER -> Chrome.danger
    }
    Column(Modifier.fillMaxWidth().background(Chrome.surface)) {
        Box(Modifier.fillMaxWidth().height(3.dp).background(Chrome.hairline)) {
            Box(Modifier.fillMaxWidth(count.fraction.coerceIn(0.0, 1.0).toFloat()).height(3.dp).background(barColor))
        }
        Row(
            Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            CounterPill(controller, statusColor)
            Spacer(Modifier.weight(1f))
            ActionButton("共有", AppIcons.Share, filled = false, onClick = onShare)
            Spacer(Modifier.width(10.dp))
            ActionButton("コピー", AppIcons.Copy, filled = true, onClick = onCopy)
        }
    }
}

/** One counter that also is the limit switch: tap toggles 通常 2,000 ↔ Nitro 4,000. */
@Composable
private fun CounterPill(controller: EditorController, statusColor: Color) {
    val count = controller.characterCount
    val limitName = controller.limit.label.substringBefore(' ')
    val next = MessageLimit.entries[(controller.limit.ordinal + 1) % MessageLimit.entries.size]
    val shape = RoundedCornerShape(12.dp)
    Column(
        Modifier
            .heightIn(min = 48.dp)
            .clip(shape)
            .background(Chrome.surfaceRaised)
            .border(1.dp, Chrome.hairline, shape)
            .clickable { controller.limit = next }
            .semantics { contentDescription = "文字数 ${count.display} · $limitName。タップで ${next.label} に切り替え" }
            .padding(horizontal = 12.dp, vertical = 5.dp),
        verticalArrangement = Arrangement.Center,
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            BasicText(
                count.display,
                style = TextStyle(color = statusColor, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, fontFamily = FontFamily.Monospace),
            )
            BasicText(
                " · $limitName",
                style = TextStyle(
                    color = if (controller.limit == MessageLimit.NITRO) Color(0xFFC9A8FF) else Chrome.textMuted,
                    fontSize = 12.5.sp,
                    fontWeight = FontWeight.SemiBold,
                ),
            )
        }
        BasicText(
            if (count.remaining >= 0) "残り ${String.format(Locale.US, "%,d", count.remaining)} · タップで切替"
            else "${String.format(Locale.US, "%,d", -count.remaining)} 超過 · タップで切替",
            style = TextStyle(color = Chrome.textMuted, fontSize = 10.5.sp),
        )
    }
}

@Composable
fun ActionButton(label: String, icon: ImageVector?, filled: Boolean, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val shape = RoundedCornerShape(12.dp)
    Row(
        modifier
            .height(48.dp)
            .clip(shape)
            .background(if (filled) Chrome.blurple else Color.Transparent)
            .border(1.dp, if (filled) Chrome.blurple else Chrome.hairline, shape)
            .clickable(onClick = onClick)
            .semantics { contentDescription = label }
            .padding(horizontal = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.Center,
    ) {
        if (icon != null) {
            Icon(icon, contentDescription = null, tint = if (filled) Color.White else Chrome.text, modifier = Modifier.size(18.dp))
            Spacer(Modifier.width(6.dp))
        }
        BasicText(label, style = TextStyle(color = if (filled) Color.White else Chrome.text, fontSize = 14.sp, fontWeight = FontWeight.SemiBold))
    }
}
