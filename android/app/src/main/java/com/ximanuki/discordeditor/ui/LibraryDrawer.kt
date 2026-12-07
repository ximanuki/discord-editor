package com.ximanuki.discordeditor.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalDrawerSheet
import androidx.compose.material3.Text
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
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ximanuki.discordeditor.EditorController
import com.ximanuki.discordeditor.LibraryTab
import com.ximanuki.discordeditor.PendingDialog
import com.ximanuki.discordeditor.core.AnsiParser
import com.ximanuki.discordeditor.core.CharacterCounter
import com.ximanuki.discordeditor.core.LibraryEntry
import com.ximanuki.discordeditor.core.MarkdownParser
import java.time.format.DateTimeFormatter
import java.util.Locale

@Composable
fun LibraryDrawer(controller: EditorController, actions: PlatformActions, onClose: () -> Unit) {
    val focusManager = LocalFocusManager.current
    val keyboard = LocalSoftwareKeyboardController.current
    ModalDrawerSheet(
        modifier = Modifier.width(340.dp),
        drawerContainerColor = Chrome.surface,
        drawerShape = RoundedCornerShape(topEnd = 22.dp, bottomEnd = 22.dp),
    ) {
        Column(Modifier.fillMaxHeight().statusBarsPadding().navigationBarsPadding().imePadding()) {
            Row(Modifier.fillMaxWidth().padding(start = 18.dp, end = 10.dp, top = 14.dp, bottom = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    BasicText("下書き・定型文", style = TextStyle(color = Chrome.text, fontSize = 20.sp, fontWeight = FontWeight.Bold))
                    BasicText(
                        "library.json · Mac 版と共通の形式",
                        style = TextStyle(color = Chrome.textMuted, fontSize = 11.5.sp, fontFamily = FontFamily.Monospace),
                    )
                }
                Box(
                    Modifier.size(40.dp).clip(CircleShape).clickable(onClick = onClose).semantics { contentDescription = "閉じる" },
                    contentAlignment = Alignment.Center,
                ) { Icon(AppIcons.Close, null, tint = Chrome.textMuted, modifier = Modifier.size(20.dp)) }
            }
            Segmented(
                options = LibraryTab.entries.map { "${it.label}  ${controller.count(it.kind)}" },
                selected = controller.libraryTab.ordinal,
                onSelect = { controller.libraryTab = LibraryTab.entries[it] },
                modifier = Modifier.padding(horizontal = 16.dp, vertical = 10.dp).fillMaxWidth(),
                height = 36.dp,
            )
            SearchField(controller.libraryQuery, { controller.libraryQuery = it }, Modifier.padding(horizontal = 16.dp))
            Row(Modifier.padding(horizontal = 16.dp, vertical = 10.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                if (controller.libraryTab == LibraryTab.DRAFTS) {
                    SmallButton("+ 新規", filled = true) { controller.newDraft(); onClose() }
                    SmallButton("定型文から作成", icon = AppIcons.Template) { controller.libraryTab = LibraryTab.TEMPLATES }
                } else {
                    SmallButton("+ 新規定型文", filled = true) { controller.newTemplate() }
                    SmallButton("下書きに戻る") { controller.libraryTab = LibraryTab.DRAFTS }
                }
            }
            val entries = controller.visibleEntries()
            LazyColumn(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                if (entries.isEmpty()) {
                    item {
                        BasicText(
                            if (controller.libraryQuery.isBlank()) "まだありません" else "「${controller.libraryQuery}」に一致する項目はありません",
                            style = TextStyle(color = Chrome.textMuted, fontSize = 13.sp),
                            modifier = Modifier.padding(20.dp),
                        )
                    }
                }
                items(entries, key = { it.id }) { entry ->
                    EntryRow(entry, controller, active = entry.id == controller.activeId, onOpen = {
                        focusManager.clearFocus(force = true)
                        keyboard?.hide()
                        if (entry.kind == LibraryEntry.Kind.TEMPLATE) controller.createFromTemplate(entry.id) else controller.open(entry.id)
                        onClose()
                    })
                }
            }
            Hairline()
            Column(Modifier.padding(horizontal = 16.dp, vertical = 12.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    SmallButton("エクスポート", icon = AppIcons.Upload, modifier = Modifier.weight(1f), onClick = actions::exportLibrary)
                    SmallButton("インポート", icon = AppIcons.Download, modifier = Modifier.weight(1f), onClick = actions::importLibrary)
                }
                Spacer(Modifier.height(6.dp))
                BasicText(
                    "ファイルアプリ経由で Mac 版とやり取りできます。\n同じ ID の項目は、更新日時が新しい方を残します。",
                    // #8E8E93 on the #141416 drawer is ≈ 5.9:1 (the faint #5E5E64 was ≈ 2.9:1).
                    style = TextStyle(color = Chrome.textMuted, fontSize = 11.sp, lineHeight = 15.sp),
                )
            }
        }
    }
}

@Composable
private fun SearchField(value: String, onChange: (String) -> Unit, modifier: Modifier = Modifier) {
    val shape = RoundedCornerShape(12.dp)
    Row(
        modifier.fillMaxWidth().height(42.dp).clip(shape).background(Chrome.background).border(1.dp, Chrome.hairline, shape).padding(horizontal = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(AppIcons.Search, null, tint = Chrome.textMuted, modifier = Modifier.size(17.dp))
        Spacer(Modifier.width(8.dp))
        BasicTextField(
            value, onChange, singleLine = true,
            textStyle = TextStyle(color = Chrome.text, fontSize = 14.sp),
            cursorBrush = SolidColor(Chrome.blurple),
            modifier = Modifier.weight(1f).semantics { contentDescription = "検索" },
            decorationBox = { inner ->
                if (value.isEmpty()) BasicText("タイトル・本文・タグを検索", style = TextStyle(color = Chrome.textFaint, fontSize = 14.sp))
                inner()
            },
        )
    }
}

@Composable
private fun SmallButton(
    label: String,
    modifier: Modifier = Modifier,
    filled: Boolean = false,
    icon: ImageVector? = null,
    onClick: () -> Unit,
) {
    val shape = RoundedCornerShape(10.dp)
    Row(
        modifier
            .height(36.dp)
            .clip(shape)
            .background(if (filled) Chrome.blurple else Chrome.surfaceRaised)
            .border(1.dp, if (filled) Chrome.blurple else Chrome.hairline, shape)
            .clickable(onClick = onClick)
            .semantics { contentDescription = label }
            .padding(horizontal = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.Center,
    ) {
        if (icon != null) {
            Icon(icon, null, tint = Chrome.text, modifier = Modifier.size(16.dp))
            Spacer(Modifier.width(6.dp))
        }
        BasicText(label, style = TextStyle(color = if (filled) Color.White else Chrome.text, fontSize = 13.sp, fontWeight = FontWeight.SemiBold), maxLines = 1)
    }
}

/** First meaningful line without Markdown markers / ANSI escapes, for list snippets. */
private fun snippet(content: String): String {
    val firstBody = content.lines().map { it.trim() }.firstOrNull { it.isNotEmpty() && !it.startsWith("```") } ?: ""
    val plain = MarkdownParser.parse(AnsiParser.stripped(firstBody)).joinToString(" ") { block ->
        when (block) {
            is com.ximanuki.discordeditor.core.BlockNode.Heading -> block.inlines.joinToString("") { it.plainText }
            is com.ximanuki.discordeditor.core.BlockNode.Paragraph -> block.inlines.joinToString("") { it.plainText }
            is com.ximanuki.discordeditor.core.BlockNode.Subtext -> block.inlines.joinToString("") { it.plainText }
            is com.ximanuki.discordeditor.core.BlockNode.BulletItem -> block.inlines.joinToString("") { it.plainText }
            else -> firstBody
        }
    }
    return plain.ifBlank { "（空）" }
}

@Composable
private fun EntryRow(entry: LibraryEntry, controller: EditorController, active: Boolean, onOpen: () -> Unit) {
    var menu by remember { mutableStateOf(false) }
    val shape = RoundedCornerShape(14.dp)
    val zone = controller.zone
    Column(
        Modifier
            .padding(horizontal = 12.dp)
            .fillMaxWidth()
            .clip(shape)
            .background(if (active) Chrome.surfaceRaised else Color.Transparent)
            .border(1.dp, if (active) Chrome.blurple.copy(alpha = 0.55f) else Chrome.hairline, shape)
            .clickable(onClick = onOpen)
            .semantics { contentDescription = entry.title }
            .padding(start = 12.dp, end = 4.dp, top = 10.dp, bottom = 10.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            if (entry.pinned) {
                Icon(AppIcons.PinFilled, "ピン留め", tint = Chrome.nothingRed, modifier = Modifier.size(15.dp))
                Spacer(Modifier.width(5.dp))
            }
            BasicText(
                entry.title,
                style = TextStyle(color = Chrome.text, fontSize = 15.sp, fontWeight = FontWeight.SemiBold),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f),
            )
            Box {
                Box(
                    Modifier.size(32.dp).clip(CircleShape).clickable { menu = true }.semantics { contentDescription = "${entry.title} のメニュー" },
                    contentAlignment = Alignment.Center,
                ) { Icon(AppIcons.More, null, tint = Chrome.textMuted, modifier = Modifier.size(18.dp)) }
                DropdownMenu(menu, onDismissRequest = { menu = false }) {
                    if (entry.kind == LibraryEntry.Kind.TEMPLATE) {
                        DropdownMenuItem(text = { Text("この定型文から作成") }, onClick = { menu = false; controller.createFromTemplate(entry.id) })
                    }
                    DropdownMenuItem(text = { Text(if (entry.pinned) "ピン留めを外す" else "ピン留め") }, onClick = { menu = false; controller.togglePinned(entry.id) })
                    DropdownMenuItem(text = { Text("複製") }, onClick = { menu = false; controller.duplicate(entry.id) })
                    DropdownMenuItem(text = { Text("名前を変更") }, onClick = { menu = false; controller.dialog = PendingDialog.Rename(entry.id, entry.title) })
                    DropdownMenuItem(text = { Text("削除", color = Chrome.danger) }, onClick = { menu = false; controller.dialog = PendingDialog.Delete(entry.id, entry.title) })
                }
            }
        }
        BasicText(
            snippet(entry.content),
            style = TextStyle(color = Chrome.textMuted, fontSize = 12.5.sp),
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.padding(end = 10.dp),
        )
        Spacer(Modifier.height(5.dp))
        Row(verticalAlignment = Alignment.CenterVertically) {
            Meta(DateTimeFormatter.ofPattern("M/d H:mm", Locale.JAPAN).format(entry.updatedAt.atZone(zone)))
            Meta("${String.format(Locale.US, "%,d", CharacterCounter.count(entry.content))} 文字")
            entry.tags.take(2).forEach { Meta("#$it", highlight = true) }
        }
        if (active || entry.kind == LibraryEntry.Kind.TEMPLATE) {
            Spacer(Modifier.height(10.dp))
            Column(Modifier.padding(end = 8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                if (entry.kind == LibraryEntry.Kind.TEMPLATE) {
                    InlineAction(AppIcons.Template, "この定型文から作成", Modifier.fillMaxWidth(), primary = true) { onOpen() }
                } else {
                    // 2×2 grid: every target is 44dp tall with 8dp gutters.
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        InlineAction(
                            if (entry.pinned) AppIcons.PinFilled else AppIcons.Pin,
                            if (entry.pinned) "ピン解除" else "ピン留め",
                            Modifier.weight(1f),
                        ) { controller.togglePinned(entry.id) }
                        InlineAction(AppIcons.Duplicate, "複製", Modifier.weight(1f)) { controller.duplicate(entry.id) }
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        InlineAction(AppIcons.Edit, "名前変更", Modifier.weight(1f)) { controller.dialog = PendingDialog.Rename(entry.id, entry.title) }
                        InlineAction(AppIcons.Trash, "削除", Modifier.weight(1f), danger = true) { controller.dialog = PendingDialog.Delete(entry.id, entry.title) }
                    }
                }
            }
        }
    }
}

@Composable
private fun Meta(text: String, highlight: Boolean = false) {
    BasicText(
        text,
        style = TextStyle(color = if (highlight) Color(0xFFAAB2FF) else Chrome.textFaint, fontSize = 11.sp, fontFamily = if (highlight) null else FontFamily.Monospace),
        modifier = Modifier.padding(end = 10.dp),
    )
}

@Composable
private fun InlineAction(
    icon: ImageVector,
    label: String,
    modifier: Modifier = Modifier,
    primary: Boolean = false,
    danger: Boolean = false,
    onClick: () -> Unit,
) {
    val shape = RoundedCornerShape(10.dp)
    val tint = when {
        danger -> Chrome.dangerText
        primary -> Color.White
        else -> Chrome.text
    }
    Row(
        modifier
            .height(44.dp)
            .clip(shape)
            .background(
                when {
                    primary -> Chrome.blurple
                    danger -> Chrome.dangerSurface
                    else -> Chrome.background
                },
            )
            .border(
                1.dp,
                when {
                    primary -> Chrome.blurple
                    danger -> Chrome.dangerBorder
                    else -> Chrome.hairline
                },
                shape,
            )
            .clickable(onClick = onClick)
            .semantics { contentDescription = label }
            .padding(horizontal = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.Center,
    ) {
        Icon(icon, null, tint = tint, modifier = Modifier.size(17.dp))
        Spacer(Modifier.width(6.dp))
        BasicText(label, style = TextStyle(color = tint, fontSize = 13.5.sp, fontWeight = if (danger) FontWeight.SemiBold else FontWeight.Medium), maxLines = 1)
    }
}
