package com.ximanuki.discordeditor

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.ximanuki.discordeditor.core.Library

/**
 * The one in-memory [Library] of the process and its only writer.
 *
 * Every Activity / ViewModel shares the same session (see [DiscordEditorApplication]), so two editor instances can
 * never hold diverging copies and overwrite each other's drafts. Writes are serialised and always persist the
 * *current* library (read inside the lock), so a slow, older autosave can never land after a newer one.
 */
class LibrarySession(val repository: LibraryRepository) {
    private val lock = Any()

    var library: Library by mutableStateOf(repository.load())
        private set

    private var pendingNotice: String? = repository.notice

    val persistenceEnabled: Boolean get() = repository.persistenceEnabled

    fun replace(library: Library) = synchronized(lock) { this.library = library }

    /** Atomic read-modify-write, safe from any thread. */
    fun <T> update(block: (Library) -> Pair<Library, T>): T = synchronized(lock) {
        val (next, result) = block(library)
        library = next
        result
    }

    /** Persists the latest library (no-op when read-only). Call off the main thread. */
    fun save() = synchronized(lock) {
        if (persistenceEnabled) repository.save(library)
    }

    /** The load-time recovery message, handed out once per process. */
    fun consumeNotice(): String? = synchronized(lock) { pendingNotice.also { pendingNotice = null } }
}
