package com.ximanuki.discordeditor.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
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
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TimePicker
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.material3.rememberTimePickerState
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
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.DialogProperties
import com.ximanuki.discordeditor.AnsiPaletteState
import com.ximanuki.discordeditor.EditorController
import com.ximanuki.discordeditor.PendingDialog
import com.ximanuki.discordeditor.PreviewTheme
import com.ximanuki.discordeditor.SheetKind
import com.ximanuki.discordeditor.TimestampPickerState
import com.ximanuki.discordeditor.core.AnsiBackground
import com.ximanuki.discordeditor.core.AnsiForeground
import com.ximanuki.discordeditor.core.AnsiSpan
import com.ximanuki.discordeditor.core.AvatarPreset
import com.ximanuki.discordeditor.core.PreviewProfile
import com.ximanuki.discordeditor.core.DiscordTimestampFormatter
import com.ximanuki.discordeditor.core.LinkFormatter
import com.ximanuki.discordeditor.core.TimestampPreset
import com.ximanuki.discordeditor.core.TimestampStyle
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.util.Locale

/**
 * In-window bottom sheets (scrim + rounded panel). Kept inside the activity's composition rather than a separate
 * dialog window, so the IME, edge-to-edge insets and screenshot tests all see one consistent surface.
 */
@Composable
fun SheetHost(controller: EditorController, actions: PlatformActions = PlatformActions.None) {
    val sheet = controller.sheet
    AnimatedVisibility(sheet != null, enter = fadeIn(), exit = fadeOut()) {
        Box(
            Modifier
                .fillMaxSize()
                .background(Chrome.scrim)
                .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) { controller.sheet = null },
        )
    }
    Box(Modifier.fillMaxSize().statusBarsPadding(), contentAlignment = Alignment.BottomCenter) {
        AnimatedVisibility(
            sheet != null,
            enter = slideInVertically { it },
            exit = slideOutVertically { it },
        ) {
            BottomSheetPanel {
                when (sheet) {
                    SheetKind.ANSI -> AnsiSheet(controller)
                    SheetKind.TIMESTAMP -> TimestampSheet(controller)
                    SheetKind.PROFILE -> ProfileSheet(controller, actions)
                    null -> Unit
                }
            }
        }
    }
}

@Composable
private fun BottomSheetPanel(content: @Composable ColumnScope.() -> Unit) {
    val shape = RoundedCornerShape(topStart = 24.dp, topEnd = 24.dp)
    Column(
        Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(Chrome.surface)
            .border(1.dp, Chrome.hairline, shape)
            .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) {}
            .navigationBarsPadding()
            .imePadding()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 18.dp)
            .padding(bottom = 16.dp),
    ) {
        Box(Modifier.fillMaxWidth().padding(top = 10.dp, bottom = 6.dp), contentAlignment = Alignment.Center) {
            Box(Modifier.width(36.dp).height(4.dp).clip(CircleShape).background(Chrome.segmentSelected))
        }
        content()
    }
}

@Composable
private fun SheetHeader(title: String, subtitle: String, onClose: () -> Unit) {
    Row(Modifier.fillMaxWidth().padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            BasicText(title, style = TextStyle(color = Chrome.text, fontSize = 19.sp, fontWeight = FontWeight.Bold))
            Spacer(Modifier.height(2.dp))
            BasicText(subtitle, style = TextStyle(color = Chrome.textMuted, fontSize = 12.sp))
        }
        Box(
            Modifier.size(36.dp).clip(CircleShape).background(Chrome.surfaceRaised).clickable(onClick = onClose)
                .semantics { contentDescription = "閉じる" },
            contentAlignment = Alignment.Center,
        ) { Icon(AppIcons.Close, null, tint = Chrome.textMuted, modifier = Modifier.size(18.dp)) }
    }
}

