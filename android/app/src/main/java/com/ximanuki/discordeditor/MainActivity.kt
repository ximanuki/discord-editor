package com.ximanuki.discordeditor

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.snapshotFlow
import androidx.lifecycle.lifecycleScope
import com.ximanuki.discordeditor.ui.DiscordEditorTheme
import com.ximanuki.discordeditor.ui.EditorScreen
import com.ximanuki.discordeditor.ui.PlatformActions
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.FlowPreview
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.flow.debounce
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.time.LocalDate
import java.time.format.DateTimeFormatter

class MainActivity : ComponentActivity(), PlatformActions {
    private val viewModel: EditorViewModel by viewModels()

    /** The live controller; owned by [EditorViewModel] so it survives rotation. */
    internal val controller: EditorController get() = viewModel.controller

    private val exportLauncher = registerForActivityResult(ActivityResultContracts.CreateDocument("application/json")) { uri ->
        if (uri == null) return@registerForActivityResult
        val bytes = controller.exportJson().toByteArray(Charsets.UTF_8)
        lifecycleScope.launch {
            val ok = withContext(Dispatchers.IO) { writeDocument(uri, bytes) }
            controller.message = if (ok) "library.json を書き出しました" else "書き出しに失敗しました"
        }
    }

    private val importLauncher = registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri == null) return@registerForActivityResult
        lifecycleScope.launch {
            val text = withContext(Dispatchers.IO) {
                runCatching { contentResolver.openInputStream(uri)!!.use { it.readBytes().toString(Charsets.UTF_8) } }.getOrNull()
            }
            controller.message = if (text == null) {
                "ファイルを読めませんでした"
            } else {
                runCatching { controller.importJson(text) }
                    .fold({ "$it 件を取り込みました（同じ ID は新しい方を優先）" }, { "library.json として読めませんでした: ${it.message}" })
            }
            saveInBackground()
        }
    }

    /** SAF picker: no storage permission needed (API 26–36). */
    private val avatarLauncher = registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri == null) return@registerForActivityResult
        val controller = controller
        lifecycleScope.launch {
            val image = withContext(Dispatchers.IO) {
                runCatching { controller.storeNormalizedAvatar(AvatarImages.normalize(contentResolver, uri)) }.getOrNull()
            }
            controller.showAvatar(image)
        }
    }

    @OptIn(FlowPreview::class)
    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        // Only a fresh launch consumes the launch intent; a recreated Activity (rotation, process restore)
        // already turned it into a draft, so handling it again would duplicate the shared text.
        if (savedInstanceState == null) handleShare(intent)
        setContent {
            DiscordEditorTheme {
                if (controller.persistenceEnabled) {
                    LaunchedEffect(Unit) {
                        snapshotFlow { controller.library }.drop(1).debounce(300).collect {
                            withContext(Dispatchers.IO) { runCatching { controller.session.save() } }
                        }
                    }
                }
                EditorScreen(controller, this)
            }
        }
    }

    /** `singleTask`: shares that arrive while the editor is alive land in the same Activity and library. */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleShare(intent)
    }

    override fun onStop() {
        super.onStop()
        saveInBackground()
    }

    /** Writes on IO; [LibrarySession.save] is serialised and always persists the latest library. */
    private fun saveInBackground() {
        if (!controller.persistenceEnabled) return
        val session = controller.session
        lifecycleScope.launch(NonCancellable + Dispatchers.IO) { runCatching { session.save() } }
    }

    /**
     * Text shared from another app (ACTION_SEND text/plain) becomes exactly one new draft: the intent is
     * consumed afterwards so neither recreation nor a later `getIntent()` can import it a second time.
     */
    internal fun handleShare(intent: Intent?): Boolean {
        if (intent?.action != Intent.ACTION_SEND || intent.type != "text/plain") return false
        val text = intent.getStringExtra(Intent.EXTRA_TEXT)?.takeIf { it.isNotEmpty() } ?: return false
        viewModel.receiveShare(text, intent.getStringExtra(Intent.EXTRA_SUBJECT))
        // Consume in place (keeps the framework's own extras / identity): it is no longer a share.
        intent.action = Intent.ACTION_MAIN
        intent.removeExtra(Intent.EXTRA_TEXT)
        intent.removeExtra(Intent.EXTRA_SUBJECT)
        return true
    }

    /** SAF write with truncate ("wt"); some providers reject "wt", so fall back to plain "w". */
    private fun writeDocument(uri: android.net.Uri, bytes: ByteArray): Boolean {
        for (mode in listOf("wt", "w")) {
            val ok = runCatching {
                val stream = contentResolver.openOutputStream(uri, mode) ?: error("no stream for mode $mode")
                stream.use { it.write(bytes) }
            }.isSuccess
            if (ok) return true
        }
        return false
    }

    // MARK: PlatformActions

    override fun copy(text: String) {
        val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        clipboard.setPrimaryClip(ClipData.newPlainText("Discord message", text))
        controller.message = "コピーしました（Discord に貼り付けできます）"
    }

    override fun share(text: String) {
        val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text)
        val discord = Intent(send).setPackage(DISCORD_PACKAGE)
        val target = if (isInstalled(DISCORD_PACKAGE) && discord.resolveActivity(packageManager) != null) {
            discord
        } else {
            Intent.createChooser(send, "共有先を選ぶ")
        }
        runCatching { startActivity(target) }.onFailure { controller.message = "共有できるアプリが見つかりません" }
    }

    override fun exportLibrary() {
        exportLauncher.launch("discord-editor-library-${LocalDate.now().format(DateTimeFormatter.BASIC_ISO_DATE)}.json")
    }

    override fun importLibrary() {
        importLauncher.launch(arrayOf("application/json", "text/plain", "application/octet-stream"))
    }

    override fun pickPreviewAvatar() {
        runCatching { avatarLauncher.launch(arrayOf("image/*")) }
            .onFailure { controller.message = "画像を選べるアプリが見つかりません" }
    }

    override fun clipboardText(): String? {
        val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        return clipboard.primaryClip?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.coerceToText(this)?.toString()
    }

    private fun isInstalled(pkg: String): Boolean = try {
        packageManager.getPackageInfo(pkg, 0); true
    } catch (_: PackageManager.NameNotFoundException) {
        false
    }

    companion object {
        const val DISCORD_PACKAGE = "com.discord"
    }
}
