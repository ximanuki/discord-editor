package com.ximanuki.discordeditor.core

import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.time.Instant
import java.time.OffsetDateTime
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit
import java.util.Locale
import java.util.UUID

/** A persisted draft or reusable template (shared `library.json` v1 schema with the macOS app). */
data class LibraryEntry(
    val id: UUID = UUID.randomUUID(),
    val kind: Kind,
    val title: String,
    val content: String,
    val tags: List<String> = emptyList(),
    val pinned: Boolean = false,
    val updatedAt: Instant = LibraryClock.now(),
) {
    enum class Kind(val raw: String) {
        DRAFT("draft"),
        TEMPLATE("template");

        companion object {
            fun fromRaw(raw: String): Kind? = entries.firstOrNull { it.raw == raw }
        }
    }
}

internal object LibraryClock {
    /** Whole seconds, so dates written by Android encode exactly like the macOS `.iso8601` strategy. */
    fun now(): Instant = Instant.now().truncatedTo(ChronoUnit.SECONDS)
}

/** Result of a library mutation: the new library and the entry it created (if any). */
data class LibraryMutation(val library: Library, val entry: LibraryEntry?)

/** The root of `library.json`. Immutable: every mutation returns a new value (Compose-state friendly). */
data class Library(val schemaVersion: Int = CURRENT_SCHEMA_VERSION, val items: List<LibraryEntry> = emptyList()) {
    // MARK: Queries

    /**
     * Items of one kind filtered by a case-insensitive query over title, content and tags.
     * Pinned items first, then most recently updated, then title.
     */
    fun items(kind: LibraryEntry.Kind, query: String = ""): List<LibraryEntry> {
        val needle = query.trim().lowercase()
        return items
            .filter { it.kind == kind }
            .filter { item ->
                needle.isEmpty() || item.title.lowercase().contains(needle) ||
                    item.content.lowercase().contains(needle) || item.tags.any { it.lowercase().contains(needle) }
            }
            .sortedWith(
                compareByDescending<LibraryEntry> { it.pinned }
                    .thenByDescending { it.updatedAt }
                    .thenBy { it.title },
            )
    }

    fun item(id: UUID): LibraryEntry? = items.firstOrNull { it.id == id }

    // MARK: Mutations

    fun createDraft(title: String = "無題の下書き", content: String = "", now: Instant = LibraryClock.now()): LibraryMutation {
        val item = LibraryEntry(kind = LibraryEntry.Kind.DRAFT, title = title, content = content, updatedAt = now)
        return LibraryMutation(copy(items = items + item), item)
    }

    fun createTemplate(title: String = "新しい定型文", content: String = "", now: Instant = LibraryClock.now()): LibraryMutation {
        val item = LibraryEntry(kind = LibraryEntry.Kind.TEMPLATE, title = title, content = content, updatedAt = now)
        return LibraryMutation(copy(items = items + item), item)
    }

    /** Creates a new draft whose content is copied from the template. */
    fun createDraftFromTemplate(templateId: UUID, now: Instant = LibraryClock.now()): LibraryMutation {
        val template = item(templateId) ?: return LibraryMutation(this, null)
        val item = LibraryEntry(
            kind = LibraryEntry.Kind.DRAFT, title = template.title, content = template.content,
            tags = template.tags, updatedAt = now,
        )
        return LibraryMutation(copy(items = items + item), item)
    }

    fun duplicate(id: UUID, now: Instant = LibraryClock.now()): LibraryMutation {
        val source = item(id) ?: return LibraryMutation(this, null)
        val copy = LibraryEntry(
            kind = source.kind, title = source.title + " のコピー", content = source.content,
            tags = source.tags, pinned = false, updatedAt = now,
        )
        return LibraryMutation(copy(items = items + copy), copy)
    }

    fun rename(id: UUID, title: String, now: Instant = LibraryClock.now()): Library {
        val trimmed = title.trim()
        if (trimmed.isEmpty()) return this
        return mapItem(id) { if (it.title == trimmed) it else it.copy(title = trimmed, updatedAt = now) }
    }

