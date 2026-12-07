package com.ximanuki.discordeditor.core

import org.junit.jupiter.api.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class PreviewProfileTest {
    @Test
    fun `six presets with the documented colours, Blurple first and default`() {
        assertEquals(
            listOf("#5865F2", "#23A55A", "#F0B232", "#DA373C", "#EB459E", "#4E5058"),
            AvatarPreset.entries.map { it.hexString },
        )
        assertEquals(AvatarPreset.BLURPLE, AvatarPreset.DEFAULT)
        assertEquals(listOf("blurple", "green", "gold", "red", "pink", "slate"), AvatarPreset.entries.map { it.key })
        assertTrue(AvatarPreset.entries.all { it.label.isNotBlank() })
    }

    @Test
    fun `gradient stops are lighter and darker than the base`() {
        fun sum(c: Int) = ((c shr 16) and 0xFF) + ((c shr 8) and 0xFF) + (c and 0xFF)
        for (preset in AvatarPreset.entries) {
            assertTrue(sum(preset.lightHex) > sum(preset.hex), preset.name)
            assertTrue(sum(preset.darkHex) < sum(preset.hex), preset.name)
        }
    }

    @Test
    fun `unknown or missing preset keys fall back to Blurple`() {
        assertEquals(AvatarPreset.BLURPLE, AvatarPreset.fromKey(null))
        assertEquals(AvatarPreset.BLURPLE, AvatarPreset.fromKey("purple"))
        assertEquals(AvatarPreset.BLURPLE, AvatarPreset.fromKey("PINK"))
        assertEquals(AvatarPreset.PINK, AvatarPreset.fromKey("pink"))
    }

    @Test
    fun `empty or whitespace-only names become あなた`() {
        assertEquals("あなた", PreviewProfile.normalizedName(""))
        assertEquals("あなた", PreviewProfile.normalizedName("   \n\t "))
        assertEquals("あなた", PreviewProfile.normalizedName("　"))
    }

    @Test
    fun `leading and trailing whitespace is trimmed`() {
        assertEquals("Alex", PreviewProfile.normalizedName("  Alex  "))
        assertEquals("名 前", PreviewProfile.normalizedName("名 前"))
    }

    @Test
    fun `names are cut at 32 characters`() {
        assertEquals("あ".repeat(32), PreviewProfile.normalizedName("あ".repeat(40)))
        assertEquals("a".repeat(32), PreviewProfile.normalizedName("a".repeat(32)))
        assertEquals(32, PreviewProfile.clampedInput("x".repeat(33)).length)
        assertEquals(32, PreviewProfile.length(PreviewProfile.clampedInput("x".repeat(100))))
    }

    @Test
    fun `emoji, flags and combining marks are never split by the 32-character cut`() {
        val family = "👨‍👩‍👧‍👦"
        val clipped = PreviewProfile.normalizedName(family.repeat(40))
        assertEquals(family.repeat(32), clipped)
        assertFalse(Graphemes.hasLoneSurrogate(clipped))
        assertEquals("é".repeat(32), PreviewProfile.normalizedName("é".repeat(33)))
        assertEquals("🇯🇵".repeat(32), PreviewProfile.normalizedName("🇯🇵".repeat(35)))
        assertEquals("😀".repeat(32), PreviewProfile.normalizedName("😀".repeat(33)))
    }

    @Test
    fun `line breaks and control characters become spaces`() {
        assertEquals("A B", PreviewProfile.normalizedName("A\nB"))
        assertEquals("A B", PreviewProfile.normalizedName("A\u0007B"))
        assertEquals("A B", PreviewProfile.normalizedName("A\r\nB"))
        assertEquals("A B", PreviewProfile.normalizedName("A B"))
    }

    @Test
    fun `loading stored values clamps the name and tolerates garbage`() {
        val loaded = PreviewProfile.load("名".repeat(50), "nope")
        assertEquals(32, loaded.name.length)
        assertEquals(AvatarPreset.BLURPLE, loaded.preset)
        assertEquals(PreviewProfile.DEFAULT, PreviewProfile.load(null, null))
        assertEquals(PreviewProfile("Alex", AvatarPreset.GOLD), PreviewProfile.load("Alex", "gold"))
    }

    @Test
    fun `isDefault reflects the normalised name and preset`() {
        assertTrue(PreviewProfile.DEFAULT.isDefault)
        assertTrue(PreviewProfile("  ").isDefault)
        assertFalse(PreviewProfile("Alex").isDefault)
        assertFalse(PreviewProfile(preset = AvatarPreset.GREEN).isDefault)
    }

    @Test
    fun `centre square crop`() {
        assertEquals(Triple(50, 0, 300), PreviewProfile.centerSquareCrop(400, 300))
        assertEquals(Triple(0, 50, 300), PreviewProfile.centerSquareCrop(300, 401))
        assertEquals(Triple(0, 0, 256), PreviewProfile.centerSquareCrop(256, 256))
        assertNull(PreviewProfile.centerSquareCrop(0, 10))
        assertNull(PreviewProfile.centerSquareCrop(10, -1))
    }

    @Test
    fun `sample size keeps the short side at or above 256`() {
        assertEquals(1, PreviewProfile.sampleSizeFor(300, 300))
        assertEquals(2, PreviewProfile.sampleSizeFor(600, 512))
        assertEquals(8, PreviewProfile.sampleSizeFor(4000, 3000))
        assertEquals(1, PreviewProfile.sampleSizeFor(100, 50))
        assertEquals(1, PreviewProfile.sampleSizeFor(0, 0))
        for ((w, h) in listOf(4000 to 3000, 9000 to 6000, 1024 to 768)) {
            val s = PreviewProfile.sampleSizeFor(w, h)
            assertTrue(minOf(w, h) / s >= 256)
        }
    }
}
