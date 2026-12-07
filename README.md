<h1 align="center">Discord Editor</h1>

<p align="center">
  <b>Discord に送る前の文章を、見た目どおりに書いて整えるための macOS / Android ネイティブエディタ。</b><br>
  <sub>A native macOS &amp; Android Markdown editor for composing Discord messages — live Discord-style preview, selection formatting, ANSI colors, timestamp tags, and offline drafts &amp; templates.</sub>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B_·_Swift_6-2E2E2E?style=flat-square&labelColor=1C1C1C&logo=apple" alt="macOS 14+ · Swift 6">
  <img src="https://img.shields.io/badge/Android-8.0%2B_·_Kotlin_·_Compose-2E2E2E?style=flat-square&labelColor=1C1C1C&logo=android" alt="Android 8.0+ · Kotlin · Jetpack Compose">
  <img src="https://img.shields.io/badge/Offline--First-Zero_Permissions-5865F2?style=flat-square&labelColor=1C1C1C" alt="Offline-First · Zero Permissions">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-2E2E2E?style=flat-square&labelColor=1C1C1C" alt="MIT License"></a>
</p>

Discord の入力欄は小さく、太字・スポイラー・引用・ANSI カラー・日時タグなどの記法が送信後の見た目とどう対応するかを確かめにくい。Discord Editor は、左に Markdown、右（Android では下）に Discord 風のプレビューを並べ、選択した範囲へワンタップで装飾を付け外しできるようにしたエディタです。書いた文章はコピーまたは共有で Discord に貼り付けます。アプリは Discord のアカウントにも API にも接続せず、ネットワーク通信も行いません。

> **English summary** — Discord Editor is a keyboard- and selection-friendly editor for writing Discord messages before you send them. It shows a live, Discord-style preview (Dark / Light) of headings, subtext, bold / italic / underline / strikethrough, spoilers, inline and fenced code, ANSI-colored blocks, quotes, lists, masked links and `<t:UNIX:style>` timestamps. It includes a floating selection toolbar (macOS) or a ribbon above the keyboard (Android), an ANSI color palette, a timestamp picker with all 7 Discord styles, a customizable preview name and avatar, a 2,000 / 4,000 character counter, and a drafts &amp; templates library stored in a `library.json` format shared by both apps. Both apps are fully offline: no network access, no telemetry, and no Android permissions. UI text is Japanese.

---

## スクリーンショット

### macOS

<table>
  <tr>
    <td colspan="2" align="center">
      <img src="assets/macos-main.png" alt="macOS のメインウィンドウ。左に下書きサイドバー、中央に Markdown エディタと選択範囲の装飾バー、右に Discord Dark 風プレビュー" width="100%"><br>
      <sub>メインウィンドウ — 下書き・定型文サイドバー／Markdown エディタ／選択範囲フローティング装飾バー／Discord プレビュー</sub>
    </td>
  </tr>
  <tr>
    <td width="62%" align="center">
      <img src="assets/macos-quick-panel.png" alt="メニューバーから開くクイック作成パネル" width="100%"><br>
      <sub>クイック作成パネル（<code>⌘⇧D</code> でどのアプリからでも開く）</sub>
    </td>
    <td width="38%" align="center">
      <img src="assets/macos-profile.png" alt="設定ポップオーバー。表示名 Alex とグリーンのアイコンを設定したプレビュー" width="100%"><br>
      <sub>設定 — プレビューの表示名とアイコン</sub>
    </td>
  </tr>
</table>

### Android

<table>
  <tr>
    <td width="20%" align="center"><img src="assets/android-split.png" alt="Android の分割表示。上が Markdown、下が Discord プレビュー、下部に装飾リボンとコピー・共有ボタン" width="100%"><br><sub>分割表示</sub></td>
    <td width="20%" align="center"><img src="assets/android-ansi.png" alt="ANSI カラーのボトムシート。文字色 8 色、背景色 8 色、太字・下線" width="100%"><br><sub>ANSI カラー</sub></td>
    <td width="20%" align="center"><img src="assets/android-timestamp.png" alt="日時スタンプのボトムシート。日付と時刻、プリセット、7 種類の表示形式" width="100%"><br><sub>日時スタンプ</sub></td>
    <td width="20%" align="center"><img src="assets/android-profile.png" alt="プレビューのプロフィール設定。表示名 Alex と画像アイコン" width="100%"><br><sub>プロフィール</sub></td>
    <td width="20%" align="center"><img src="assets/android-drawer.png" alt="下書き・定型文のドロワー。検索、ピン留め、エクスポートとインポート" width="100%"><br><sub>下書き・定型文</sub></td>
  </tr>
</table>

<sub>スクリーンショットはすべて、保存を行わないデモ状態（macOS は <code>--demo</code>、Android はテスト用フィクスチャ）から撮影しています。</sub>

---

## 主な機能

### リアルタイム分割プレビュー