@Composable
private fun SectionLabel(text: String, trailing: String? = null) {
    Row(Modifier.fillMaxWidth().padding(top = 14.dp, bottom = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        BasicText(text, style = TextStyle(color = Chrome.textMuted, fontSize = 11.5.sp, fontWeight = FontWeight.SemiBold, letterSpacing = 0.8.sp))
        if (trailing != null) {
            Spacer(Modifier.weight(1f))
            BasicText(trailing, style = TextStyle(color = Chrome.textMuted, fontSize = 11.sp))
        }
    }
}

@Composable
private fun PrimaryButton(label: String, modifier: Modifier = Modifier, enabled: Boolean = true, onClick: () -> Unit) {
    Box(
        modifier
            .fillMaxWidth()
            .height(50.dp)
            .clip(RoundedCornerShape(14.dp))
            .background(if (enabled) Chrome.blurple else Chrome.segmentSelected)
            .clickable(enabled = enabled, onClick = onClick)
            .semantics { contentDescription = label },
        contentAlignment = Alignment.Center,
    ) {
        BasicText(label, style = TextStyle(color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold))
    }
}

@Composable
private fun ToggleChip(label: String, selected: Boolean, style: TextStyle = TextStyle(), onClick: () -> Unit) {
    val shape = RoundedCornerShape(10.dp)
    Row(
        Modifier
            .height(36.dp)
            .clip(shape)
            .background(if (selected) Chrome.blurpleSoft else Chrome.surfaceRaised)
            .border(1.dp, if (selected) Chrome.blurple else Chrome.hairline, shape)
            .clickable(onClick = onClick)
            .semantics { contentDescription = label + if (selected) "（オン）" else "" }
            .padding(horizontal = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (selected) {
            Icon(AppIcons.Check, null, tint = Color(0xFFC9CDFB), modifier = Modifier.size(15.dp))
            Spacer(Modifier.width(5.dp))
        }
        BasicText(label, style = style.merge(TextStyle(color = if (selected) Color(0xFFE3E5FF) else Chrome.text, fontSize = 13.5.sp)))
    }
}

// MARK: - ANSI colour palette

@Composable
private fun AnsiSheet(controller: EditorController) {
    val palette = controller.ansiPalette
    fun update(transform: (AnsiPaletteState) -> AnsiPaletteState) { controller.ansiPalette = transform(controller.ansiPalette) }
    SheetHeader("ANSI カラー", "選択範囲を ansi コードブロックで色付けします", onClose = { controller.sheet = null })

    SectionLabel("文字色", palette.foreground?.let { "${it.japaneseName} · ${it.code}" } ?: "なし")
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
        AnsiForeground.entries.forEach { fg ->
            Swatch(Color(fg.color.argb), fg.japaneseName, selected = palette.foreground == fg, circle = true) {
                update { it.copy(foreground = if (it.foreground == fg) null else fg) }
            }
        }
    }
    SectionLabel("背景色", palette.background?.let { "${it.japaneseName} · ${it.code}" } ?: "なし")
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
        AnsiBackground.entries.forEach { bg ->
            Swatch(Color(bg.color.argb), bg.japaneseName, selected = palette.background == bg, circle = false) {
                update { it.copy(background = if (it.background == bg) null else bg) }
            }
        }
    }
    SectionLabel("スタイル")
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
        ToggleChip("太字", palette.bold, TextStyle(fontWeight = FontWeight.Bold)) { update { it.copy(bold = !it.bold) } }
        ToggleChip("下線", palette.underline, TextStyle(textDecoration = TextDecoration.Underline)) { update { it.copy(underline = !it.underline) } }
        Spacer(Modifier.weight(1f))
        BasicText(
            "リセット",
            style = TextStyle(color = Chrome.textMuted, fontSize = 13.sp),
            modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { controller.ansiPalette = AnsiPaletteState(null, null, false, false) }
                .padding(horizontal = 10.dp, vertical = 8.dp),
        )
    }

    val sample = controller.ansiSampleText
    SectionLabel(if (sample == EditorController.ANSI_SAMPLE) "プレビュー（サンプル）" else "プレビュー（選択中のテキスト）")
    val p = DiscordPalette.Dark
    val style = palette.style
    Column(
        Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .background(p.codeBackground)
            .border(1.dp, p.codeBorder, RoundedCornerShape(12.dp))
            .padding(14.dp),
    ) {
        BasicText(
            ansiAnnotated(listOf(AnsiSpan(sample, style)), p),
            style = TextStyle(fontFamily = FontFamily.Monospace, fontSize = 15.sp, lineHeight = 22.sp),
        )
        Spacer(Modifier.height(8.dp))
        BasicText(
            "${style.readableSequence}${sample}ESC[0m",
            style = TextStyle(color = Chrome.textMuted, fontFamily = FontFamily.Monospace, fontSize = 12.sp),
        )
    }
    Spacer(Modifier.height(16.dp))
    PrimaryButton("適用", onClick = controller::applyAnsi)
}

