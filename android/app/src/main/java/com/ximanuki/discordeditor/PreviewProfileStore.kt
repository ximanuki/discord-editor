package com.ximanuki.discordeditor

import android.content.SharedPreferences
import androidx.core.content.edit
import com.ximanuki.discordeditor.core.PreviewProfile
import java.io.File

/**
 * Where the preview name / colour (SharedPreferences `preview_profile`) and the normalised avatar PNG
 * (`filesDir/preview-avatar.png`) live. Demo launches use [InMemory] so nothing is written to disk.
 */
interface PreviewProfileStore {
    fun loadProfile(): PreviewProfile
    fun saveProfile(profile: PreviewProfile)

    /** The saved avatar PNG, or null when none is set or it cannot be read. */
    fun loadAvatar(): ByteArray?

    /** Replaces the avatar. Call off the main thread. */
    fun saveAvatar(png: ByteArray)
    fun clearAvatar()

    class Persistent(private val prefs: SharedPreferences, private val avatarFile: File) : PreviewProfileStore {
        override fun loadProfile(): PreviewProfile =
            runCatching { PreviewProfile.load(prefs.getString(KEY_NAME, null), prefs.getString(KEY_PRESET, null)) }
                .getOrDefault(PreviewProfile.DEFAULT)

        override fun saveProfile(profile: PreviewProfile) {
            prefs.edit {
                putString(KEY_NAME, profile.name)
                putString(KEY_PRESET, profile.preset.key)
            }
        }

        override fun loadAvatar(): ByteArray? =
            runCatching { avatarFile.takeIf { it.isFile && it.length() in 1..MAX_FILE_BYTES }?.readBytes() }.getOrNull()

        /** Writes `preview-avatar.png.tmp` and renames it over the old file, so a crash never leaves half a PNG. */
        override fun saveAvatar(png: ByteArray) {
            synchronized(this) {
                avatarFile.parentFile?.mkdirs()
                val tmp = File(avatarFile.parentFile, avatarFile.name + ".tmp")
                tmp.outputStream().use { out ->
                    out.write(png)
                    out.fd.sync()
                }
                if (!tmp.renameTo(avatarFile)) {
                    avatarFile.delete()
                    check(tmp.renameTo(avatarFile)) { "could not move ${tmp.name} into place" }
                }
            }
        }

        override fun clearAvatar() {
            synchronized(this) {
                avatarFile.delete()
                File(avatarFile.parentFile, avatarFile.name + ".tmp").delete()
            }
        }
    }

    class InMemory(private var profile: PreviewProfile = PreviewProfile.DEFAULT, private var avatar: ByteArray? = null) : PreviewProfileStore {
        override fun loadProfile(): PreviewProfile = profile
        override fun saveProfile(profile: PreviewProfile) { this.profile = profile }
        override fun loadAvatar(): ByteArray? = avatar
        override fun saveAvatar(png: ByteArray) { avatar = png }
        override fun clearAvatar() { avatar = null }
    }

    companion object {
        const val PREFS_NAME = "preview_profile"
        const val AVATAR_FILE = "preview-avatar.png"
        const val KEY_NAME = "name"
        const val KEY_PRESET = "preset"

        /** A normalised 256×256 PNG is far smaller; anything larger is not ours. */
        const val MAX_FILE_BYTES = 4L * 1024 * 1024
    }
}