- 入力と同時に Discord 風のプレビューを更新します。見出し（`#` `##` `###`）、サブテキスト（`-#`）、太字・斜体・下線・取り消し線、スポイラー、インラインコード、コードブロック、ANSI カラーブロック、引用、箇条書き・番号付きリスト、マスクドリンク、日時タグに対応します。
- プレビューは **Dark / Light** を切り替えられます。
- スポイラーはクリック（タップ）で開閉できます。日時タグは角丸のチップで表示し、ホバー（Android ではタップ）で曜日つきの完全な日時を表示します。
- Android は縦画面で **分割 / 入力 / プレビュー** を切り替え、幅 600dp 以上では左右に並べます。

### 選択範囲からの装飾

- **macOS**: テキストを選択すると、選択範囲の近くにフローティング装飾バー（B / I / U / S / 伏 / `</>` / リンク / 見出し / 色 / 解除）が出ます。上部ツールバーからも同じ操作ができます。
- **Android**: キーボードの上に装飾リボンを常に表示し、カーソル位置で有効な装飾を強調します。範囲を選択すると「選択中: N 文字」のインジケーターが出るので、システムのコピー・貼り付けメニューと競合せずに装飾できます。
- 同じ装飾をもう一度かけると外れます（トグル）。`**__text__**` の太字だけを外すと `__text__` が残るなど、入れ子の装飾も崩しません。

### キーボードショートカット

macOS では `⌘`、Android のハードウェアキーボードでは `Ctrl` または `Meta` で同じ操作ができます。macOS では `⌘/` で一覧を表示します。

| 分類 | 操作 | キー |
|---|---|---|
| 文字 | 太字 / 斜体 / 下線 | `⌘B` / `⌘I` / `⌘U` |
| 文字 | 取り消し線 / スポイラー | `⌘⇧X` / `⌘⇧S` |
| 文字 | インラインコード / リンク | `⌘E` / `⌘K` |
| 行 | 見出し 1〜3 / サブテキスト | `⌘1` `⌘2` `⌘3` / `⌘0` |
| 行 | 引用 / 箇条書き | `⌘⇧.` / `⌘⇧L` |
| ブロック | コードブロック | `⌘⌥C` |
| 挿入 | ANSI カラー / 日時スタンプ | `⌘⇧A` / `⌘⇧T` |
| 全体 | Discord 用にコピー | `⌘⇧C` |
| 全体（macOS） | サイドバー / ショートカット一覧 | `⌘\` / `⌘/` |
| 全体（macOS） | クイック作成パネル（グローバル） | `⌘⇧D` |

### ANSI カラー文字

- 文字色 8 色 × 背景色 8 色に、太字・下線を組み合わせられます。選択範囲を ` ```ansi ` のコードブロックで囲み、実際の ESC 文字（`0x1B`）を使った SGR シーケンスを書き込みます。すでに `ansi` ブロックの中なら、ブロックを増やさずにその部分だけを色付けします。
- パレットには選択中のテキストのプレビューと、書き込まれるシーケンス（`ESC[1;35m…ESC[0m`）を表示します。

> [!NOTE]
> ANSI カラーが着色されるのは **PC 版と Web 版の Discord だけ**です。モバイル版の Discord では、同じメッセージが色のないコード枠として表示されます。これは Discord 本体の仕様で、このアプリでは変えられません。

### Discord 日時タグ

- `<t:UNIX:style>` を挿入するピッカーです。日付と時刻を選び、**今 / +1時間 / +3時間 / 明日 21:00** のプリセットも使えます。
- Discord 公式の 7 形式（`R` 相対時間、`f` `F` 日時、`d` `D` 日付、`t` `T` 時刻）を、端末のロケールでの表示例つきで選べます。Discord では、受け取った人それぞれのタイムゾーンで表示されます。

### プレビューのプロフィール

- プレビューに出す表示名（最大 32 文字）と丸型アイコンを、自分の Discord に合わせて変えられます。
- アイコンは 6 色のプリセットか、任意の画像から選びます。画像は中央を正方形に切り抜き、`256×256` の PNG に作り直してアプリの領域にだけ保存します。元の画像は変更しません。

### 文字数カウンターと下書き・定型文

- 文字数を通常 **2,000** / Nitro **4,000** の上限に対して表示します。
- 下書きと定型文を一覧で管理し、検索・ピン留め・複製・名前変更・削除・「定型文から作成」ができます。最初の起動時に日本語の定型文を 3 件用意します。
- 保存形式は macOS と Android で共通の `library.json`（`schemaVersion: 1`）です。エクスポートとインポートでもう一方のアプリへ移せます。同じ ID の項目は、更新日時が新しい方を残します。
- Android では、ほかのアプリから共有されたテキストを新しい下書きとして受け取れます。

---

## クイックスタート

ビルド済みのバイナリは配布していません。以下の手順でソースからビルドします。

### macOS

必要なもの: macOS 14 以降、Swift 6 ツールチェーン（Xcode 16 以降、または同等の Command Line Tools）。

