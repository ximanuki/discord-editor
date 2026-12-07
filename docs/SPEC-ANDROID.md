# Discord Text Editor — Phase 2 (Android Native) Specification

## 1. Target Device, Environment & Build Toolchain
- **Target Layout**: portrait-first Android phone layout, verified at `412 × 915 dp` (`xxhdpi`), `minSdk = 26` (Android 8.0+), `targetSdk` Android 16.
- **Build Toolchain**:
  - `$JAVA_HOME` pointing at a JDK 21 installation.
  - `$ANDROID_HOME` (or `$ANDROID_SDK_ROOT`) pointing at an Android SDK with `platforms/android-36.1` and `build-tools/36.1.0`.
  - Gradle Wrapper (`android/gradlew`, `android/gradle/wrapper/...`) pinned cleanly for Kotlin + AGP + `android-36.1`.
  - `android/scripts/build-apk.sh` (executable): resolves `JAVA_HOME` (`/usr/libexec/java_home -v 21` → Homebrew `openjdk@21` → `java` on `PATH`) and `ANDROID_HOME` (`$ANDROID_SDK_ROOT` → `$HOME/Library/Android/sdk` → `$HOME/Android/Sdk`) when unset, runs `./gradlew :app:assembleDebug`, and copies the built APK to `android/dist/discord-editor-android.apk`.

