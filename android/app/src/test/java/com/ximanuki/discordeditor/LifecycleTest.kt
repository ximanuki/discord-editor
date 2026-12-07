package com.ximanuki.discordeditor

import android.content.Intent
import android.os.Looper
import androidx.lifecycle.SavedStateHandle
import androidx.test.core.app.ActivityScenario
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.ximanuki.discordeditor.core.LibraryEntry
import com.ximanuki.discordeditor.core.LibraryStore
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import java.io.File
import java.time.Instant
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/** Regression tests for the R2 lifecycle findings: share de-duplication, rotation state, one writer per process. */
@RunWith(AndroidJUnit4::class)
@Config(qualifiers = "w412dp-h915dp-port-420dpi")
class LifecycleTest {
    private val app get() = ApplicationProvider.getApplicationContext<DiscordEditorApplication>()

    private fun shareIntent(text: String) = Intent(app, MainActivity::class.java)
        .setAction(Intent.ACTION_SEND)
        .setType("text/plain")
        .putExtra(Intent.EXTRA_TEXT, text)
        .putExtra(Intent.EXTRA_SUBJECT, "共有メモ")

    private fun drafts(content: String) = app.session.library.items(LibraryEntry.Kind.DRAFT).count { it.content == content }

    @Test fun applicationOwnsOneSessionPerProcess() {
        assertSame(app.session, app.session)
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            scenario.onActivity { assertSame(app.session, it.controller.session) }
        }
    }

    @Test fun sharedTextBecomesOneDraftAndRotationDoesNotDuplicateIt() {
        ActivityScenario.launch<MainActivity>(shareIntent("回転しても一件だけ")).use { scenario ->
            scenario.onActivity {
                assertEquals(1, drafts("回転しても一件だけ"))
                assertEquals("共有メモ", it.controller.title)
                // The launch intent is consumed once handled.
                assertNotEquals(Intent.ACTION_SEND, it.intent.action)
            }
            scenario.recreate()
            scenario.recreate()
            scenario.onActivity { assertEquals(1, drafts("回転しても一件だけ")) }
        }
    }

    @Test fun newIntentWhileAliveLandsInTheSameControllerAndLibrary() {
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            scenario.onActivity { activity ->
                val before = activity.controller
                assertTrue(activity.handleShare(shareIntent("後から共有")))
                assertSame(before, activity.controller)
                assertEquals("後から共有", activity.controller.value.text)
                assertEquals(1, drafts("後から共有"))
                // A non-share intent is ignored.
                assertTrue(!activity.handleShare(Intent(Intent.ACTION_MAIN)))
            }
        }
    }

    @Test fun rotationKeepsControllerDraftModeAndTheme() {
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            lateinit var id: UUID
            lateinit var controller: EditorController
            scenario.onActivity {
                it.controller.newDraft("回転前の本文", "回転テスト")
                it.controller.mode = EditorMode.PREVIEW
                it.controller.previewTheme = PreviewTheme.LIGHT
                it.controller.sheet = SheetKind.TIMESTAMP
                id = it.controller.activeId!!
                controller = it.controller
            }
            scenario.recreate()
            scenario.onActivity {
                assertSame(controller, it.controller)
                assertEquals(id, it.controller.activeId)
                assertEquals("回転前の本文", it.controller.value.text)
                assertEquals(EditorMode.PREVIEW, it.controller.mode)
                assertEquals(PreviewTheme.LIGHT, it.controller.previewTheme)
                assertEquals(SheetKind.TIMESTAMP, it.controller.sheet)
            }
        }
    }

    @Test fun savedStateRestoresAfterProcessDeathAndViewModelsShareTheLibrary() {
        val first = EditorViewModel(app, SavedStateHandle())
        first.controller.newDraft("復元される本文", "復元")
        val id = first.controller.activeId!!
        first.controller.mode = EditorMode.INPUT
        first.controller.previewTheme = PreviewTheme.LIGHT
        shadowOf(Looper.getMainLooper()).idle()

        // What the system hands back after process death is exactly what the ViewModel wrote.
        val saved = SavedStateHandle(
            mapOf(
                EditorViewModel.KEY_ACTIVE_ID to id.toString(),
                EditorViewModel.KEY_MODE to EditorMode.INPUT.name,
                EditorViewModel.KEY_THEME to PreviewTheme.LIGHT.name,
            ),
        )
        val restored = EditorViewModel(app, saved)
        assertEquals(id, restored.controller.activeId)
        assertEquals("復元される本文", restored.controller.value.text)
        assertEquals(EditorMode.INPUT, restored.controller.mode)
        assertEquals(PreviewTheme.LIGHT, restored.controller.previewTheme)

        // Both controllers see one library: no stale copy can overwrite the other's drafts.
        first.controller.newDraft("あとから追加", "追加")
        assertSame(first.controller.library, restored.controller.library)
        assertEquals(1, restored.controller.library.items.count { it.content == "あとから追加" })
    }

    @Test fun viewModelMirrorsUiStateIntoSavedStateHandle() {
        val handle = SavedStateHandle()
        val vm = EditorViewModel(app, handle)
        vm.controller.mode = EditorMode.PREVIEW
        vm.controller.previewTheme = PreviewTheme.LIGHT
        shadowOf(Looper.getMainLooper()).idle()
        assertEquals(vm.controller.activeId.toString(), handle.get<String>(EditorViewModel.KEY_ACTIVE_ID))
        assertEquals("PREVIEW", handle.get<String>(EditorViewModel.KEY_MODE))
        assertEquals("LIGHT", handle.get<String>(EditorViewModel.KEY_THEME))
    }

    @Test fun concurrentWritesThroughTheProcessSessionAreAllPersisted() {
        val session = app.session
        val baseline = session.library.items.size
        val now = Instant.parse("2026-12-07T12:00:00Z")
        val pool = Executors.newFixedThreadPool(8)
        val errors = java.util.concurrent.ConcurrentLinkedQueue<Throwable>()
        repeat(120) { n ->
            pool.execute {
                runCatching {
                    session.update { lib -> lib.createDraft("並行 $n", "本文 $n", now).library to Unit }
                    session.save()
                }.onFailure { errors += it }
            }
        }
        pool.shutdown()
        assertTrue(pool.awaitTermination(60, TimeUnit.SECONDS))
        assertTrue("failures: $errors", errors.isEmpty())
        val onDisk = LibraryStore(File(app.filesDir, DiscordEditorApplication.LIBRARY_FILE)).load()
        assertEquals(baseline + 120, onDisk.items.size)
        assertEquals((0 until 120).map { "本文 $it" }.toSet(), onDisk.items.map { it.content }.filter { it.startsWith("本文 ") }.toSet())
        assertTrue(app.filesDir.list()!!.none { it.endsWith(".tmp") })
    }
}