```bash
cd macos
swift test                    # 単体テスト
./scripts/build-app.sh        # macos/dist/Discord Editor.app を作成（アドホック署名）
open "dist/Discord Editor.app"
```

- 下書きは `~/Library/Application Support/DiscordEditor/library.json` に保存されます。
- 実データに触れずに試すには、`--demo` を付けて起動します。

  ```bash
  "dist/Discord Editor.app/Contents/MacOS/DiscordEditorApp" --demo --show-window
  ```

> [!IMPORTANT]
> `build-app.sh` が作るアプリは **アドホック署名** で、Apple の公証（notarization）を受けていません。自分でビルドしたアプリは通常そのまま起動できますが、別の Mac にコピーすると Gatekeeper に止められることがあります。その場合は Finder で右クリック →「開く」を選ぶか、内容を確認したうえで `xattr -dr com.apple.quarantine "Discord Editor.app"` を実行してください。

### Android

必要なもの: JDK 21、Android SDK（`platforms/android-36.1`、`build-tools/36.1.0`）。端末は Android 8.0（API 26）以降です。

```bash
cd android
./gradlew :core:test :app:testDebugUnitTest :app:lintDebug   # テストと lint
./scripts/build-apk.sh                                       # android/dist/discord-editor-android.apk を作成
adb install -r dist/discord-editor-android.apk
```

- `build-apk.sh` は `JAVA_HOME` が未設定なら `/usr/libexec/java_home -v 21` → Homebrew の `openjdk@21` → `PATH` 上の `java` の順に、`ANDROID_HOME` が未設定なら `$ANDROID_SDK_ROOT` → `~/Library/Android/sdk` → `~/Android/Sdk` の順に探します。
- `:app:testDebugUnitTest` は Robolectric で実際の Compose 画面を描画し、`412×915dp` の縦画面のスクリーンショットを `android/verify/` に書き出します。

> [!IMPORTANT]
> 生成される APK は **デバッグ鍵で署名** されたものです。自分の端末で試すためのもので、Google Play などでの配布には使えません。インストールには端末側で「提供元不明のアプリ」を許可する必要があります。

---

## プロジェクト構成と設計

```text
discord-editor/
├── macos/                         # Swift Package（macOS 14+）
│   ├── Sources/DiscordEditorCore/ # UI に依存しないロジック（装飾・パーサー・ANSI・日時・library.json）
│   ├── Sources/DiscordEditorApp/  # SwiftUI + AppKit のアプリ本体（メニューバー、ポップオーバー、プレビュー）
│   ├── Tests/DiscordEditorCoreTests/
│   └── scripts/build-app.sh
├── android/                       # Gradle マルチモジュール
│   ├── core/                      # 純粋な Kotlin/JVM モジュール（macOS の Core と同じ振る舞い）
│   ├── app/                       # Jetpack Compose / Material 3 のアプリ本体
│   └── scripts/build-apk.sh
├── docs/                          # 仕様（SPEC*.md）と受け入れ基準（ACCEPTANCE*.md）
└── assets/                        # README 用スクリーンショット
```

- **ロジックと UI の分離**: 装飾のトグル、行頭記法の切り替え、Markdown パーサー、ANSI SGR の生成と解析、日時タグ、文字数、`library.json` の読み書きは、macOS では `DiscordEditorCore`、Android では `:core` に置き、UI から独立してテストしています。2 つの Core は同じ仕様で実装し、Android のテストには macOS 版が出力した `library.json` を読み込む互換テストがあります。
- **文字列の安全な扱い**: CRLF・単独の CR・Unicode の行区切り（`U+2028` / `U+2029` / `U+0085`）を正規化し、日本語の多バイト文字、ZWJ 絵文字、国旗絵文字のサロゲートペアを途中で分割しないように選択範囲を補正します。
- **テスト**: macOS は Swift Testing、Android は JUnit と Robolectric（Compose の画面描画、ライフサイクル、プロフィール保存を含む）を使います。CI（`.github/workflows/ci.yml`）は macOS と Android の両方でテストとビルドを実行します。

---

## セキュリティとプライバシー

- ネットワーク通信、解析データの送信、アカウント連携は一切ありません。
- Android アプリは権限を 1 つも宣言しません（`INTERNET` もストレージ権限もありません）。ファイルの読み書きは、ユーザーが選んだファイルに限る Storage Access Framework だけで行います。`library.json` はクラウドバックアップと端末間転送から除外しています。
- `library.json` は一時ファイルを経由して原子的に書き込みます。読めないファイルは消さずに別名で退避します。

詳細と脆弱性の報告方法は [SECURITY.md](SECURITY.md) を参照してください。

## ライセンス

[MIT License](LICENSE) © 2026 ximanuki

Discord は Discord Inc. の商標です。このプロジェクトは Discord Inc. とは関係がなく、Discord Inc. による承認や支援も受けていません。