@Composable
private fun Swatch(
    color: Color,
    label: String,
    selected: Boolean,
    circle: Boolean,
    width: androidx.compose.ui.unit.Dp = 42.dp,
    /** 1 = normal; lower values quiet the selection ring and label (e.g. the colour is only a fallback). */
    selectionEmphasis: Float = 1f,
    onClick: () -> Unit,
) {
    val shape = if (circle) CircleShape else RoundedCornerShape(9.dp)
    Column(
        Modifier.width(width).clip(RoundedCornerShape(10.dp)).clickable(onClick = onClick).semantics { contentDescription = label },
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Box(
            Modifier
                .size(38.dp)
                .border(2.dp, if (selected) Color.White.copy(alpha = selectionEmphasis) else Color.Transparent, shape)
                .padding(4.dp)
                .clip(shape)
                .background(color)
                .border(1.dp, Color(0x33FFFFFF), shape),
        )
        Spacer(Modifier.height(4.dp))
        BasicText(
            label,
            style = TextStyle(
                color = if (selected) Chrome.text.copy(alpha = selectionEmphasis.coerceAtLeast(0.6f)) else Chrome.textMuted,
                fontSize = 10.sp,
                textAlign = TextAlign.Center,
            ),
            maxLines = 1,
        )
    }
}

// MARK: - Preview profile (name / avatar)

@Composable
private fun ProfileSheet(controller: EditorController, actions: PlatformActions) {
    SheetHeader("プレビューのプロフィール", "Discord の自分の表示名とアイコンに合わせられます", onClose = { controller.sheet = null })

    val p = if (controller.previewTheme == PreviewTheme.DARK) DiscordPalette.Dark else DiscordPalette.Light
    Row(
        Modifier
            .fillMaxWidth()
            .padding(top = 8.dp)
            .clip(RoundedCornerShape(12.dp))
            .background(p.background)
            .border(1.dp, Chrome.hairline, RoundedCornerShape(12.dp))
            .padding(horizontal = 14.dp, vertical = 12.dp)
            .semantics(mergeDescendants = true) { contentDescription = "ミニプレビュー：${controller.previewDisplayName}" },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        PreviewAvatar(controller.avatarImage, controller.avatarPreset, size = 42.dp)
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.Bottom) {
                BasicText(
                    controller.previewDisplayName,
                    style = TextStyle(color = p.username, fontSize = 15.sp, fontWeight = FontWeight.SemiBold),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
                Spacer(Modifier.width(8.dp))
                BasicText("今日 21:00", style = TextStyle(color = p.muted, fontSize = 11.5.sp), modifier = Modifier.padding(bottom = 1.dp))
            }
            Spacer(Modifier.height(2.dp))
            BasicText("こんにちは！", style = TextStyle(color = p.text, fontSize = 14.5.sp))
        }
    }

    SectionLabel("表示名", "${PreviewProfile.length(controller.profileName)} / ${PreviewProfile.MAX_NAME_LENGTH}")
    val fieldShape = RoundedCornerShape(12.dp)
    BasicTextField(
        value = controller.profileName,
        onValueChange = { controller.profileName = it },
        singleLine = true,
        textStyle = TextStyle(color = Chrome.text, fontSize = 15.sp),
        cursorBrush = SolidColor(Chrome.blurple),
        modifier = Modifier
            .fillMaxWidth()
            .height(48.dp)
            .clip(fieldShape)
            .background(Chrome.surfaceRaised)
            .border(1.dp, Chrome.hairline, fieldShape)
            .semantics { contentDescription = "表示名" },
        decorationBox = { inner ->
            Box(Modifier.fillMaxSize().padding(horizontal = 14.dp), contentAlignment = Alignment.CenterStart) {
                if (controller.profileName.isEmpty()) {
                    BasicText("${PreviewProfile.DEFAULT_NAME}（空なら既定）", style = TextStyle(color = Chrome.textFaint, fontSize = 15.sp))
                }
                inner()
            }
        },
    )

    SectionLabel("アイコンの色", if (controller.avatarImage != null) "画像を表示中" else "${controller.avatarPreset.label} · ${controller.avatarPreset.hexString}")
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
        AvatarPreset.entries.forEach { preset ->
            Swatch(Color(0xFF000000 or preset.hex.toLong()), preset.label, selected = controller.avatarPreset == preset, circle = true, width = 54.dp,
                selectionEmphasis = if (controller.avatarImage != null) 0.45f else 1f,
            ) {
                controller.avatarPreset = preset
            }
        }
    }

    SectionLabel("画像")
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
        FieldButton(AppIcons.Photo, if (controller.avatarImage == null) "画像を選ぶ" else "画像を変える", Modifier.weight(1f), centered = true) {
            actions.pickPreviewAvatar()
        }
        if (controller.avatarImage != null) {
            Box(
                Modifier
                    .height(48.dp)
                    .clip(RoundedCornerShape(12.dp))
                    .border(1.dp, Chrome.dangerBorder, RoundedCornerShape(12.dp))
                    .background(Chrome.dangerSurface)
                    .clickable(onClick = controller::clearAvatar)
                    .semantics { contentDescription = "画像を外す" }
                    .padding(horizontal = 16.dp),
                contentAlignment = Alignment.Center,
            ) {
                BasicText("画像を外す", style = TextStyle(color = Chrome.dangerText, fontSize = 14.sp, fontWeight = FontWeight.SemiBold))
            }
        }
    }
    Spacer(Modifier.height(6.dp))
    BasicText(
        if (controller.isDemo) "デモ中は画像・名前を保存しません" else "画像は 256×256 に切り抜いてこの端末にだけ保存します",
        style = TextStyle(color = Chrome.textMuted, fontSize = 11.5.sp),
    )

    Spacer(Modifier.height(16.dp))
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
        val canReset = !controller.profileIsDefault
        Box(
            Modifier
                .height(50.dp)
                .clip(RoundedCornerShape(14.dp))
                .border(1.dp, Chrome.hairline, RoundedCornerShape(14.dp))
                .clickable(enabled = canReset, onClick = controller::resetProfile)
                .semantics { contentDescription = "初期値に戻す" }
                .padding(horizontal = 16.dp),
            contentAlignment = Alignment.Center,
        ) {
            BasicText("初期値に戻す", style = TextStyle(color = if (canReset) Chrome.text else Chrome.textFaint, fontSize = 14.sp, fontWeight = FontWeight.Medium))
        }
        PrimaryButton("完了", Modifier.weight(1f)) { controller.sheet = null }
    }
}

