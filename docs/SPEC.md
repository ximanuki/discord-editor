# Discord Text Editor — Shared & Phase 1 (macOS Swift) Specification

## 1. Product Vision & Core UX
Compose Discord messages effortlessly without memorizing raw syntax, while retaining deterministic raw Discord Markdown control so nested formatting never silently corrupts.

- **Split Editor + Live Preview**:
  - **Left Pane**: Monospace/clean proportional raw Discord Markdown editor powered by AppKit `NSTextView` (`NSViewRepresentable`) for rock-solid Japanese IME (`hasMarkedText()`), native Undo/Redo (`NSUndoManager`), multi-line stability, and subtle syntax tinting of Discord tokens (`**`, `*`, `__`, `~~`, `||`, `#`, `-#`, `` ` ``, `> `, `[]( )`, ```` ```ansi ````) without changing character metrics or shifting caret geometry.
  - **Right Pane**: Authentic real-time Discord preview supporting both **Discord Dark** (`#313338` chat background, `#2b2d31` panel/embed, `#1e1f22` code/spoiler, `#dbdee1` text, `#949ba4` subtext/muted, `#5865f2` blurple) and **Discord Light** preview toggle.
- **Drag-Selection Floating Formatting Bar + Active Style Toggle**:
  - Selecting a non-empty text range (only when IME is NOT composing: `!textView.hasMarkedText()`) displays a floating pill formatting bar cleanly positioned directly above the selection bounding rect, clamped inside the editor scroll viewport bounds.
  - The engine inspects the selection and immediately surrounding markers to compute active style states and highlight active toggle buttons (`B`, `I`, `U`, `S`, `伏`, `</>`, `🔗`, `H`, `色`, `解除`).
  - Both clicking toolbar/floating buttons and pressing keyboard shortcuts perform smart **toggle** operations:
    - Wraps unmarked text cleanly (preserving leading/trailing whitespace & trailing newlines outside the markers where appropriate).
    - Unwraps already-marked text (handling cursor inside markers, exact inner selection, or selection including the outer markers) while preserving nested formatting (e.g., removing bold from `**__text__**` leaves `__text__`).
    - Line-level toggles (`#`, `##`, `###`, `-#`, `> `, `- `) operate cleanly across all lines touched by the selection/caret and cycle or replace mutually exclusive line prefixes (e.g., switching `## Title` to `### Title` or toggling `## Title` back to `Title`).

## 2. Phase 1 Architecture (`macos/`)
Swift Package Manager workspace under `macos/` targeting **macOS 14+** (compiling cleanly on Swift 6.2 / Xcode 26.2):
- `macos/Package.swift`:
  - Library target: `DiscordEditorCore` (pure Swift, zero AppKit/UI dependencies where possible so all formatting, parsing, ANSI color generation, template persistence, and character-counting logic are exhaustively unit-tested).
  - Executable target: `DiscordEditorApp` (SwiftUI + AppKit native macOS app).
  - Test target: `DiscordEditorCoreTests` (XCTest / Swift Testing).
- `macos/scripts/build-app.sh`:
  - Builds release binary via `swift build -c release`.
  - Assembles `macos/dist/Discord Editor.app` (`Contents/MacOS/DiscordEditorApp`, `Contents/Info.plist`, generated crisp `Contents/Resources/AppIcon.icns`).
  - Signs ad-hoc with `codesign --force --deep --sign -` so it launches immediately on this Mac without notarization blockers.

## 3. Supported Discord Formatting & Live Preview Rules
1. **Inline Styles**:
   - Bold: `**text**` (`⌘B`)
   - Italic: `*text*` (`⌘I`)
   - Underline: `__text__` (`⌘U`)
   - Strikethrough: `~~text~~` (`⌘⇧X`)
   - Spoiler: `||text||` (`⌘⇧S`) — rendered in preview as a dark spoiler pill that reveals/hides on click!
   - Inline Code: `` `code` `` (`⌘E`)
   - Masked Link: `[label](https://...)` (`⌘K`) — opens clean inline popover pre-filling clipboard URL if clipboard holds an `http`/`https` link.
2. **Line / Block Styles**:
   - Headings H1 / H2 / H3: `# `, `## `, `### ` (`⌘1`, `⌘2`, `⌘3`)
   - Subtext (small muted text): `-# ` (`⌘0`)
   - Block Quote: `> ` (`⌘⇧.`) and multiline quote `>>> `
   - Bullet List: `- ` (`⌘⇧L`) and Numbered List (`1. `)
   - Fenced Code Block: ```` ```lang\n...\n``` ```` (`⌘⌥C`)
