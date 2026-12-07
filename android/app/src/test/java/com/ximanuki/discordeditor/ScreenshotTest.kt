package com.ximanuki.discordeditor

import android.view.ViewGroup
import androidx.activity.ComponentActivity
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.graphics.Insets
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.github.takahirom.roborazzi.ExperimentalRoborazziApi
import com.github.takahirom.roborazzi.captureRoboImage
import com.github.takahirom.roborazzi.captureScreenRoboImage
import com.ximanuki.discordeditor.ui.DiscordEditorTheme
import com.ximanuki.discordeditor.ui.EditorScreen
import com.ximanuki.discordeditor.ui.PlatformActions
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.io.File
import kotlin.math.roundToInt

/**
 * 412×915dp portrait device captures of the demo state, written to `android/verify/`.
 * Real system-bar insets (status 36dp incl. the punch hole, gesture bar 24dp) are dispatched to the window and a
 * mock status / gesture bar is drawn inside them, so the images prove the UI clears both bars.
 */
@OptIn(ExperimentalRoborazziApi::class)
@RunWith(AndroidJUnit4::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h915dp-port-420dpi")
class ScreenshotTest {
    @get:Rule
    val compose = createAndroidComposeRule<ComponentActivity>()

    private fun shoot(name: String, focus: Boolean = false, wholeScreen: Boolean = false, setup: EditorController.() -> Unit = {}) {
        val controller = EditorController.demo().apply(setup)
        compose.setContent {
            DiscordEditorTheme {
                Box(Modifier.fillMaxSize()) {
                    EditorScreen(controller, PlatformActions.None, autoFocusEditor = focus)
                    MockSystemBars()
                }
            }
        }
        compose.runOnUiThread {
            val activity = compose.activity
            WindowCompat.setDecorFitsSystemWindows(activity.window, false)
            val density = activity.resources.displayMetrics.density
            fun px(dp: Int) = (dp * density).roundToInt()
            val insets = WindowInsetsCompat.Builder()
                .setInsets(WindowInsetsCompat.Type.statusBars(), Insets.of(0, px(STATUS_DP), 0, 0))
                .setInsets(WindowInsetsCompat.Type.navigationBars(), Insets.of(0, 0, 0, px(NAV_DP)))
                .setVisible(WindowInsetsCompat.Type.statusBars(), true)
                .setVisible(WindowInsetsCompat.Type.navigationBars(), true)
                .build()
            val content = activity.findViewById<ViewGroup>(android.R.id.content)
            ViewCompat.dispatchApplyWindowInsets(content.getChildAt(0), insets)
        }
        compose.waitForIdle()
        compose.mainClock.advanceTimeBy(1_000)
        compose.waitForIdle()
        val dir = File(System.getProperty("verify.dir") ?: "build/verify").apply { mkdirs() }
        val out = File(dir, name)
        if (wholeScreen) {
            // Dialogs live in their own window; capture every window composited.
            captureScreenRoboImage(out.absolutePath)
        } else {
            compose.onRoot().captureRoboImage(out.absolutePath)
        }
        assertTrue("$name was not written", out.length() > 10_000)
    }

    @Test fun editorSplitPortrait() = shoot("editor-split-portrait.png", focus = true)

    @Test fun ansiSheet() = shoot("ansi-sheet.png") { openAnsiSheet() }

    @Test fun timestampSheet() = shoot("timestamp-sheet.png") { sheet = SheetKind.TIMESTAMP }

    @Test fun libraryDrawer() = shoot("library-drawer.png") { drawerOpen = true }

    @Test fun deleteDialog() = shoot("delete-dialog.png", wholeScreen = true) {
        val entry = activeEntry ?: error("demo has an active entry")
        dialog = PendingDialog.Delete(entry.id, entry.title)
    }

    @Test fun profileSheet() = shoot("profile-sheet.png") {
        profileName = "Alex"
        avatarPreset = com.ximanuki.discordeditor.core.AvatarPreset.GREEN
        showAvatar(prepareAvatar(sampleAvatarPng()))
        openProfileSheet()
    }

    @Test fun profileSheetPreset() = shoot("profile-sheet-preset.png") {
        profileName = "Alex"
        avatarPreset = com.ximanuki.discordeditor.core.AvatarPreset.GOLD
        openProfileSheet()
    }

    /** A 640×420 "photo" (sky gradient + sun + hill) so the centre crop and circle clip are visible. */
    private fun sampleAvatarPng(): ByteArray {
        val bmp = android.graphics.Bitmap.createBitmap(640, 420, android.graphics.Bitmap.Config.ARGB_8888)
        val canvas = android.graphics.Canvas(bmp)
        val paint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG)
        paint.shader = android.graphics.LinearGradient(0f, 0f, 0f, 420f, 0xFFFF9A62.toInt(), 0xFF7A4DD8.toInt(), android.graphics.Shader.TileMode.CLAMP)
        canvas.drawRect(0f, 0f, 640f, 420f, paint)
        paint.shader = null
        paint.color = 0xFFFFE08A.toInt()
        canvas.drawCircle(320f, 190f, 70f, paint)
        paint.color = 0xFF2E3A59.toInt()
        canvas.drawOval(android.graphics.RectF(60f, 280f, 580f, 560f), paint)
        return java.io.ByteArrayOutputStream().use { bmp.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it); it.toByteArray() }
    }

    private companion object {
        const val STATUS_DP = 36
        const val NAV_DP = 24
    }
}

