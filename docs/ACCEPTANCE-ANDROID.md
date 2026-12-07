# Discord Text Editor — Phase 2 (Android Native) Acceptance Criteria

Every criterion below is **binary PASS / FAIL** and must be verified with actual command outputs and captured screenshots before Phase 2 is accepted.

## 1. Core Kotlin Unit Tests (`PASS` / `FAIL`)
Command:
```bash
cd android && JAVA_HOME=/path/to/jdk-21 ANDROID_HOME=$ANDROID_HOME ./gradlew :core:test
```
Must exit `0` with zero failing or skipped tests, covering at minimum:
- Inline toggle wrap and unwrap (`**`, `*`, `__`, `~~`, `||`, `` ` ``), nested formatting (`**__text__**`), leading/trailing whitespace & newline preservation, multi-line selection behavior.
- CRLF (`\r\n`), lone CR (`\r`), and Unicode line separators (`U+2028`, `U+2029`, `U+0085`) normalization and line-iteration safety (zero infinite loops).
- Japanese multi-byte + ZWJ/flag emoji surrogate-pair boundary snapping (zero lone surrogates or split pairs).
- Line prefix toggle & switching (`# `, `## `, `### `, `-# `, `> `, `- `, `1. `), fenced code blocks, clear formatting, masked link edit/insert.
- ANSI SGR builder & parser (real ESC `0x1B`, 8 fg/bg, bold/underline/reset, non-nesting inside non-`ansi` fences).
- Timestamp tag generation, caret-at-start/inside replacement, and Japanese (`ja_JP`) formatting across all 7 styles (`R`, `f`, `F`, `d`, `D`, `t`, `T`).
- Discord Markdown AST block + inline parsing across all demo elements.
- `library.json` v1 encode/decode round-trip (verifying exact interoperability with macOS Swift `Library.swift` JSON samples, ISO8601 with/without fractional seconds, schema rejection > 1, 3 Japanese starter templates).
- Character counter (Standard 2,000 / Nitro 4,000 thresholds).

## 2. APK Build & Packaging (`PASS` / `FAIL`)
Command:
```bash
./android/scripts/build-apk.sh
```
Must exit `0` and produce a valid, verified non-empty APK at:
- `android/dist/discord-editor-android.apk`
Verify APK integrity (`apksigner verify` or `aapt2 dump badging android/dist/discord-editor-android.apk` / `ls -lh`).

## 3. Real Compose UI Screenshot Rendering at Phone Portrait Size (`PASS` / `FAIL`)
Render real Jetpack Compose screens via JVM UI screenshot tests (e.g., Robolectric `GraphicsMode.NATIVE` + Compose `captureToImage()` / Roborazzi or `Bitmap` rendering at a `412×915dp` portrait device, `xxhdpi` with Japanese font loaded so zero tofu `□` glyphs appear) into `android/verify/`:
- `android/verify/editor-split-portrait.png` (Portrait split mode: Top bar, top raw Markdown editor with active selection & contextual selection pill, bottom live Discord Dark preview showing H1, bold, visible Japanese italic, underline, strikethrough, timestamp chips, quote, clickable spoiler pill, masked link, ANSI colored block, subtext, formatting ribbon, and bottom counter + Blurple Copy & Share bar)
- `android/verify/ansi-sheet.png` (ANSI Color Palette bottom sheet with 8 fg + 8 bg swatches, Bold/Underline toggles, live preview, Blurple `適用` button)
- `android/verify/timestamp-sheet.png` (Timestamp Picker bottom sheet with date/time controls, quick presets, all 7 formats in Japanese, raw tag preview, Blurple `挿入` button)
- `android/verify/library-drawer.png` (Drafts & Templates drawer with `下書き | 定型文` tabs, search, pinned & sample Japanese items, SAF export/import actions)
Verify via `ls -la android/verify/` that all 4 screenshots exist and are non-empty, ready for visual review.

## 4. Git Hygiene (`PASS` / `FAIL`)
- All Android source, Gradle wrapper, test, and build script files committed cleanly (`git status` clean; `android/.gradle/`, `android/build/`, `android/*/build/`, `android/dist/`, `android/verify/`, `android/local.properties` ignored via `.gitignore`).