    fun updateContent(id: UUID, content: String, now: Instant = LibraryClock.now()): Library =
        mapItem(id) { if (it.content == content) it else it.copy(content = content, updatedAt = now) }

    fun togglePinned(id: UUID): Library = mapItem(id) { it.copy(pinned = !it.pinned) }

    fun delete(id: UUID): Library = copy(items = items.filterNot { it.id == id })

    /**
     * Merges an imported library (e.g. a `library.json` exported from the Mac app) into this one.
     * Entries are matched by `id`; the more recently updated version wins, new entries are appended.
     */
    fun merged(imported: Library): Library {
        val result = items.toMutableList()
        for (incoming in imported.items) {
            val index = result.indexOfFirst { it.id == incoming.id }
            if (index < 0) result.add(incoming)
            else if (incoming.updatedAt.isAfter(result[index].updatedAt)) result[index] = incoming
        }
        return copy(items = result)
    }

    private fun mapItem(id: UUID, transform: (LibraryEntry) -> LibraryEntry): Library =
        copy(items = items.map { if (it.id == id) transform(it) else it })

    companion object {
        const val CURRENT_SCHEMA_VERSION = 1

        /** Three natural Japanese starter templates (identical to macOS `Library.starterTemplates`). */
        fun starterTemplates(now: Instant = LibraryClock.now()): List<LibraryEntry> {
            val esc = "\u001B"
            val event = listOf(
                "# 📣 イベント告知：〇〇もくもく会",
                "**日時：** <t:1797076800:F>（<t:1797076800:R>）",
                "**場所：** #ボイスチャンネル-1",
                "参加表明はこのメッセージに ✅ でリアクションしてください！",
                "```ansi",
                "$esc[1;33m持ち物$esc[0m  作業したいもの・飲み物",
                "$esc[1;32m参加費$esc[0m  無料",
                "```",
                "当日のお楽しみ企画：||サプライズゲスト登場予定||",
                "-# 途中参加・途中退出も歓迎です。質問はスレッドでどうぞ。",
            ).joinToString("\n")
            val progress = listOf(
                "## 🛠 進捗共有（12/7）",
                "- ログイン画面の不具合を修正（`auth/session.swift`）",
                "- 設定画面のデザインを更新",
                "- 次は **通知まわり** に着手します",
                "> 困っていること：テスト環境の `DATABASE_URL` が古いかもしれません",
                "-# 詳細は担当スレッドにまとめています",
            ).joinToString("\n")
            val spoiler = listOf(
                "### 🎬 ネタバレ注意の感想メモ",
                "> 観た作品：〇〇〇（第3話まで）",
                "正直、||ラストで主人公が裏切る展開|| は予想外でした……！",
                "お気に入りのシーン：||屋上での会話||",
                "*未視聴の方はスポイラーを開かないでね*",
            ).joinToString("\n")
            return listOf(
                LibraryEntry(kind = LibraryEntry.Kind.TEMPLATE, title = "イベント告知テンプレート", content = event, tags = listOf("告知", "イベント"), pinned = true, updatedAt = now),
                LibraryEntry(kind = LibraryEntry.Kind.TEMPLATE, title = "進捗・アップデート共有", content = progress, tags = listOf("進捗", "仕事"), updatedAt = now),
                LibraryEntry(kind = LibraryEntry.Kind.TEMPLATE, title = "ネタバレ注意の感想メモ", content = spoiler, tags = listOf("感想", "ネタバレ"), updatedAt = now),
            )
        }

        fun seeded(now: Instant = LibraryClock.now()): Library = Library(items = starterTemplates(now))
    }
}

/** Errors surfaced while reading `library.json`. */
sealed class LibraryException(message: String) : IOException(message) {
    class UnsupportedSchemaVersion(val version: Int) : LibraryException("unsupported schemaVersion $version")
    class Malformed(detail: String) : LibraryException("malformed library.json: $detail")
}

/** Reads and writes `library.json` atomically. */
open class LibraryStore(val file: File) {
    val exists: Boolean get() = file.exists()

    @Synchronized
    fun load(): Library = LibraryCodec.decode(file.readText(Charsets.UTF_8))