## 2. Multi-Module Architecture (`android/`)
1. **`android/core`** (Pure Kotlin JVM module, zero Android framework dependency — 100% behavioral parity with `macos/Sources/DiscordEditorCore`):
   - **Formatting & Toggle Engine**:
     - Inline toggles: Bold (`**`), Italic (`*`), Underline (`__`), Strikethrough (`~~`), Spoiler (`||`), Inline Code (`` ` ``). Handles caret inside markers, exact selection, partial selection inside span, selection including outer markers, nested styles (e.g., removing bold inside `**__text__**` leaves `__text__`), and preserving leading/trailing whitespace & newlines outside markers.
     - Line/block toggles: Headings (`# `, `## `, `### `), Subtext (`-# `), Block Quote (`> `), Bullet List (`- `), Numbered List (`1. `), Fenced Code Block (```` ```...``` ````), Clear Formatting, Masked Links (`[label](url)` with `http`/`https` validation).
     - Line-ending normalization & safety: normalizes `\r\n`, `\r`, `U+2028`, `U+2029`, `U+0085` to `\n` at parser/persistence/input boundaries; line iteration uses true terminator lengths with zero infinite-loop or off-by-one risks.
     - UTF-16 & Surrogate-Pair safety: snaps editing boundaries outward to Unicode grapheme / surrogate-pair boundaries so Japanese text and ZWJ/flag emoji are never split mid-pair.
   - **ANSI Color SGR Engine**:
     - Discord's 8 foreground colors, 8 background colors, Bold, Underline, Reset with real `\u001B` (`0x1B`) ESC byte.
     - Smart block handling: wraps inside existing ```` ```ansi ```` blocks without nesting fences; rewrites non-`ansi` fence tags cleanly rather than nesting a second fence.
     - SGR parser extracting color/style spans and stripping escapes cleanly on Reset.
   - **Discord Timestamp Engine**:
     - Generates `<t:UNIX:style>` across all 7 official styles (`R` 相対時間・定番, `f` 短い日時, `F` 曜日つき日時, `d` 日付・短, `D` 日付・長, `t` 時刻・短, `T` 時刻・秒つき) plus quick presets (`今`, `+1時間`, `+3時間`, `明日 21:00`).
     - Replaces an enclosing tag cleanly when the caret is at tag start or strictly inside, and renders localized Japanese (`Locale.JAPANESE`) preview chips + full weekday tooltip strings.
   - **Discord Markdown AST Parser**:
     - Block + inline parser supporting headings, subtext, quotes (`>` and `>>>`), bullet/numbered lists, fenced code & ANSI color blocks, bold, italic, underline, strikethrough, clickable spoilers, inline code, masked links, autolinks, and timestamp tags.
   - **Character Counter**:
     - Standard (`2,000`) and Nitro (`4,000`) limits, status thresholds (`ok`, `warning` >= 90%, `over`), remaining count.
   - **Cross-Platform Persistence (`library.json` v1)**:
     - Exact JSON schema parity with `macos/Sources/DiscordEditorCore/Library.swift`:
       `{ "schemaVersion": 1, "items": [ { "id": "<UUID>", "kind": "draft" | "template", "title": "...", "content": "...", "tags": [...], "pinned": false, "updatedAt": "<ISO8601-UTC>" } ] }`
     - Decodes ISO8601 dates with or without fractional seconds (`Z` / offset) for Mac ↔ Android round-trip compatibility, rejects unknown future `schemaVersion`, normalizes line endings, and seeds the 3 Japanese starter templates (`イベント告知テンプレート`, `進捗・アップデート共有`, `ネタバレ注意の感想メモ`) only when `library.json` does not yet exist.

2. **`android/app`** (Native Kotlin + Jetpack Compose / Material 3):
   - **Edge-to-Edge Layout**:
     - `enableEdgeToEdge()`, clean `statusBarsPadding()` / `navigationBarsPadding()` / `imePadding()`, dark minimalist chrome paired with authentic Discord Dark (`#313338` / `#2b2d31` / `#1e1f22` / `#dbdee1` / `#949ba4` / `#5865f2`) & Light preview toggle.
   - **Responsive Layout**:
     - **Portrait (`< 600dp`, phone default)**:
       - Top app bar: Library Drawer icon (`下書き・定型文`), active draft title, neutral custom segmented mode toggle **`分割 | 入力 | プレビュー`** (defaulting to `分割`: top raw Markdown editor + bottom live Discord preview), and preview **`Dark | Light`** toggle.
       - Docked formatting ribbon cleanly above the IME/bottom bar (`B`, `I`, `U`, `S`, `伏`, `</>`, `H`, `-#`, `引用`, `箇条書き`, `リンク`, `色`, `日時`, `解除`), showing live active style highlights (`#5865F2`) for the current cursor/selection! When a non-empty text range is dragged/selected, shows a contextual selection status chip/pill above the ribbon (`選択中: N 文字 · タップで装飾オン／オフ`) so mobile drag-selection formatting is immediate without fighting Android's native system copy/paste menu.
       - Bottom action bar: live character count progress + `2,000 / 4,000` neutral toggle, Discord Blurple **コピー** button (clipboard + haptic + snackbar), and **共有** button (`Intent.ACTION_SEND` `text/plain` directly to Discord).
     - **Wide / Landscape (`>= 600dp`)**: Side-by-side Left Editor + Right Live Preview.
   - **Hardware Keyboard Shortcuts** (`onPreviewKeyEvent`):
     - Supports `Ctrl` and `Meta` (`⌘`) + `B`, `I`, `U`, `Shift+X`, `Shift+S`, `E`, `K`, `1`/`2`/`3`, `0`, `Shift+A`, `Shift+T`, `Shift+C`, without stealing focus inside drawer search/rename fields.
   - **Live Discord Preview (`Compose` RichText)**:
     - Renders headings, subtext, bold, visible Japanese italic (`TextGeometricTransform(skewX = -0.22f)`), underline, strikethrough, interactive clickable spoiler pills (`||...||` toggling revealed state on tap), inline code, fenced code blocks, ANSI colored blocks, quotes, lists, clickable `http`/`https` links, and symmetric rounded gray `<t:UNIX:style>` timestamp chips (tapping shows full Japanese weekday+time popup/banner).
   - **Bottom Sheets & Modals**:
     - **ANSI Color Palette Sheet**: 8 foreground swatches, 8 background swatches, Bold/Underline toggles, live preview card showing colored sample + ESC tag, Blurple `適用` CTA.
     - **Discord Timestamp Picker Sheet**: Date & Time controls + quick presets (`今`, `+1時間`, `+3時間`, `明日 21:00`), all 7 official styles (`R`..`T`) with live Japanese chip previews, raw `<t:UNIX:style>` preview, Blurple `挿入` CTA.
     - **Link Dialog**: Label + URL input pre-filling clipboard `http`/`https` URL.
     - **Drafts & Templates Drawer**: Segmented `下書き | 定型文` tabs, search box, `+ 新規`, pin, duplicate, rename, delete, `定型文から作成`, plus **エクスポート / インポート (`library.json`)** via Android Storage Access Framework (`ActivityResultContracts.CreateDocument` / `OpenDocument`) for seamless Mac ↔ Android draft/template sharing.
   - **Japanese Font & Demo State Support**:
     - Built-in `--demo` / test fixture helper loading the rich Japanese showcase document (headings, bold, italic, underline, strikethrough, spoiler, timestamp chips, quote, masked link, ANSI color block, subtext) without writing user storage.