3. **Discord ANSI Color Text (`ansi` blocks)**:
   - Palette popover (`⌘⇧A` or `色` button) offering Discord's exact 8 foreground colors (Gray, Red, Green, Yellow, Blue, Pink, Cyan, White), 8 background colors, Bold, Underline, and Reset.
   - Live swatch preview inside the popover.
   - Smart insertion: if selection is inside an existing ```` ```ansi ```` block, wraps selection with `\u{001B}[...m...\u{001B}[0m`; otherwise wraps selection in a properly fenced ```` ```ansi\n...\n``` ```` block (using real ESC `\x1B` byte, which Discord renders in color).
   - Live right-pane preview parses ESC `[` SGR sequences accurately so colored text renders with authentic Discord ANSI colors right in the preview!
4. **Discord Timestamps (`<t:UNIX:style>`) + Timestamp Picker (`日時スタンプ生成`)**:
   - Parser/preview renders `<t:UNIX:f|F|d|D|t|T|R>` as Discord-style rounded gray chips in Japanese locale, with a hover tooltip showing the full date (e.g. `2026年12月7日 月曜日 21:00`).
   - Timestamp Picker popover from a clock toolbar button and `⌘⇧T`: native `DatePicker` (date + time), quick presets (`今`, `+1時間`, `+3時間`, `明日 21:00`), all 7 styles (`R` 相対時間・定番, `f` 短い日時, `F` 曜日つき日時, `d` 日付・短, `D` 日付・長, `t` 時刻・短, `T` 時刻・秒つき) each with a live Japanese preview chip.
   - Inserts `<t:UNIX:style>` at the caret / replacing the selection (or replacing the tag under the caret).

## 4. Keyboard Shortcuts & Window Modes
- **Shortcuts**:
  - `⌘B`, `⌘I`, `⌘U`, `⌘⇧X`, `⌘⇧S`, `⌘E`, `⌘⌥C`, `⌘K`, `⌘1`, `⌘2`, `⌘3`, `⌘0`, `⌘⇧.`, `⌘⇧L`, `⌘⇧A` (ANSI palette), `⌘⇧T` (Timestamp Picker)
  - `⌘⇧C`: Copy full Discord Markdown to `NSPasteboard` with subtle non-blocking toast (`コピーしました · N 文字`)
  - `⌘\`: Toggle Drafts & Templates sidebar
  - `⌘/`: Toggle Keyboard Shortcuts cheatsheet overlay/popover
  - Global Hotkey: `⌘⇧D` via Carbon `RegisterEventHotKey` (works across all macOS apps without needing Accessibility permissions; toggleable in Settings popover)
- **Menu Bar Resident + Full Window**:
  - `NSStatusItem` with custom vector SF Symbol / menu bar icon.
  - Clicking Menu Bar icon or pressing `⌘⇧D` toggles the floating Quick-Compose panel (`680×480` or resizable, dark/system-adaptive native macOS appearance with vibrant header & compact split editor + preview + copy bar).
  - Top bar includes "通常ウィンドウで開く" button (and launching the app opens/focuses the full `1120×720` window sharing the exact same `EditorDocumentStore` observable state in real time).
- **Character Counter & Copy Bar**:
  - Bottom bar displays live character count against **2,000** (Standard) or **4,000** (Nitro) toggle, turning amber past 90% and red above limit.
  - Primary blurple (`#5865F2`) **Discord用にコピー** button.

## 5. Drafts & Reusable Templates (`library.json`)
- Versioned JSON file persisted at `~/Library/Application Support/DiscordEditor/library.json` (shared cross-platform schema for Phase 2 Android):
  - `schemaVersion: 1`
  - `items`: array of `{ id: UUID, kind: "draft" | "template", title: String, content: String, tags: [String], pinned: Bool, updatedAt: ISO8601 }`
- Left collapsible sidebar with segmented tabs: **下書き** (Drafts) and **定型文** (Templates), search bar, `+ 新規`, duplicate, rename, delete, and "定型文から新規下書きを作成" action.
- Pre-seeded on first launch (only if `library.json` doesn't exist) with 3 natural Japanese starter templates:
  1. `イベント告知テンプレート` (uses heading, bold, spoiler/subtext, ANSI highlight)
  2. `進捗・アップデート共有` (uses heading, bullets, inline code, subtext)
  3. `ネタバレ注意の感想メモ` (uses spoiler tags and quote)
- Auto-saves active draft changes debounced (~300ms) + immediately on app termination/window close.

## 6. Visual Craft & Verification Flags
- Crisp native macOS layout: clean top formatting bar, subtle 1px hairline dividers, refined typography, zero bloated SaaS chrome.
- Launch flags supported by `DiscordEditorApp` for automated screenshot/visual testing without mutating user's live `library.json`:
  - `--demo`: loads a temporary in-memory rich Japanese demo draft (showcasing headings, bold, italic, underline, strikethrough, clickable spoiler, subtext, link, `<t:…:F>` / `<t:…:R>` timestamp chips, and ANSI color block) and pre-selects a formatted span so the floating selection toolbar & live Discord preview can be verified cleanly via screenshot.
  - `--verify-snapshot-dir <path>` (optional) or `--show-window`: ensures the main window is immediately visible and frontmost for capture (writes `windows.json` with CGWindowIDs for `screencapture -l`).
  - `--show-quick-panel`, `--show-ansi-palette`, `--show-timestamp-picker`: open those surfaces at launch for capture.
