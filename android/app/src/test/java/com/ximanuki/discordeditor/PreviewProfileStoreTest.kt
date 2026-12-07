package com.ximanuki.discordeditor

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import androidx.test.core.app.ActivityScenario
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.ximanuki.discordeditor.core.AvatarPreset
import com.ximanuki.discordeditor.core.Library
import com.ximanuki.discordeditor.core.PreviewProfile
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.io.ByteArrayOutputStream
import java.io.File
import java.time.Instant

/** Preview name / avatar: persistence, the 32-character limit, image normalisation and broken-image fallback. */
@RunWith(AndroidJUnit4::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w412dp-h915dp-port-420dpi")
class PreviewProfileStoreTest {
    private val app get() = ApplicationProvider.getApplicationContext<DiscordEditorApplication>()
    private lateinit var dir: File

    @Before fun setUp() {
        dir = File(app.cacheDir, "profile-test-${System.nanoTime()}").apply { mkdirs() }
        app.getSharedPreferences(TEST_PREFS, Context.MODE_PRIVATE).edit().clear().commit()
    }

    private fun persistent() = PreviewProfileStore.Persistent(
        app.getSharedPreferences(TEST_PREFS, Context.MODE_PRIVATE),
        File(dir, PreviewProfileStore.AVATAR_FILE),
    )

    private fun controller(store: PreviewProfileStore) =
        EditorController(LibraryRepository.InMemory(Library.seeded(Instant.EPOCH)), profileStore = store)

    /** Left third red, rest blue: the centre crop of a wide image must not contain red. */
    private fun image(width: Int, height: Int, format: Bitmap.CompressFormat = Bitmap.CompressFormat.PNG): ByteArray {
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        canvas.drawColor(Color.BLUE)
        canvas.drawRect(0f, 0f, width / 3f, height.toFloat(), Paint().apply { color = Color.RED })
        return ByteArrayOutputStream().use { bitmap.compress(format, 95, it); it.toByteArray() }
    }

    private fun decode(png: ByteArray) = BitmapFactory.decodeByteArray(png, 0, png.size)!!

    @Test fun nameAndPresetPersistAcrossControllers() {
        val store = persistent()
        controller(store).apply {
            profileName = "  Alex  "
            avatarPreset = AvatarPreset.PINK
        }
        val reloaded = controller(persistent())
        assertEquals("  Alex  ", reloaded.profileName)
        assertEquals("Alex", reloaded.previewDisplayName)
        assertEquals(AvatarPreset.PINK, reloaded.avatarPreset)
        val prefs = app.getSharedPreferences(TEST_PREFS, Context.MODE_PRIVATE)
        assertEquals("pink", prefs.getString(PreviewProfileStore.KEY_PRESET, null))
    }

    @Test fun nameIsLimitedTo32CharactersAndEmptyFallsBackToあなた() {
        val c = controller(persistent())
        c.profileName = "あ".repeat(50)
        assertEquals("あ".repeat(32), c.profileName)
        c.profileName = "👨‍👩‍👧‍👦".repeat(40)
        assertEquals(32, PreviewProfile.length(c.profileName))
        c.profileName = "   "
        assertEquals("あなた", c.previewDisplayName)
        assertEquals(32, controller(persistent()).run { profileName = "x".repeat(99); profileName.length })
    }

    @Test fun garbagePrefsFallBackToDefaults() {
        app.getSharedPreferences(TEST_PREFS, Context.MODE_PRIVATE).edit()
            .putString(PreviewProfileStore.KEY_PRESET, "ultraviolet")
            .putString(PreviewProfileStore.KEY_NAME, "名".repeat(80))
            .commit()
        val c = controller(persistent())
        assertEquals(AvatarPreset.BLURPLE, c.avatarPreset)
        assertEquals(32, c.profileName.length)
    }

    @Test fun avatarIsNormalisedTo256SquarePngAndSavedAtomically() {
        val store = persistent()
        val c = controller(store)
        val shown = c.prepareAvatar(image(900, 300))
        assertNotNull(shown)
        c.showAvatar(shown)
        val file = File(dir, PreviewProfileStore.AVATAR_FILE)
        assertTrue(file.isFile)
        assertFalse("tmp file left behind", File(dir, PreviewProfileStore.AVATAR_FILE + ".tmp").exists())
        val saved = decode(file.readBytes())
        assertEquals(256, saved.width)
        assertEquals(256, saved.height)
        assertEquals(Color.BLUE, saved.getPixel(3, 128))
        // A fresh controller restores the saved image.
        assertNotNull(controller(persistent()).avatarImage)
    }

    @Test fun jpegAndTinyImagesAreNormalised() {
        for ((w, h, format) in listOf(Triple(300, 1200, Bitmap.CompressFormat.JPEG), Triple(8, 5, Bitmap.CompressFormat.PNG))) {
            val png = AvatarImages.normalize(image(w, h, format))
            assertNotNull("${w}x$h", png)
            val bmp = decode(png!!)
            assertEquals(256, bmp.width)
            assertEquals(256, bmp.height)
        }
    }

    @Test fun bitmapFactoryPathForApi26And27() {
        val png = AvatarImages.normalizeWithBitmapFactory(image(3600, 1000))
        assertNotNull(png)
        val bmp = decode(png!!)
        assertEquals(256, bmp.width)
        assertEquals(Color.BLUE, bmp.getPixel(3, 128))
        assertNull(AvatarImages.normalizeWithBitmapFactory("broken".toByteArray()))
        assertNull(AvatarImages.normalizeWithBitmapFactory(ByteArray(0)))
    }

    @Test fun brokenImagesNeverCrashAndKeepTheCurrentAvatar() {
        val c = controller(persistent())
        c.showAvatar(c.prepareAvatar(image(400, 400)))
        val before = c.avatarImage
        assertNotNull(before)
        for (bytes in listOf(ByteArray(0), "not an image".toByteArray(), image(200, 200).copyOf(40), byteArrayOf(0x89.toByte(), 0x50, 0x4E, 0x47))) {
            assertNull(AvatarImages.normalize(bytes))
            val result = c.prepareAvatar(bytes)
            assertNull(result)
            c.showAvatar(result)
        }
        assertSame(before, c.avatarImage)
        assertEquals("画像を読み込めませんでした", c.message)
        assertNull(c.storeNormalizedAvatar(null))
    }

    @Test fun corruptAvatarFileOnDiskFallsBackToThePreset() {
        File(dir, PreviewProfileStore.AVATAR_FILE).writeBytes("garbage, not png".toByteArray())
        val c = controller(persistent())
        assertNull(c.avatarImage)
        assertEquals(AvatarPreset.BLURPLE, c.avatarPreset)
    }

    @Test fun clearAndResetRemoveTheFileAndRestoreDefaults() {
        val c = controller(persistent())
        c.profileName = "Alex"
        c.avatarPreset = AvatarPreset.GOLD
        c.showAvatar(c.prepareAvatar(image(300, 300)))
        assertFalse(c.profileIsDefault)
        c.clearAvatar()
        assertNull(c.avatarImage)
        assertFalse(File(dir, PreviewProfileStore.AVATAR_FILE).exists())
        c.showAvatar(c.prepareAvatar(image(300, 300)))
        c.resetProfile()
        assertTrue(c.profileIsDefault)
        assertFalse(File(dir, PreviewProfileStore.AVATAR_FILE).exists())
        val reloaded = controller(persistent())
        assertEquals(PreviewProfile.DEFAULT_NAME, reloaded.previewDisplayName)
        assertEquals(AvatarPreset.BLURPLE, reloaded.avatarPreset)
    }

    @Test fun demoKeepsTheProfileInMemoryOnly() {
        val avatar = File(app.filesDir, PreviewProfileStore.AVATAR_FILE)
        avatar.delete()
        val prefs = app.getSharedPreferences(PreviewProfileStore.PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().clear().commit()
        val demo = EditorController.demo()
        demo.profileName = "デモの名前"
        demo.avatarPreset = AvatarPreset.RED
        demo.showAvatar(demo.prepareAvatar(image(500, 300)))
        assertNotNull(demo.avatarImage)
        assertFalse(avatar.exists())
        assertTrue(prefs.all.isEmpty())
    }

    @Test fun applicationOwnsOneProfileStoreInjectedIntoTheActivity() {
        assertSame(app.profileStore, app.profileStore)
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            scenario.onActivity { assertSame(app.profileStore, it.controller.profileStore) }
        }
    }

    @Test fun headerTapAndChipOpenTheProfileSheet() {
        val c = controller(PreviewProfileStore.InMemory())
        c.openProfileSheet()
        assertEquals(SheetKind.PROFILE, c.sheet)
    }

    private companion object {
        const val TEST_PREFS = "preview_profile_test"
    }
}