/** Stand-in for an Android status bar (clock, punch-hole camera, signal, Wi-Fi, battery) and the gesture handle. */
@androidx.compose.runtime.Composable
private fun MockSystemBars() {
    val ink = Color(0xFFE8E8EA)
    Box(Modifier.fillMaxSize()) {
        Box(Modifier.fillMaxWidth().height(36.dp).align(Alignment.TopCenter)) {
            BasicText(
                "21:00",
                style = TextStyle(color = ink, fontSize = 13.sp, fontWeight = FontWeight.SemiBold),
                modifier = Modifier.align(Alignment.CenterStart).padding(start = 22.dp),
            )
            Box(Modifier.align(Alignment.Center).size(14.dp).clip(CircleShape).background(Color.Black))
            Row(Modifier.align(Alignment.CenterEnd).padding(end = 20.dp), verticalAlignment = Alignment.CenterVertically) {
                MockStatusIcons(ink)
            }
        }
        Box(Modifier.fillMaxWidth().height(24.dp).align(Alignment.BottomCenter), contentAlignment = Alignment.Center) {
            Box(Modifier.size(width = 108.dp, height = 4.dp).clip(RoundedCornerShape(2.dp)).background(ink.copy(alpha = 0.85f)))
        }
    }
}

/** Android-style status icons: 4 ascending signal bars, a Wi-Fi fan, and a battery with terminal and charge level. */
@androidx.compose.runtime.Composable
private fun MockStatusIcons(ink: Color) {
    // Signal: four ascending rounded bars.
    Canvas(Modifier.size(width = 15.dp, height = 12.dp)) {
        val barW = size.width / 5.2f
        val gap = (size.width - barW * 4) / 3
        for (i in 0 until 4) {
            val h = size.height * (0.34f + 0.22f * i)
            drawRoundRect(
                color = ink,
                topLeft = Offset(i * (barW + gap), size.height - h),
                size = Size(barW, h),
                cornerRadius = CornerRadius(barW * 0.3f),
            )
        }
    }
    Spacer(Modifier.width(6.dp))
    // Wi-Fi: three concentric arcs plus a dot, fanning up from the bottom centre.
    Canvas(Modifier.size(width = 16.dp, height = 12.dp)) {
        val stroke = size.height * 0.15f
        val origin = Offset(size.width / 2, size.height - stroke * 0.6f)
        for (i in 1..3) {
            val r = size.height * (0.30f * i) - stroke * 0.2f
            drawArc(
                color = ink,
                startAngle = 225f,
                sweepAngle = 90f,
                useCenter = false,
                topLeft = Offset(origin.x - r, origin.y - r),
                size = Size(r * 2, r * 2),
                style = Stroke(width = stroke, cap = StrokeCap.Round),
            )
        }
        drawCircle(color = ink, radius = stroke * 0.75f, center = origin)
    }
    Spacer(Modifier.width(6.dp))
    // Battery: outlined body, terminal nub, and a ~80% charge bar.
    Canvas(Modifier.size(width = 23.dp, height = 12.dp)) {
        val stroke = 1.2.dp.toPx()
        val nubW = 2.dp.toPx()
        val bodyW = size.width - nubW - 1.dp.toPx()
        drawRoundRect(
            color = ink,
            topLeft = Offset(stroke / 2, stroke / 2),
            size = Size(bodyW - stroke, size.height - stroke),
            cornerRadius = CornerRadius(3.dp.toPx()),
            style = Stroke(width = stroke),
        )
        val inset = stroke + 1.4.dp.toPx()
        val fullW = bodyW - inset * 2
        drawRoundRect(
            color = ink,
            topLeft = Offset(inset, inset),
            size = Size(fullW * 0.8f, size.height - inset * 2),
            cornerRadius = CornerRadius(1.5.dp.toPx()),
        )
        val nubH = size.height * 0.36f
        drawRoundRect(
            color = ink,
            topLeft = Offset(size.width - nubW, (size.height - nubH) / 2),
            size = Size(nubW, nubH),
            cornerRadius = CornerRadius(1.dp.toPx()),
        )
    }
}
