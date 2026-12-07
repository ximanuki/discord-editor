package com.ximanuki.discordeditor

import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.TextFieldValue
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.ximanuki.discordeditor.core.EditorSelection
import com.ximanuki.discordeditor.core.FormattingEngine
import com.ximanuki.discordeditor.core.LinkFormatter
import com.ximanuki.discordeditor.ui.EditorSyntaxTransformation
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import java.io.File
import java.lang.reflect.Modifier
import java.util.jar.JarFile
import java.util.regex.Pattern

/**
 * Regression guard for the Android-only regex launch crash (see docs/ANDROID-REGEX-AUDIT.md).
 *
 * **Why the macOS / desktop-JVM / Robolectric tests alone cannot reproduce it.**
 * `LinkFormatter` once compiled its masked-link pattern with `Pattern.UNICODE_CHARACTER_CLASS`. On a real
 * device, ART implements `java.util.regex.Pattern` on top of ICU4C, which rejects `UNICODE_CHARACTER_CLASS`,
 * `CANON_EQ` and the embedded `(?U)` flag with `IllegalArgumentException` — thrown from the object's static
 * initialiser, i.e. on app launch. The Swift build uses `NSRegularExpression`, the `:core` tests run on the
 * desktop JVM, and Robolectric runs `:app` on the desktop JVM too, so all of them use OpenJDK's regex engine,
 * which accepts those flags. Every test passed while the APK crashed on launch.
 *
 * **So this test closes the gap in three layers instead of relying on engine behaviour:**
 * 1. Execution path — launch `MainActivity` and drive text through every regex-backed code path
 *    (controller → `FormattingEngine.state` → `LinkFormatter` → `EditorSyntaxTransformation.filter`).
 * 2. Runtime reflection — find every compiled `java.util.regex.Pattern` / `kotlin.text.Regex` field in the
 *    app and core classes and check its flags and source for anything ART/ICU rejects.
 * 3. Static scan — no `:core` / `:app` main source mentions the banned flags at all.
 */
@RunWith(AndroidJUnit4::class)
@Config(qualifiers = "w412dp-h915dp-port-420dpi")
class AndroidRegexCompatibilityTest {

    /** Flags that ART/ICU rejects at `Pattern.compile` time. */
    private val artUnsupportedFlags = Pattern.UNICODE_CHARACTER_CLASS or Pattern.CANON_EQ

    /** `(?U)` alone or combined with other inline flags: `(?iU)`, `(?mU)`, `(?U-i)` … */
    private val embeddedUnicodeFlag = Regex("""\(\?[idmsuxa-zA-Z-]*U""")

    // Layer 1 ------------------------------------------------------------------------------------------------

