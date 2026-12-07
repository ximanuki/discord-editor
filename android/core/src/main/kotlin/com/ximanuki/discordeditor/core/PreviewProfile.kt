package com.ximanuki.discordeditor.core

import java.util.Locale

/** Avatar colours offered when no custom image is set (Discord default-avatar palette). Same set as macOS. */
enum class AvatarPreset(val hex: Int, val label: String) {
    BLURPLE(0x5865F2, "ブラープル"),
    GREEN(0x23A55A, "グリーン"),
    GOLD(0xF0B232, "ゴールド"),
    RED(0xDA373C, "レッド"),
    PINK(0xEB459E, "ピンク"),
    SLATE(0x4E5058, "スレート"),
    ;

    /** Stored key (lower-case, matches the macOS raw values). */
    val key: String get() = name.lowercase(Locale.ROOT)

    /** `"#RRGGBB"`. */
    val hexString: String get() = String.format(Locale.ROOT, "#%06X", hex)

    /** Slightly lighter stop for the subtle avatar gradient. */
    val lightHex: Int get() = mix(hex, 0xFFFFFF, 0.16)

    /** Slightly darker stop for the subtle avatar gradient. */
    val darkHex: Int get() = mix(hex, 0x000000, 0.18)

    companion object {
        val DEFAULT = BLURPLE

        /** Unknown / missing keys fall back to the default instead of failing. */
        fun fromKey(key: String?): AvatarPreset = entries.firstOrNull { it.key == key } ?: DEFAULT

        internal fun mix(a: Int, b: Int, amount: Double): Int {
            fun channel(shift: Int): Int {
                val x = (a shr shift) and 0xFF
                val y = (b shr shift) and 0xFF
                return Math.round(x + (y - x) * amount).toInt() and 0xFF
            }
            return (channel(16) shl 16) or (channel(8) shl 8) or channel(0)
        }
    }
}

/** The name / avatar shown in the Discord preview header. [name] is the raw (input-clamped) text-field value. */
data class PreviewProfile(val name: String = DEFAULT_NAME, val preset: AvatarPreset = AvatarPreset.DEFAULT) {
    /** What the preview actually shows. */
    val displayName: String get() = normalizedName(name)

    val isDefault: Boolean get() = displayName == DEFAULT_NAME && preset == AvatarPreset.DEFAULT

    companion object {
        const val DEFAULT_NAME = "あなた"

        /** Discord's display-name limit. */
        const val MAX_NAME_LENGTH = 32

        /** Side of the normalised avatar PNG. */
        const val AVATAR_PIXEL_SIZE = 256

        val DEFAULT = PreviewProfile()

        /** Single line, trimmed, at most 32 grapheme clusters, "あなた" when empty. */
        fun normalizedName(raw: String): String {
            val clipped = clampedInput(raw).trim()
            return clipped.ifEmpty { DEFAULT_NAME }
        }

        /**
         * Input-side clamp: control characters / line breaks become spaces and the text is cut to 32 grapheme
         * clusters (emoji, flags and combining marks are never split). Leading / trailing spaces are kept so
         * typing is not disrupted.
         */
        fun clampedInput(raw: String): String {
            if (raw.isEmpty()) return raw
            val out = StringBuilder(raw.length)
            var count = 0
            for (cluster in Graphemes.clusters(raw)) {
                if (count >= MAX_NAME_LENGTH) break
                out.append(if (isControlCluster(cluster)) " " else cluster)
                count++
            }
            return out.toString()
        }

        /** Grapheme count used by the "n/32" counter. */
        fun length(raw: String): Int = Graphemes.clusters(raw).size

        /** Reads stored values; unknown or missing values fall back to the defaults. */
        fun load(name: String?, presetKey: String?): PreviewProfile =
            PreviewProfile(name?.let(::clampedInput) ?: DEFAULT_NAME, AvatarPreset.fromKey(presetKey))

        /** Centre square of a `width × height` image as (x, y, side), or null for an empty image. */
        fun centerSquareCrop(width: Int, height: Int): Triple<Int, Int, Int>? {
            if (width <= 0 || height <= 0) return null
            val side = minOf(width, height)
            return Triple((width - side) / 2, (height - side) / 2, side)
        }

        /** Power-of-two `inSampleSize` that keeps the short side ≥ [target] px (BitmapFactory, API 26–27). */
        fun sampleSizeFor(width: Int, height: Int, target: Int = AVATAR_PIXEL_SIZE): Int {
            if (width <= 0 || height <= 0) return 1
            var sample = 1
            val shortSide = minOf(width, height)
            while (shortSide / (sample * 2) >= target) sample *= 2
            return sample
        }

        private fun isControlCluster(cluster: String): Boolean {
            var i = 0
            while (i < cluster.length) {
                val cp = cluster.codePointAt(i)
                val type = Character.getType(cp)
                val control = type == Character.CONTROL.toInt() || type == Character.FORMAT.toInt() ||
                    type == Character.LINE_SEPARATOR.toInt() || type == Character.PARAGRAPH_SEPARATOR.toInt()
                if (!control) return false
                i += Character.charCount(cp)
            }
            return true
        }
    }
}
