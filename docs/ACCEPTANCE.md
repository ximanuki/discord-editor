# Discord Text Editor — Phase 1 (macOS Swift) Acceptance Criteria

Every criterion below is **binary PASS / FAIL** and must be verified with actual command outputs and captured screenshots before Phase 1 is accepted.

## 1. Unit & Core Logic Tests (`PASS` / `FAIL`)
Command:
```bash
cd macos && swift test
```
Must exit `0` with zero skipped or failing tests, covering at minimum:
- Inline toggle wrap and unwrap (`**`, `*`, `__`, `~~`, `||`, `` ` ``) including cursor inside markers, exact selection, selection including markers, and preserving trailing whitespace/newlines.
- Nested formatting toggle (e.g., toggling bold off inside `**__text__**` leaves `__text__` intact).
- Line prefix toggle and switching (`# `, `## `, `### `, `-# `, `> `, `- `) across single and multi-line selections.
- Masked link insertion/replacement (`[label](url)`).
- Discord Markdown parser & ANSI SGR parser (`\u{001B}[...m`) producing expected spans (colors, bold, underline, reset, spoilers, subtext, headings, quotes, links, timestamp tags).
- Drafts & Templates `library.json` encode/decode round-trip + initial seed behavior.
- Character counter limit checking for Standard (2,000) and Nitro (4,000).
- Timestamp Picker: `<t:UNIX:style>` tag generation, insertion/replacement at the caret, parsing and Japanese formatting for all 7 styles (`R`, `f`, `F`, `d`, `D`, `t`, `T`), presets, and the full-date hover tooltip.

## 2. Release Build (`PASS` / `FAIL`)
Command:
```bash
cd macos && swift build -c release
```
Must exit `0` with zero compilation errors.

## 3. App Bundle Packaging (`PASS` / `FAIL`)
Command:
```bash
./macos/scripts/build-app.sh
```
Must exit `0` and produce non-empty bundle artifacts:
- `macos/dist/Discord Editor.app/Contents/MacOS/DiscordEditorApp`
- `macos/dist/Discord Editor.app/Contents/Info.plist`
- `macos/dist/Discord Editor.app/Contents/Resources/AppIcon.icns`

## 4. Live Launch & Screenshot Capture (`PASS` / `FAIL`)
Launch the built `.app` (using `--demo` mode so user's real `library.json` is untouched) and capture clean screenshots of the running windows into `macos/verify/`:
- `macos/verify/main-window.png`: Full window showing Drafts/Templates sidebar, left raw Markdown editor with active selection + floating formatting bar, right Discord Dark live preview (rendering headings, bold, clickable spoiler, subtext, `<t:…>` timestamp chips, ANSI color block), and bottom character counter + copy button.
- `macos/verify/quick-panel.png` (or `ansi-popover.png`): Secondary UI view showing the Menu Bar Quick-Compose panel or ANSI Color Palette popover cleanly rendered with zero clipped controls.
Verify via `ls -la macos/verify/` that all screenshots exist and are non-empty, ready for visual review.

## 5. Git Hygiene (`PASS` / `FAIL`)
- Working tree has all implementation, test, and packaging files committed cleanly (`git status` clean, `macos/.build/`, `macos/dist/`, `macos/verify/` ignored).
