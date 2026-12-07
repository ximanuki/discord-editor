package com.ximanuki.discordeditor

import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.SavedStateHandle
import java.time.ZoneId
import java.util.UUID

/**
 * Holds the [EditorController] across configuration changes (rotation keeps the draft, selection, sheet and mode)
 * and mirrors the small UI state into [SavedStateHandle] so it also survives process death.
 * The library itself is the process-wide [LibrarySession] from [DiscordEditorApplication].
 */
class EditorViewModel(application: Application, private val state: SavedStateHandle) : AndroidViewModel(application) {
    /** `--ez demo true` or an `args` array containing `--demo` (Activity extras arrive as default args). */
    val isDemo: Boolean = state.get<Boolean>(EXTRA_DEMO) == true || state.get<Array<String>>(EXTRA_ARGS)?.contains("--demo") == true

    val controller: EditorController = if (isDemo) {
        EditorController.demo(ZoneId.systemDefault())
    } else {
        EditorController(
            session = (application as DiscordEditorApplication).session,
            restoreActiveId = state.get<String>(KEY_ACTIVE_ID)?.let { runCatching { UUID.fromString(it) }.getOrNull() },
            profileStore = (application as DiscordEditorApplication).profileStore,
        )
    }.also { restoreUiState(it) }

    init {
        // Direct callback rather than snapshotFlow: it does not depend on a running Recomposer to deliver changes.
        controller.uiStateListener = ::writeUiState
        writeUiState()
    }

    private fun writeUiState() {
        state[KEY_ACTIVE_ID] = controller.activeId?.toString()
        state[KEY_MODE] = controller.mode.name
        state[KEY_THEME] = controller.previewTheme.name
    }

    private fun restoreUiState(controller: EditorController) {
        state.get<String>(KEY_MODE)?.let { name -> EditorMode.entries.firstOrNull { it.name == name } }?.let { controller.mode = it }
        state.get<String>(KEY_THEME)?.let { name -> PreviewTheme.entries.firstOrNull { it.name == name } }?.let { controller.previewTheme = it }
    }

    /** Text shared from another app becomes a new draft in the live controller. */
    fun receiveShare(text: String, subject: String?) {
        controller.newDraft(text, subject?.takeIf { it.isNotBlank() } ?: "共有されたテキスト")
        controller.message = "共有されたテキストから下書きを作りました"
    }

    companion object {
        const val EXTRA_DEMO = "demo"
        const val EXTRA_ARGS = "args"
        const val KEY_ACTIVE_ID = "editor.activeId"
        const val KEY_MODE = "editor.mode"
        const val KEY_THEME = "editor.previewTheme"
    }
}
