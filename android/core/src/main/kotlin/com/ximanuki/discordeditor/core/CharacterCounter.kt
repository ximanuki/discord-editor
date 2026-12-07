package com.ximanuki.discordeditor.core

import java.util.Locale

/** Discord message length limits. */
enum class MessageLimit(val value: Int, val label: String, val shortLabel: String) {
    STANDARD(2000, "通常 2,000", "2,000"),
    NITRO(4000, "Nitro 4,000", "4,000"),
}

/** Counter state used to colour the counter bar. */
enum class CharacterLimitStatus {
    /** Comfortably below the limit. */
    NORMAL,

    /** Past 90% of the limit (amber). */
    WARNING,

    /** Above the limit (red) — Discord would reject the message. */
    OVER,
}

data class CharacterCount(val count: Int, val limit: MessageLimit) {
    val remaining: Int get() = limit.value - count
    val fraction: Double get() = count.toDouble() / limit.value.toDouble()

    val status: CharacterLimitStatus
        get() = when {
            count > limit.value -> CharacterLimitStatus.OVER
            count.toDouble() > limit.value * 0.9 -> CharacterLimitStatus.WARNING
            else -> CharacterLimitStatus.NORMAL
        }

    val isWithinLimit: Boolean get() = count <= limit.value

    /** `"1,234 / 2,000"` */
    val display: String get() = "${grouped(count)} / ${grouped(limit.value)}"

    private fun grouped(value: Int) = String.format(Locale.US, "%,d", value)
}

object CharacterCounter {
    /**
     * Discord counts message length in Unicode code points (an emoji such as 👍 counts as 1,
     * a ZWJ family emoji counts each joined scalar). Raw markdown markers and ANSI escapes all count.
     */
    fun count(text: String): Int = text.codePointCount(0, text.length)

    fun evaluate(text: String, limit: MessageLimit): CharacterCount = CharacterCount(count(text), limit)
}