    @Test
    fun mainActivityLaunchExercisesLinkFormatterAndSyntaxWithoutCrash() {
        val esc = "\u001B"
        val text = "# お知らせ\n" +
            "詳細は　[日本語ラベル](<https://example.com/資料>)　を見てね <t:1797076800:R>\n" +
            "**太字** と ||ネタバレ||\n" +
            "```ansi\n$esc[1;31m赤い文字$esc[0m 普通\n```"
        val labelCaret = text.indexOf("日本語ラベル") + 2

        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            scenario.onActivity { activity ->
                val controller = activity.controller
                controller.onEditorFocused() // as when the user taps the editor
                controller.onValueChange(TextFieldValue(text, TextRange(labelCaret)))
                assertEquals(text, controller.value.text)

                // Controller → FormattingEngine.state → LinkFormatter.maskedLinkPattern.
                val state = controller.formattingState
                assertEquals("https://example.com/資料", state.link?.url)
                assertEquals("日本語ラベル", state.link?.label)
                assertEquals(state, FormattingEngine.state(text, EditorSelection.caret(labelCaret)))

                // LinkFormatter directly: links() and isWebUrl() including Unicode spaces.
                assertEquals(listOf("日本語ラベル"), LinkFormatter.links(text).map { it.label })
                assertTrue(LinkFormatter.isWebUrl("https://example.com/資料"))
                assertFalse(LinkFormatter.isWebUrl("https://example.com　x"))

                // Caret inside the ANSI block and on the timestamp go through AnsiParser / TimestampTag.
                controller.onValueChange(TextFieldValue(text, TextRange(text.indexOf("赤い文字") + 1)))
                assertTrue(controller.formattingState.inAnsiBlock)
                controller.onValueChange(TextFieldValue(text, TextRange(text.indexOf("<t:") + 3)))
                assertTrue(controller.formattingState.onTimestamp)

                // EditorSyntaxTransformation (VisualTransformation.filter) runs all six :app regexes.
                val transformed = EditorSyntaxTransformation().filter(AnnotatedString(text))
                assertTrue(transformed.text.text.contains("ESC"))
                assertFalse(transformed.text.text.contains(esc))
                assertTrue(transformed.text.spanStyles.isNotEmpty())
                val ansiStart = text.indexOf(esc)
                assertEquals(ansiStart, transformed.offsetMapping.transformedToOriginal(transformed.offsetMapping.originalToTransformed(ansiStart)))
            }
        }
    }

    // Layer 2 ------------------------------------------------------------------------------------------------

    private data class FoundPattern(val owner: String, val field: String, val pattern: Pattern, val options: Set<RegexOption>)

    /** Classes whose regex fields are per-instance; each needs a way to build an instance. */
    private val instanceFactories: Map<String, () -> Any> = mapOf(
        EditorSyntaxTransformation::class.java.name to { EditorSyntaxTransformation() },
    )

    /** Every class of this app / core on the test classpath (directories and jars). */
    private fun projectClassNames(): Set<String> {
        val prefix = "com/ximanuki/discordeditor/"
        val names = mutableSetOf<String>()
        System.getProperty("java.class.path").orEmpty().split(File.pathSeparator).map(::File).forEach { entry ->
            when {
                entry.isDirectory -> entry.walkTopDown()
                    .filter { it.isFile && it.extension == "class" }
                    .map { it.relativeTo(entry).invariantSeparatorsPath }
                    .filter { it.startsWith(prefix) }
                    .forEach { names += it.removeSuffix(".class").replace('/', '.') }
                entry.isFile && entry.extension == "jar" -> JarFile(entry).use { jar ->
                    jar.entries().asSequence().map { it.name }
                        .filter { it.startsWith(prefix) && it.endsWith(".class") }
                        .forEach { names += it.removeSuffix(".class").replace('/', '.') }
                }
            }
        }
        // Robolectric/JUnit test classes are not production code.
        return names.filterNot { it.endsWith("Test") || it.contains("Test$") }.toSet()
    }

    private fun collectPatterns(): List<FoundPattern> {
        val loader = javaClass.classLoader!!
        val found = mutableListOf<FoundPattern>()
        for (name in projectClassNames().sorted()) {
            val cls = runCatching { Class.forName(name, false, loader) }.getOrNull() ?: continue
            val regexFields = cls.declaredFields.filter {
                Pattern::class.java.isAssignableFrom(it.type) || Regex::class.java.isAssignableFrom(it.type)
            }
            if (regexFields.isEmpty()) continue
            val needsInstance = regexFields.any { !Modifier.isStatic(it.modifiers) }
            val instance = if (needsInstance) {
                val factory = instanceFactories[name]
                assertNotNull("$name has per-instance regex fields; add it to instanceFactories", factory)
                factory!!()
            } else {
                null
            }
            Class.forName(name, true, loader) // run static initialisers: this is where ART would throw
            for (field in regexFields) {
                field.isAccessible = true
                when (val value = field.get(if (Modifier.isStatic(field.modifiers)) null else instance)) {
                    is Pattern -> found += FoundPattern(cls.simpleName, field.name, value, emptySet())
                    is Regex -> found += FoundPattern(cls.simpleName, field.name, value.toPattern(), value.options)
                }
            }
        }
        return found
    }

    @Test
    fun allCompiledCoreAndAppPatternsRejectAndroidArtUnsupportedFlags() {
        val patterns = collectPatterns()
        // The audited holders (docs/ANDROID-REGEX-AUDIT.md) must all be discovered, so the scan cannot go blind.
        val owners = patterns.map { it.owner }.toSet()
        listOf("LinkFormatter", "AnsiParser", "TimestampTag", "LibraryCodec", "EditorSyntaxTransformation").forEach {
            assertTrue("regex holder $it not found among $owners", it in owners)
        }
        assertTrue("expected >= 13 compiled patterns (7 :core + 6 :app), found ${patterns.size}: $patterns", patterns.size >= 13)

        val offenders = patterns.flatMap { found ->
            val where = "${found.owner}.${found.field} /${found.pattern.pattern()}/"
            listOfNotNull(
                "$where flags=0x${Integer.toHexString(found.pattern.flags())}".takeIf { found.pattern.flags() and artUnsupportedFlags != 0 },
                "$where options=${found.options}".takeIf { RegexOption.CANON_EQ in found.options },
                "$where embedded (?U)".takeIf { embeddedUnicodeFlag.containsMatchIn(found.pattern.pattern()) },
            )
        }
        assertEquals(emptyList<String>(), offenders)
    }

    // Layer 3 ------------------------------------------------------------------------------------------------

    @Test
    fun androidMainSourcesContainNoArtIncompatibleRegexFlags() {
        // Gradle runs :app unit tests with the module directory as the working directory.
        val roots = listOf(File("src/main"), File("../core/src/main"))
        roots.forEach { assertTrue("missing source root ${it.absolutePath}", it.isDirectory) }
        val files = roots.flatMap { root ->
            root.walkTopDown().filter { it.isFile && (it.extension == "kt" || it.extension == "java") }.toList()
        }
        assertTrue("expected the :app and :core sources, found ${files.size} files", files.size >= 20)
        val bannedTokens = listOf("UNICODE_CHARACTER_CLASS", "CANON_EQ", "RegexOption.CANON_EQ")
        val offenders = files.flatMap { file ->
            file.readLines().withIndex().flatMap { (index, line) ->
                val where = "${file.path}:${index + 1}"
                bannedTokens.filter { it in line }.map { "$where: $it" } +
                    embeddedUnicodeFlag.findAll(line).map { "$where: ${it.value}" }.toList()
            }
        }
        assertEquals(emptyList<String>(), offenders)
    }

    @Test
    fun embeddedFlagDetectorFindsCombinedInlineFlags() {
        listOf("(?U)\\w", "(?iU)x", "(?mU)^a", "(?U-i)b", "(?imsxU)d").forEach { assertTrue(it, embeddedUnicodeFlag.containsMatchIn(it)) }
        listOf("(?i)x", "(?m)^a", "(?:abc)", "(?<![a])b", "(?<name>y)").forEach { assertFalse(it, embeddedUnicodeFlag.containsMatchIn(it)) }
    }
}
