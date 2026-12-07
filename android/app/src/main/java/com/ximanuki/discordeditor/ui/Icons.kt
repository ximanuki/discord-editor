package com.ximanuki.discordeditor.ui

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.PathBuilder
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.unit.dp

/** A tiny, dependency-free outline icon set (24dp grid, 1.8dp strokes). */
object AppIcons {
    private fun icon(name: String, block: PathBuilder.() -> Unit): ImageVector =
        ImageVector.Builder(name, 24.dp, 24.dp, 24f, 24f).apply {
            path(
                stroke = SolidColor(Color.Black),
                strokeLineWidth = 1.8f,
                strokeLineCap = StrokeCap.Round,
                strokeLineJoin = StrokeJoin.Round,
                pathBuilder = block,
            )
        }.build()

    private fun filled(
        name: String,
        fillType: PathFillType = PathFillType.NonZero,
        block: PathBuilder.() -> Unit,
    ): ImageVector =
        ImageVector.Builder(name, 24.dp, 24.dp, 24f, 24f).apply {
            path(fill = SolidColor(Color.Black), pathFillType = fillType, pathBuilder = block)
        }.build()

    val ChevronRight = icon("chevronRight") { moveTo(9f, 6f); lineTo(15f, 12f); lineTo(9f, 18f) }
    val Menu = icon("menu") { moveTo(4f, 7f); lineTo(20f, 7f); moveTo(4f, 12f); lineTo(20f, 12f); moveTo(4f, 17f); lineTo(14f, 17f) }
    val Close = icon("close") { moveTo(6f, 6f); lineTo(18f, 18f); moveTo(18f, 6f); lineTo(6f, 18f) }
    val Plus = icon("plus") { moveTo(12f, 5f); lineTo(12f, 19f); moveTo(5f, 12f); lineTo(19f, 12f) }
    val Search = icon("search") {
        moveTo(10.5f, 4f); arcTo(6.5f, 6.5f, 0f, true, true, 10.49f, 4f); close()
        moveTo(15.5f, 15.5f); lineTo(20f, 20f)
    }
    val Pin = icon("pin") {
        moveTo(9f, 4f); lineTo(15f, 4f); moveTo(10f, 4f); lineTo(10f, 10f); lineTo(7f, 14f); lineTo(17f, 14f); lineTo(14f, 10f); lineTo(14f, 4f)
        moveTo(12f, 14f); lineTo(12f, 20f)
    }
    val PinFilled = filled("pinFilled") {
        moveTo(8.5f, 3f); lineTo(15.5f, 3f); lineTo(15.5f, 5f); lineTo(14.5f, 5f); lineTo(14.5f, 9.6f); lineTo(17.8f, 14.6f)
        lineTo(12.9f, 14.6f); lineTo(12.9f, 21f); lineTo(11.1f, 21f); lineTo(11.1f, 14.6f); lineTo(6.2f, 14.6f); lineTo(9.5f, 9.6f)
        lineTo(9.5f, 5f); lineTo(8.5f, 5f); close()
    }
    /** Speech bubble with two message lines knocked out (counterpart of SF Symbols `text.bubble.fill`). */
    val ChatBubble = filled("chatBubble", PathFillType.EvenOdd) {
        moveTo(7f, 4f); lineTo(17f, 4f); arcTo(4f, 4f, 0f, false, true, 21f, 8f); lineTo(21f, 13f)
        arcTo(4f, 4f, 0f, false, true, 17f, 17f); lineTo(11.5f, 17f); lineTo(7f, 20.5f); lineTo(7f, 17f)
        arcTo(4f, 4f, 0f, false, true, 3f, 13f); lineTo(3f, 8f); arcTo(4f, 4f, 0f, false, true, 7f, 4f); close()
        moveTo(7.8f, 8.2f); lineTo(16.2f, 8.2f); arcTo(0.8f, 0.8f, 0f, false, true, 16.2f, 9.8f)
        lineTo(7.8f, 9.8f); arcTo(0.8f, 0.8f, 0f, false, true, 7.8f, 8.2f); close()
        moveTo(7.8f, 11.2f); lineTo(13.2f, 11.2f); arcTo(0.8f, 0.8f, 0f, false, true, 13.2f, 12.8f)
        lineTo(7.8f, 12.8f); arcTo(0.8f, 0.8f, 0f, false, true, 7.8f, 11.2f); close()
    }
    val Copy = icon("copy") {
        moveTo(9f, 9f); lineTo(19f, 9f); lineTo(19f, 20f); lineTo(9f, 20f); close()
        moveTo(15f, 9f); lineTo(15f, 5f); lineTo(5f, 5f); lineTo(5f, 16f); lineTo(9f, 16f)
    }
    val Share = icon("share") {
        moveTo(12f, 15f); lineTo(12f, 4f); moveTo(8f, 8f); lineTo(12f, 4f); lineTo(16f, 8f)
        moveTo(6f, 12f); lineTo(5f, 12f); lineTo(5f, 20f); lineTo(19f, 20f); lineTo(19f, 12f); lineTo(18f, 12f)
    }
    val More = filled("more") {
        moveTo(6f, 10.5f); arcTo(1.5f, 1.5f, 0f, true, true, 5.99f, 10.5f); close()
        moveTo(12f, 10.5f); arcTo(1.5f, 1.5f, 0f, true, true, 11.99f, 10.5f); close()
        moveTo(18f, 10.5f); arcTo(1.5f, 1.5f, 0f, true, true, 17.99f, 10.5f); close()
    }
    val Calendar = icon("calendar") {
        moveTo(4f, 6f); lineTo(20f, 6f); lineTo(20f, 20f); lineTo(4f, 20f); close()
        moveTo(4f, 10f); lineTo(20f, 10f); moveTo(8f, 3f); lineTo(8f, 7f); moveTo(16f, 3f); lineTo(16f, 7f)
    }
    val Clock = icon("clock") {
        moveTo(12f, 3.5f); arcTo(8.5f, 8.5f, 0f, true, true, 11.99f, 3.5f); close()
        moveTo(12f, 7.5f); lineTo(12f, 12f); lineTo(15f, 14f)
    }
    val Upload = icon("upload") {
        moveTo(12f, 15f); lineTo(12f, 4f); moveTo(8f, 8f); lineTo(12f, 4f); lineTo(16f, 8f); moveTo(5f, 19f); lineTo(19f, 19f)
    }
    val Download = icon("download") {
        moveTo(12f, 4f); lineTo(12f, 15f); moveTo(8f, 11f); lineTo(12f, 15f); lineTo(16f, 11f); moveTo(5f, 19f); lineTo(19f, 19f)
    }
    val Template = icon("template") {
        moveTo(5f, 4f); lineTo(19f, 4f); lineTo(19f, 20f); lineTo(5f, 20f); close()
        moveTo(8f, 8f); lineTo(16f, 8f); moveTo(8f, 12f); lineTo(16f, 12f); moveTo(8f, 16f); lineTo(12f, 16f)
    }
    val Edit = icon("edit") { moveTo(5f, 19f); lineTo(5f, 15.5f); lineTo(15.5f, 5f); lineTo(19f, 8.5f); lineTo(8.5f, 19f); close() }
    val Trash = icon("trash") {
        moveTo(4f, 7f); lineTo(20f, 7f); moveTo(9f, 7f); lineTo(9f, 4f); lineTo(15f, 4f); lineTo(15f, 7f)
        moveTo(6f, 7f); lineTo(7f, 20f); lineTo(17f, 20f); lineTo(18f, 7f)
    }
    val Duplicate = icon("duplicate") {
        moveTo(8f, 8f); lineTo(19f, 8f); lineTo(19f, 19f); lineTo(8f, 19f); close()
        moveTo(5f, 15f); lineTo(5f, 5f); lineTo(15f, 5f); moveTo(13.5f, 11f); lineTo(13.5f, 16f); moveTo(11f, 13.5f); lineTo(16f, 13.5f)
    }
    val Photo = icon("photo") {
        moveTo(5f, 5f); lineTo(19f, 5f); lineTo(19f, 19f); lineTo(5f, 19f); close()
        moveTo(5f, 16f); lineTo(9.5f, 11.5f); lineTo(13f, 15f); lineTo(15f, 13f); lineTo(19f, 17f)
        moveTo(15.5f, 8.5f); arcTo(1.2f, 1.2f, 0f, true, true, 15.49f, 8.5f)
    }
    val Check = icon("check") { moveTo(5f, 12.5f); lineTo(10f, 17f); lineTo(19f, 7f) }
}