    /** Loads the library, seeding the starter templates only when the file does not exist yet. */
    fun loadOrSeed(now: Instant = LibraryClock.now()): Library {
        if (exists) return load()
        val library = Library.seeded(now)
        save(library)
        return library
    }

    /**
     * Serialised across threads (debounced autosave, onStop, import) and written through a unique temp file,
     * so concurrent callers never share or clobber one `.tmp` path before the atomic replace.
     */
    @Synchronized
    fun save(library: Library) {
        val dir = file.absoluteFile.parentFile
        dir.mkdirs()
        val temp = File.createTempFile(".library", ".tmp", dir)
        try {
            temp.writeText(LibraryCodec.encode(library), Charsets.UTF_8)
            try {
                Files.move(temp.toPath(), file.toPath(), StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE)
            } catch (_: Exception) {
                Files.move(temp.toPath(), file.toPath(), StandardCopyOption.REPLACE_EXISTING)
            }
        } finally {
            temp.delete()
        }
    }

    /** Moves an unreadable file aside (`library.json.corrupt-<epochMillis>`) and returns where it went. */
    @Synchronized
    open fun quarantine(now: Instant = LibraryClock.now()): File? {
        if (!file.exists()) return null
        val target = File(file.absoluteFile.parentFile, "${file.name}.corrupt-${now.toEpochMilli()}")
        return try {
            Files.move(file.toPath(), target.toPath(), StandardCopyOption.REPLACE_EXISTING)
            target
        } catch (_: Exception) {
            null
        }
    }
}

/**
 * `library.json` v1 codec with byte-for-byte parity with the macOS encoder
 * (`JSONEncoder` with `.prettyPrinted, .sortedKeys, .withoutEscapingSlashes` and `.iso8601` dates).
 */
