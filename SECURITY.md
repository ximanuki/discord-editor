# Security Policy

Discord Editor is a local, offline text editor for composing Discord messages on macOS and Android.
This document describes what the apps do (and do not do) with your data, and how to report a vulnerability.

## Supported versions

Only the latest commit on `main` is supported. Fixes are not backported.

## Data handling

### Offline only, zero telemetry

- The apps make **no network requests**: no analytics, no crash reporting, no update checks, no account sign-in, and no Discord API access.
- Text leaves the app only when **you** act: copying to the clipboard, the Android share sheet (`Intent.ACTION_SEND`, `text/plain`), or an explicit `library.json` export.

### Android permissions and backup boundary

- The manifest declares **no permissions at all** — no `INTERNET`, and no storage or media permissions such as `READ_EXTERNAL_STORAGE` or `READ_MEDIA_IMAGES`.
- Files are read and written only through the Storage Access Framework (`ActivityResultContracts.OpenDocument` / `CreateDocument`), so the app sees exactly the one file you pick.
- `android:allowBackup="false"` and `android:fullBackupContent="false"` are set, and `res/xml/data_extraction_rules.xml` excludes `library.json` from both cloud backup and device-to-device transfer.
- The only `<queries>` entry is package visibility for the Discord app (`com.discord`) and `text/plain` share targets, used to offer the share sheet.

### Draft storage (`library.json`)

- Drafts and templates live in the app's private storage: `~/Library/Application Support/DiscordEditor/library.json` on macOS, and the app's internal files directory on Android.
- Writes are atomic: the library is written to a temporary file and then moved over the old one (`Data.write(options: .atomic)` on macOS; a uniquely named temporary file plus an atomic `Files.move` on Android), so a crash never leaves a half-written file.
- A file that cannot be read is **moved aside, never deleted or overwritten**: `library.json.corrupt-<epochMillis>` on Android, `library.unreadable-<epochSeconds>.json` on macOS. A fresh library is then started.
- On Android, a file with a **newer `schemaVersion`** than the app understands is never overwritten: the app opens it read-only and keeps edits in memory. (On macOS such a file is treated as unreadable and moved aside as above, so its contents stay on disk.)
- `--demo` mode (macOS) and the Android test fixtures never read or write the real `library.json`.
- On Android, imported JSON is parsed with bounded recursion, so hostile input (for example deeply nested arrays) fails cleanly instead of crashing.

### Preview avatar images

- A picked image is decoded with downsampling (bounded memory, EXIF orientation applied on macOS and on Android 9+), centre-cropped to a square, and **re-encoded as a new 256×256 PNG**. Undecodable data is rejected without crashing.
- Only that re-encoded PNG is stored, in the app's own storage (Application Support on macOS, internal files on Android), written atomically. The original file is never modified, and its path or metadata (such as EXIF location) is not kept.

### Masked links

- The link tool only creates `[label](url)` links whose URL uses the `http://` or `https://` scheme **and** has a non-empty host. Other schemes (`javascript:`, `file:`, `data:` …) are rejected.

## Build and signing notes

- The macOS app built by `macos/scripts/build-app.sh` is **ad-hoc signed** and not notarized.
- The Android APK built by `android/scripts/build-apk.sh` is signed with the local **debug** key.
- Build from source and verify the result yourself before running binaries you did not build.

## Reporting a vulnerability

Please **do not open a public issue** for security problems.

Report privately through GitHub Security Advisories:

1. Open <https://github.com/ximanuki/discord-editor>.
2. Go to **Security → Advisories → Report a vulnerability**.
3. Describe the issue, the affected platform (macOS / Android) and commit, and steps to reproduce.