// MARK: - Discord timestamp picker

@Composable
private fun TimestampSheet(controller: EditorController) {
    val picker = controller.timestampPicker
    val zone = controller.zone
    val now = controller.clock()
    val local = picker.instant.atZone(zone)
    var showDate by remember { mutableStateOf(false) }
    var showTime by remember { mutableStateOf(false) }

    SheetHeader("日時スタンプ", "見る人のタイムゾーンで表示される <t:…> を挿入", onClose = { controller.sheet = null })
    SectionLabel("日付と時刻")
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        FieldButton(AppIcons.Calendar, DateTimeFormatter.ofPattern("yyyy年M月d日（E）", Locale.JAPAN).format(local), Modifier.weight(1.45f)) { showDate = true }
        FieldButton(AppIcons.Clock, DateTimeFormatter.ofPattern("H:mm", Locale.JAPAN).format(local), Modifier.weight(1f)) { showTime = true }
    }
    Spacer(Modifier.height(10.dp))
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        TimestampPreset.entries.forEach { preset ->
            val target = preset.date(now, zone)
            ToggleChip(preset.label, selected = picker.instant == target) {
                controller.timestampPicker = picker.copy(instant = target)
            }
        }
    }
    SectionLabel("表示形式", "Discord 公式の 7 種類")
    val chipStyle = TextStyle(color = DiscordPalette.Dark.chipText, fontSize = 13.sp, fontWeight = FontWeight.Medium)
    Column(
        Modifier.clip(RoundedCornerShape(14.dp)).background(Chrome.background).border(1.dp, Chrome.hairline, RoundedCornerShape(14.dp)),
    ) {
        TimestampStyle.pickerOrder.forEachIndexed { index, style ->
            val selected = picker.style == style
            if (index > 0) Hairline()
            Row(
                Modifier
                    .fillMaxWidth()
                    .heightIn(min = 46.dp)
                    .background(if (selected) Chrome.blurpleSoft else Color.Transparent)
                    .clickable { controller.timestampPicker = picker.copy(style = style) }
                    .semantics { contentDescription = "${style.code} ${style.japaneseLabel}" }
                    .padding(horizontal = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Box(
                    Modifier.size(18.dp).clip(CircleShape)
                        .border(2.dp, if (selected) Chrome.blurple else Chrome.textFaint, CircleShape)
                        .padding(4.dp).clip(CircleShape).background(if (selected) Chrome.blurple else Color.Transparent),
                )
                Spacer(Modifier.width(10.dp))
                Box(
                    Modifier.size(24.dp).clip(RoundedCornerShape(6.dp)).background(Chrome.surfaceRaised),
                    contentAlignment = Alignment.Center,
                ) {
                    BasicText(style.code, style = TextStyle(color = Chrome.text, fontFamily = FontFamily.Monospace, fontSize = 13.sp, fontWeight = FontWeight.Bold))
                }
                Spacer(Modifier.width(10.dp))
                BasicText(style.japaneseLabel, style = TextStyle(color = Chrome.text, fontSize = 14.sp), modifier = Modifier.weight(1f))
                val label = DiscordTimestampFormatter.format(picker.unix, style, now, zone)
                Box(
                    Modifier.clip(RoundedCornerShape(4.dp)).background(DiscordPalette.Dark.chip).padding(horizontal = 7.dp, vertical = 3.dp),
                ) { BasicText(label, style = chipStyle, maxLines = 1) }
            }
        }
    }
    SectionLabel("挿入されるタグ", DiscordTimestampFormatter.tooltip(picker.unix, zone))
    Box(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).background(Chrome.background)
            .border(1.dp, Chrome.hairline, RoundedCornerShape(10.dp)).padding(horizontal = 12.dp, vertical = 10.dp),
    ) {
        BasicText(picker.tag, style = TextStyle(color = Color(0xFF5FB3F9), fontFamily = FontFamily.Monospace, fontSize = 14.sp))
    }
    Spacer(Modifier.height(16.dp))
    PrimaryButton("挿入", onClick = controller::insertTimestamp)

    if (showDate) DatePickDialog(picker, controller, onDismiss = { showDate = false })
    if (showTime) TimePickDialog(picker, controller, onDismiss = { showTime = false })
}