object LibraryCodec {
    // ASCII [0-9], not \d: Android's ICU engine treats \d as any Unicode decimal digit (see docs/ANDROID-REGEX-AUDIT.md).
    private val isoDate = Regex("""^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]+)?(Z|[+-][0-9]{2}:?[0-9]{2})$""")
    /** `+0900` → `+09:00` before [OffsetDateTime.parse]. A field (not a local) so the regex audit test sees it. */
    private val compactOffset = Regex("""([+-][0-9]{2})([0-9]{2})$""")
    private val secondsFormatter = DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.ROOT).withZone(ZoneOffset.UTC)
    private val millisFormatter = DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.ROOT).withZone(ZoneOffset.UTC)

    // MARK: Encoding

    fun encode(library: Library): String {
        val root = linkedMapOf<String, Any?>(
            "schemaVersion" to library.schemaVersion,
            "items" to library.items.map { entry ->
                linkedMapOf<String, Any?>(
                    "id" to entry.id.toString().uppercase(Locale.ROOT),
                    "kind" to entry.kind.raw,
                    "title" to entry.title,
                    "content" to entry.content,
                    "tags" to entry.tags,
                    "pinned" to entry.pinned,
                    "updatedAt" to formatDate(entry.updatedAt),
                )
            },
        )
        val out = StringBuilder()
        writeValue(out, root, 0)
        return out.toString()
    }

    fun formatDate(instant: Instant): String =
        if (instant.nano == 0) secondsFormatter.format(instant) else millisFormatter.format(instant)

    private fun indent(out: StringBuilder, level: Int) {
        repeat(level) { out.append("  ") }
    }

    private fun writeValue(out: StringBuilder, value: Any?, level: Int) {
        when (value) {
            null -> out.append("null")
            is String -> writeString(out, value)
            is Boolean -> out.append(if (value) "true" else "false")
            is Int, is Long -> out.append(value.toString())
            is Map<*, *> -> {
                if (value.isEmpty()) { out.append("{\n\n"); indent(out, level); out.append("}"); return }
                out.append("{\n")
                val keys = value.keys.map { it as String }.sorted()
                keys.forEachIndexed { i, key ->
                    indent(out, level + 1)
                    writeString(out, key)
                    out.append(" : ")
                    writeValue(out, value[key], level + 1)
                    if (i < keys.size - 1) out.append(",")
                    out.append("\n")
                }
                indent(out, level)
                out.append("}")
            }
            is List<*> -> {
                if (value.isEmpty()) { out.append("[\n\n"); indent(out, level); out.append("]"); return }
                out.append("[\n")
                value.forEachIndexed { i, element ->
                    indent(out, level + 1)
                    writeValue(out, element, level + 1)
                    if (i < value.size - 1) out.append(",")
                    out.append("\n")
                }
                indent(out, level)
                out.append("]")
            }
            else -> error("unsupported JSON value ${value::class}")
        }
    }

    private fun writeString(out: StringBuilder, s: String) {
        out.append('"')
        for (ch in s) {
            when (ch) {
                '"' -> out.append("\\\"")
                '\\' -> out.append("\\\\")
                '\n' -> out.append("\\n")
                '\r' -> out.append("\\r")
                '\t' -> out.append("\\t")
                '\b' -> out.append("\\b")
                '\u000C' -> out.append("\\f")
                else -> if (ch < ' ') out.append("\\u%04x".format(ch.code)) else out.append(ch)
            }
        }
        out.append('"')
    }

    // MARK: Decoding

    fun decode(json: String): Library {
        val root = JsonReader(json).readDocument() as? Map<*, *> ?: throw LibraryException.Malformed("root is not an object")
        val version = integer(root["schemaVersion"]) ?: throw LibraryException.Malformed("missing schemaVersion")
        // Check the version before touching `items`: a newer schema may legitimately use another item shape.
        if (version > Library.CURRENT_SCHEMA_VERSION) throw LibraryException.UnsupportedSchemaVersion(version)
        val rawItems = root["items"] as? List<*> ?: throw LibraryException.Malformed("missing items")
        val items = rawItems.mapIndexed { index, raw ->
            val obj = raw as? Map<*, *> ?: throw LibraryException.Malformed("items[$index] is not an object")
            fun string(key: String) = obj[key] as? String ?: throw LibraryException.Malformed("items[$index].$key")
            val id = try { UUID.fromString(string("id")) } catch (e: IllegalArgumentException) { throw LibraryException.Malformed("items[$index].id") }
            val kind = LibraryEntry.Kind.fromRaw(string("kind")) ?: throw LibraryException.Malformed("items[$index].kind")
            val tags = (obj["tags"] as? List<*> ?: throw LibraryException.Malformed("items[$index].tags"))
                .map { it as? String ?: throw LibraryException.Malformed("items[$index].tags") }
            val pinned = obj["pinned"] as? Boolean ?: throw LibraryException.Malformed("items[$index].pinned")
            LibraryEntry(
                id = id, kind = kind, title = string("title"),
                content = LineEndings.normalize(string("content")),
                tags = tags, pinned = pinned, updatedAt = parseDate(string("updatedAt")),
            )
        }
        return Library(version, items)
    }

    /** Integer-valued JSON numbers (`1`, `1.0`, `1e0`) like Swift's `Int` decoder; fractional values are rejected. */
    private fun integer(value: Any?): Int? = when (value) {
        is Long -> value.takeIf { it in Int.MIN_VALUE..Int.MAX_VALUE }?.toInt()
        is Double -> value.takeIf { it.isFinite() && it == Math.floor(it) && it >= Int.MIN_VALUE && it <= Int.MAX_VALUE }?.toInt()
        else -> null
    }

    /** ISO 8601 with or without fractional seconds, `Z` or a numeric offset. */
    fun parseDate(value: String): Instant {
        if (!isoDate.matches(value)) throw LibraryException.Malformed("invalid ISO8601 date: $value")
        val normalized = compactOffset.replace(value) { "${it.groupValues[1]}:${it.groupValues[2]}" }
        return try {
            OffsetDateTime.parse(normalized, DateTimeFormatter.ISO_OFFSET_DATE_TIME).toInstant()
        } catch (e: Exception) {
            throw LibraryException.Malformed("invalid ISO8601 date: $value")
        }
    }

    /** Minimal, strict JSON reader (objects, arrays, strings, integers, booleans, null). */
    /** library.json needs depth 3 (root → items → entry → tags); 64 leaves ample room for future fields. */
    const val MAX_JSON_DEPTH = 64

    private class JsonReader(private val s: String) {
        private companion object {
            const val MAX_DEPTH = MAX_JSON_DEPTH
        }

        private var i = 0

        fun readDocument(): Any? {
            val value = readValue()
            skipWhitespace()
            if (i != s.length) fail("trailing characters")
            return value
        }

        private fun fail(message: String): Nothing = throw LibraryException.Malformed("$message at offset $i")

        private fun skipWhitespace() {
            while (i < s.length && (s[i] == ' ' || s[i] == '\n' || s[i] == '\r' || s[i] == '\t' || s[i] == '﻿')) i++
        }

        private var depth = 0

        /** Bounded recursion: hostile input such as 100k nested `[` fails cleanly instead of overflowing the stack. */
        private inline fun <T> nested(read: () -> T): T {
            if (++depth > MAX_DEPTH) fail("nesting deeper than $MAX_DEPTH")
            try {
                return read()
            } finally {
                depth--
            }
        }

        private fun readValue(): Any? {
            skipWhitespace()
            if (i >= s.length) fail("unexpected end")
            return when (val c = s[i]) {
                '{' -> nested { readObject() }
                '[' -> nested { readArray() }
                '"' -> readString()
                't' -> literal("true", true)
                'f' -> literal("false", false)
                'n' -> literal("null", null)
                else -> if (c == '-' || c in '0'..'9') readNumber() else fail("unexpected '$c'")
            }
        }

        private fun literal(word: String, value: Any?): Any? {
            if (!s.startsWith(word, i)) fail("expected $word")
            i += word.length
            return value
        }

        private fun readNumber(): Any {
            val start = i
            if (s[i] == '-') i++
            while (i < s.length && (s[i].isDigit() || s[i] in ".eE+-")) i++
            val token = s.substring(start, i)
            return token.toLongOrNull() ?: token.toDoubleOrNull() ?: fail("bad number $token")
        }

        private fun readObject(): Map<String, Any?> {
            i++ // {
            val map = linkedMapOf<String, Any?>()
            skipWhitespace()
            if (i < s.length && s[i] == '}') { i++; return map }
            while (true) {
                skipWhitespace()
                if (i >= s.length || s[i] != '"') fail("expected key")
                val key = readString()
                skipWhitespace()
                if (i >= s.length || s[i] != ':') fail("expected ':'")
                i++
                map[key] = readValue()
                skipWhitespace()
                if (i >= s.length) fail("unterminated object")
                when (s[i]) {
                    ',' -> i++
                    '}' -> { i++; return map }
                    else -> fail("expected ',' or '}'")
                }
            }
        }

        private fun readArray(): List<Any?> {
            i++ // [
            val list = mutableListOf<Any?>()
            skipWhitespace()
            if (i < s.length && s[i] == ']') { i++; return list }
            while (true) {
                list.add(readValue())
                skipWhitespace()
                if (i >= s.length) fail("unterminated array")
                when (s[i]) {
                    ',' -> i++
                    ']' -> { i++; return list }
                    else -> fail("expected ',' or ']'")
                }
            }
        }

        private fun readString(): String {
            i++ // opening quote
            val out = StringBuilder()
            while (true) {
                if (i >= s.length) fail("unterminated string")
                val c = s[i++]
                when (c) {
                    '"' -> return out.toString()
                    '\\' -> {
                        if (i >= s.length) fail("bad escape")
                        when (val e = s[i++]) {
                            '"' -> out.append('"')
                            '\\' -> out.append('\\')
                            '/' -> out.append('/')
                            'b' -> out.append('\b')
                            'f' -> out.append('\u000C')
                            'n' -> out.append('\n')
                            'r' -> out.append('\r')
                            't' -> out.append('\t')
                            'u' -> {
                                if (i + 4 > s.length) fail("bad unicode escape")
                                val code = s.substring(i, i + 4).toIntOrNull(16) ?: fail("bad unicode escape")
                                out.append(code.toChar())
                                i += 4
                            }
                            else -> fail("bad escape \\$e")
                        }
                    }
                    else -> out.append(c)
                }
            }
        }
    }
}
