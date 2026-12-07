package com.ximanuki.discordeditor

import android.content.ContentResolver
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.net.Uri
import android.os.Build
import androidx.annotation.RequiresApi
import androidx.core.graphics.scale
import com.ximanuki.discordeditor.core.PreviewProfile
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Decodes a picked image safely (bounded size, EXIF rotation on API 28+), crops the centre square and encodes a
 * 256×256 PNG. Every entry point returns null instead of throwing (broken files, bad URIs, OOM).
 */
object AvatarImages {
    private const val SIDE = PreviewProfile.AVATAR_PIXEL_SIZE

    /** Normalises an image picked through the Storage Access Framework. */
    fun normalize(resolver: ContentResolver, uri: Uri): ByteArray? = guarded {
        val bitmap = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            decodeWithImageDecoder(ImageDecoder.createSource(resolver, uri))
                ?: decodeWithBitmapFactory { resolver.openInputStream(uri)?.use { s -> it(s) } }
        } else {
            decodeWithBitmapFactory { resolver.openInputStream(uri)?.use { s -> it(s) } }
        }
        bitmap?.let(::squarePng)
    }

    /** Normalises raw image bytes (tests, and the saved file on load). */
    fun normalize(bytes: ByteArray): ByteArray? = guarded {
        if (bytes.isEmpty()) return@guarded null
        val bitmap = (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) decodeWithImageDecoder(ImageDecoder.createSource(ByteBuffer.wrap(bytes))) else null)
            ?: decodeWithBitmapFactory { it(bytes.inputStream()) }
        bitmap?.let(::squarePng)
    }

    /** The API 26–27 path (`BitmapFactory` + `inSampleSize`), callable on any API level for tests. */
    internal fun normalizeWithBitmapFactory(bytes: ByteArray): ByteArray? = guarded {
        if (bytes.isEmpty()) return@guarded null
        decodeWithBitmapFactory { it(bytes.inputStream()) }?.let(::squarePng)
    }

    /** Decodes an already normalised PNG for display; null when unreadable. */
    fun decodePng(bytes: ByteArray?): Bitmap? = guarded {
        if (bytes == null || bytes.isEmpty()) return@guarded null
        val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts)
        if (opts.outWidth <= 0 || opts.outHeight <= 0 || opts.outWidth > 2048 || opts.outHeight > 2048) return@guarded null
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
    }

    private inline fun <T> guarded(block: () -> T?): T? = try {
        block()
    } catch (_: OutOfMemoryError) {
        null
    } catch (_: Exception) {
        null
    }

    /** API 28+: target-size decode (short side ≈ 256 px) with EXIF orientation applied by the platform. */
    @RequiresApi(Build.VERSION_CODES.P)
    private fun decodeWithImageDecoder(source: ImageDecoder.Source): Bitmap? = runCatching {
        ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
            val w = info.size.width
            val h = info.size.height
            if (w > 0 && h > 0) {
                val scale = min(1.0, SIDE.toDouble() / min(w, h))
                decoder.setTargetSize(max(1, (w * scale).roundToInt()), max(1, (h * scale).roundToInt()))
            }
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            decoder.isMutableRequired = false
        }
    }.getOrNull()

    /** API 26–27 (and fallback): bounds pass, then a power-of-two `inSampleSize` decode. */
    private fun decodeWithBitmapFactory(open: ((java.io.InputStream) -> Bitmap?) -> Bitmap?): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        open { BitmapFactory.decodeStream(it, null, bounds); null }
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
        val opts = BitmapFactory.Options().apply {
            inSampleSize = PreviewProfile.sampleSizeFor(bounds.outWidth, bounds.outHeight)
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        return open { BitmapFactory.decodeStream(it, null, opts) }
    }

    private fun squarePng(source: Bitmap): ByteArray? {
        val (x, y, side) = PreviewProfile.centerSquareCrop(source.width, source.height) ?: return null
        val software = if (source.config == Bitmap.Config.HARDWARE) source.copy(Bitmap.Config.ARGB_8888, false) else source
        val square = Bitmap.createBitmap(software, x, y, side, side)
        val scaled = if (side == SIDE) square else square.scale(SIDE, SIDE)
        return ByteArrayOutputStream().use { out ->
            if (!scaled.compress(Bitmap.CompressFormat.PNG, 100, out)) return null
            out.toByteArray()
        }
    }
}