@Composable
private fun FieldButton(icon: ImageVector, text: String, modifier: Modifier = Modifier, centered: Boolean = false, onClick: () -> Unit) {
    val shape = RoundedCornerShape(12.dp)
    Row(
        modifier
            .height(48.dp)
            .clip(shape)
            .background(Chrome.surfaceRaised)
            .border(1.dp, Chrome.hairline, shape)
            .clickable(onClick = onClick)
            .semantics { contentDescription = text }
            .padding(horizontal = 12.dp),
        horizontalArrangement = if (centered) Arrangement.Center else Arrangement.Start,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(icon, null, tint = if (centered) Chrome.text else Chrome.textMuted, modifier = Modifier.size(18.dp))
        Spacer(Modifier.width(8.dp))
        BasicText(text, style = TextStyle(color = Chrome.text, fontSize = 15.sp, fontWeight = FontWeight.Medium), maxLines = 1)
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun DatePickDialog(picker: TimestampPickerState, controller: EditorController, onDismiss: () -> Unit) {
    val local = picker.instant.atZone(controller.zone)
    val state = rememberDatePickerState(initialSelectedDateMillis = local.toLocalDate().atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli())
    DatePickerDialog(
        onDismissRequest = onDismiss,
        confirmButton = {
            TextButton(onClick = {
                state.selectedDateMillis?.let { millis ->
                    val date = Instant.ofEpochMilli(millis).atZone(ZoneOffset.UTC).toLocalDate()
                    controller.timestampPicker = picker.copy(instant = date.atTime(local.toLocalTime()).atZone(controller.zone).toInstant())
                }
                onDismiss()
            }) { Text("OK") }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("キャンセル") } },
    ) { DatePicker(state) }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun TimePickDialog(picker: TimestampPickerState, controller: EditorController, onDismiss: () -> Unit) {
    val local = picker.instant.atZone(controller.zone)
    val state = rememberTimePickerState(local.hour, local.minute, is24Hour = true)
    AlertDialog(
        onDismissRequest = onDismiss,
        confirmButton = {
            TextButton(onClick = {
                val date: LocalDate = local.toLocalDate()
                controller.timestampPicker = picker.copy(instant = date.atTime(LocalTime.of(state.hour, state.minute)).atZone(controller.zone).toInstant())
                onDismiss()
            }) { Text("OK") }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("キャンセル") } },
        text = { TimePicker(state) },
    )
}

// MARK: - Dialogs (link, rename, delete)

/** Keeps dialogs off the screen edges: ≥ 24dp side margins, capped at 360dp wide. */
private val DialogInsetModifier = Modifier.fillMaxWidth().padding(horizontal = 24.dp).widthIn(max = 360.dp)

@Composable
fun DialogHost(controller: EditorController) {
    when (val dialog = controller.dialog) {
        is PendingDialog.Link -> LinkDialog(dialog, controller)
        is PendingDialog.Rename -> {
            var title by remember(dialog) { mutableStateOf(dialog.current) }
            AlertDialog(
                onDismissRequest = { controller.dialog = null },
                properties = DialogProperties(usePlatformDefaultWidth = false),
                modifier = DialogInsetModifier,
                title = { Text("名前を変更") },
                text = { OutlinedTextField(title, { title = it }, singleLine = true, label = { Text("タイトル") }) },
                confirmButton = { TextButton(onClick = { controller.rename(dialog.id, title) }, enabled = title.isNotBlank()) { Text("変更") } },
                dismissButton = { TextButton(onClick = { controller.dialog = null }) { Text("キャンセル") } },
            )
        }
        is PendingDialog.Delete -> AlertDialog(
            onDismissRequest = { controller.dialog = null },
            properties = DialogProperties(usePlatformDefaultWidth = false),
            modifier = DialogInsetModifier,
            title = { Text("削除しますか？") },
            text = { Text("「${dialog.title}」を削除します。\nこの操作は取り消せません。") },
            confirmButton = {
                Button(
                    onClick = { controller.delete(dialog.id) },
                    colors = ButtonDefaults.buttonColors(containerColor = Chrome.dangerFill, contentColor = Color.White),
                    shape = RoundedCornerShape(10.dp),
                ) { Text("削除", fontWeight = FontWeight.Bold) }
            },
            dismissButton = {
                TextButton(
                    onClick = { controller.dialog = null },
                    colors = ButtonDefaults.textButtonColors(contentColor = Color(0xFFC7C7CC)),
                ) { Text("キャンセル") }
            },
        )
        null -> Unit
    }
}

@Composable
private fun LinkDialog(dialog: PendingDialog.Link, controller: EditorController) {
    var label by remember(dialog) { mutableStateOf(dialog.label) }
    var url by remember(dialog) { mutableStateOf(dialog.url) }
    val valid = LinkFormatter.isWebUrl(url)
    AlertDialog(
        onDismissRequest = { controller.dialog = null },
        properties = DialogProperties(usePlatformDefaultWidth = false),
        modifier = DialogInsetModifier,
        title = { Text(if (dialog.editing) "リンクを編集" else "リンクを挿入") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                OutlinedTextField(label, { label = it }, singleLine = true, label = { Text("表示テキスト") })
                OutlinedTextField(
                    url, { url = it }, singleLine = true, label = { Text("URL（http / https）") },
                    isError = url.isNotEmpty() && !valid,
                    supportingText = {
                        Text(
                            when {
                                url.isEmpty() -> "クリップボードに URL があれば自動で入ります"
                                valid -> "[${label.ifBlank { url }}]($url)"
                                else -> "http:// か https:// で始まる URL を入力してください"
                            },
                        )
                    },
                )
            }
        },
        confirmButton = { TextButton(onClick = { controller.commitLink(label, url) }, enabled = valid) { Text(if (dialog.editing) "更新" else "挿入") } },
        dismissButton = {
            Row {
                if (dialog.editing) TextButton(onClick = controller::unlink) { Text("リンク解除") }
                TextButton(onClick = { controller.dialog = null }) { Text("キャンセル") }
            }
        },
    )
}
