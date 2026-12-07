package com.ximanuki.discordeditor

import android.app.Application
import android.content.Context
import com.ximanuki.discordeditor.core.LibraryStore
import java.io.File

/** Owns the process-wide [LibrarySession] and [PreviewProfileStore]: exactly one `library.json` reader / writer per process. */
class DiscordEditorApplication : Application() {
    val session: LibrarySession by lazy {
        LibrarySession(LibraryRepository.File(LibraryStore(File(filesDir, LIBRARY_FILE))))
    }

    /** The one preview-profile store of the process (SharedPreferences + `preview-avatar.png`). */
    val profileStore: PreviewProfileStore by lazy {
        PreviewProfileStore.Persistent(
            getSharedPreferences(PreviewProfileStore.PREFS_NAME, Context.MODE_PRIVATE),
            File(filesDir, PreviewProfileStore.AVATAR_FILE),
        )
    }

    companion object {
        const val LIBRARY_FILE = "library.json"
    }
}
