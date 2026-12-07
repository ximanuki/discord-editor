<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/hero-banner-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/hero-banner-light.png">
    <img src="assets/hero-banner-light.png" alt="Discord Editor — macOS と Android で動く Discord 専用 Markdown エディタ。リアルタイムプレビュー、選択装飾、ANSI カラー、日時スタンプに対応" width="100%">
  </picture>
</p>

<h1 align="center">Discord Editor</h1>

<p align="center">
  <b>Discord に送る前の文章を、見た目どおりに書いて整える macOS / Android ネイティブエディタ。</b><br>
  <sub>A native macOS &amp; Android Markdown editor for Discord — live preview, selection formatting, ANSI colors, timestamp tags, and offline drafts.</sub>
</p>

<p align="center">
  <a href="#クイックスタート"><img src="https://img.shields.io/badge/macOS-14%2B_%C2%B7_Swift_6-2E2E2E?style=flat-square&labelColor=1C1C1C&logo=apple" alt="macOS 14+ · Swift 6"></a>
  <a href="#クイックスタート"><img src="https://img.shields.io/badge/Android-8.0%2B_%C2%B7_Kotlin_%C2%B7_Compose-2E2E2E?style=flat-square&labelColor=1C1C1C&logo=android" alt="Android 8.0+ · Kotlin · Jetpack Compose"></a>
  <a href="#セキュリティとプライバシー"><img src="https://img.shields.io/badge/Offline--First-Zero_Permissions-5865F2?style=flat-square&labelColor=1C1C1C" alt="Offline-First · Zero Permissions"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-2E2E2E?style=flat-square&labelColor=1C1C1C" alt="MIT License"></a>
</p>

Discord の入力欄は小さく、お知らせや長文を書いていると記号を打ち間違えたり、途中で Enter を押して書きかけのまま送ってしまいそうになったりします。ANSI カラーのエスケープ文字や `<t:UNIX:R>` の日時タグを、その都度外部サイトで生成して貼り付けるのも手間がかかります。

**Discord Editor** は、書く画面と Discord 風のプレビューを並べて表示する、完全オフラインのネイティブエディタです。文字を選んでワンタップ（ワンクリック）で装飾を付け外しでき、書き上がったらコピーまたは共有でそのまま Discord へ貼り付けられます。Discord アカウントへのログインも、外部との通信も一切行いません。

### Discord Editor で変わること

- **送信後の見た目をその場で確認**: 見出し・サブテキスト・スポイラー・引用・コードブロック・ANSI カラー・日時タグまで、入力と同時に Discord 風プレビュー（Dark / Light）へ反映します。
- **記号を手打ちせず、選んで装飾**: macOS は選択範囲のすぐそばに出るフローティングバー、Android はキーボード上の装飾リボンからワンアクションで付け外しできます。入れ子の装飾も崩しません。
- **ANSI カラーと日時タグもパレットから選ぶだけ**: 文字 8 色 × 背景 8 色のカラーパレットと、Discord 公式 7 形式の日時ピッカーを内蔵しています。
- **100% オフライン・権限ゼロで Mac と Android を行き来**: 通信・テレメトリ・Android 権限はすべてゼロ。共通の `library.json` で下書きと定型文をそのままやり取りできます。

> **English summary** — Discord Editor is an offline-first native Markdown editor for macOS (Swift 6 / SwiftUI + AppKit) and Android (Kotlin / Jetpack Compose) designed for writing Discord messages before you send them. It pairs a Markdown editor with a live Discord-style preview (Dark / Light), selection-based formatting, an ANSI color palette (8 foreground × 8 background + bold/underline), a `<t:UNIX:style>` timestamp picker covering all 7 Discord styles, a customizable preview name and avatar, a 2,000 / 4,000 character counter, and a shared `library.json` drafts &amp; templates library. Neither app connects to Discord or the network, telemetry is zero, and the Android app declares zero permissions. UI text is Japanese.

---

## 動作デモ

<p align="center">
  <img src="assets/demo-preview.gif" alt="Discord Editor の操作デモ — 選択装飾、ANSI カラー設定、日時タグ挿入、リアルタイムプレビューから Discord 用にコピーする一連の流れ" width="100%">
  <br>
  <sub><b>DEMO</b> — 文字を選んで装飾し、ANSI カラーや日時タグをパレットから入れて、そのままコピーするまでの一連の流れ。</sub>
</p>

---

## 主な機能

### 1. 書いてすぐ確かめられる、リアルタイム分割プレビューと選択装飾

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/card-editing-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/card-editing-light.png">
    <img src="assets/card-editing-light.png" alt="リアルタイム分割プレビュー、選択範囲フローティングバー、⌘⇧D クイック作成パネル、Android 装飾リボンの紹介カード" width="100%">
  </picture>
  <br>
  <sub><b>FIG. 01</b> — 左（上）に Markdown、右（下）に Discord プレビュー。macOS は選択範囲の近くに装飾バーが浮かび、<code>⌘⇧D</code> でどのアプリからでも呼び出せます。Android はキーボード上のリボンから OS メニューと競合せずに装飾できます。</sub>
</p>

- **Discord の主要記法をリアルタイム描画**: 見出し（`#` `##` `###`）、サブテキスト（`-#`）、太字・斜体・下線・取り消し線、スポイラー、インラインコード、コードブロック、ANSI カラーブロック、引用、箇条書き・番号付きリスト、マスクドリンク、日時タグに対応します。プレビューは **Dark / Light** をワンタップで切り替えられます。
- **プレビュー上で動きも確かめられる**: スポイラーはクリック（タップ）で開閉でき、日時タグはホバー（Android ではタップ）で曜日つきの完全な日時を表示します。
- **入れ子装飾を崩さないトグル**: 同じ装飾をもう一度選ぶと外れます。`**__text__**` の太字だけを外すと `__text__` が残るなど、複数の装飾を重ねても記号が崩れません。
- **プラットフォームに合わせた操作設計**:
  - **macOS**: テキストを選択すると、選択範囲の近くにフローティング装飾バー（B / I / U / S / 伏 / `</>` / リンク / 見出し / 色 / 解除）が表示されます。上部ツールバーからも同じ操作ができます。
  - **Android**: キーボードの上に装飾リボンを常駐させ、カーソル位置で有効な装飾を強調します。範囲選択中は「選択中: N 文字」と表示され、OS のコピー・貼り付けメニューとぶつからずに装飾できます。縦画面では **分割 / 入力 / プレビュー** を切り替え、幅 600dp 以上では左右 2 ペインで表示します。

---

### 2. 手打ちしにくい ANSI カラーと日時タグを、パレットから選ぶだけ

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/card-tools-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/card-tools-light.png">
    <img src="assets/card-tools-light.png" alt="ANSI 8×8 カラー、Discord 公式 7 形式の日時スタンプ、プロフィール設定、完全オフライン・権限ゼロ・共通 library.json の紹介カード" width="100%">
  </picture>
  <br>
  <sub><b>FIG. 02</b> — ANSI 8×8 カラー・7 種日時ピッカー・自分のアイコン確認に加え、完全オフライン・Android 権限ゼロ・Mac ↔ Android 共通 <code>library.json</code>（<code>schemaVersion: 1</code>）で下書きを共有できます。</sub>
</p>

- **ANSI カラーパレット**: 文字色 8 色 × 背景色 8 色に、太字・下線を組み合わせて選べます。選択範囲を ` ```ansi ` コードブロックで囲み、実際の ESC 文字（`0x1B`）を使った SGR シーケンスを書き込みます。すでに `ansi` ブロックの中にいるときは、新しいブロックを作らずその部分だけを色付けします。パレット内には選択テキストの見た目プレビューと、書き込まれるシーケンス（`ESC[1;35m…ESC[0m`）を同時に表示します。
- **Discord 日時スタンプピッカー**: `<t:UNIX:style>` タグを日付・時刻から生成します。**今 / +1時間 / +3時間 / 明日 21:00** のプリセットに加え、Discord 公式の 7 形式（`R` 相対時間、`f` `F` 日時、`d` `D` 日付、`t` `T` 時刻）を端末のロケールでの表示例つきで選べます。送信後は Discord 側で、読む人それぞれのタイムゾーンに合わせて表示されます。

> [!NOTE]
> ANSI カラーが着色されるのは **PC 版と Web 版の Discord のみ** です。モバイル版の Discord では、同じメッセージが色のないコード枠として表示されます。これは Discord 本体の仕様であり、このアプリ側では変更できません。

---

### 3. 書く流れを止めないクイック作成とキーボードショートカット

- **どこからでも開けるクイック作成パネル（macOS）**: メニューバー常駐、またはグローバルホットキー `⌘⇧D` で小型エディタを即座に開けます。長くなりそうならワンクリックで通常ウィンドウへ移れます。
- **通常 2,000 / Nitro 4,000 の文字数カウンター**: 現在の文字数と残り文字数を進捗バーつきで表示し、ワンタップで通常枠と Nitro 枠を切り替えられます。
- **Mac でも Android でも同じショートカット**: macOS では `⌘`、Android のハードウェアキーボードでは `Ctrl` または `Meta` で同じ操作ができます（macOS では `⌘/` で一覧を表示）。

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
| 全体（macOS） | サイドバー切替 / ショートカット一覧 | `⌘\` / `⌘/` |
| 全体（macOS） | クイック作成パネル（グローバル） | `⌘⇧D` |

---

### 4. 下書き・定型文の共有と、自分のアイコンでの見た目確認

- **下書きと定型文の整理**: 検索（タイトル・本文・タグ）・ピン留め・複製・名前変更・削除・「定型文から作成」に対応します。初回起動時には日本語の定型文を 3 件用意しています。Android では他アプリから共有されたテキストを新しい下書きとして受け取れます。
- **Mac ↔ Android で共通の保存形式**: どちらのアプリも同じ `library.json`（`schemaVersion: 1`）を読み書きします。エクスポートとインポートで下書き・定型文をそのまま移行でき、同じ ID の項目は更新日時が新しい方を残します。
- **自分の表示名とアイコンでプレビュー**: プレビューに出す表示名（最大 32 文字）と丸型アイコン（6 色プリセット、または手元の画像）を自分の Discord に合わせられます。選んだ画像は中央を正方形に切り抜いて `256×256` の PNG に作り直し、アプリ領域だけに保存します（元の画像は変更せず、EXIF などのメタデータも保持しません）。

---

## 実機スクリーンショット

以下の画面はすべて、実データに触れないデモ状態（macOS は `--demo`、Android はテスト用フィクスチャ）から撮影したロスレス PNG です。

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
      <img src="assets/macos-quick-panel.png" alt="メニューバーや ⌘⇧D から開くクイック作成パネル" width="100%"><br>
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

---

## クイックスタート

### ビルド済みのアプリをダウンロードする

[GitHub Releases](https://github.com/ximanuki/discord-editor/releases) から、最新版の次のファイルをダウンロードします。

| ファイル | 内容 |
| --- | --- |
| `discord-editor-macos-vX.Y.Z.zip` | macOS アプリ（macOS 14 以降・Apple Silicon） |
| `discord-editor-mcp-macos-vX.Y.Z.zip` | macOS 用のローカル MCP サーバー（[MCP サーバー連携](#mcp-サーバー連携) を参照） |
| `discord-editor-android-vX.Y.Z.apk` | Android アプリ（Android 8.0 以降） |
| `SHA256SUMS.txt` | 上記ファイルの SHA-256。`shasum -a 256 -c SHA256SUMS.txt` で改ざんがないか確かめられます |

#### macOS

1. zip を展開し、`Discord Editor.app` を「アプリケーション」フォルダへ移動します。
2. 初回だけ、Finder でアプリを右クリック（Control + クリック）→「開く」を選び、ダイアログでもう一度「開く」を押します。

> [!IMPORTANT]
> 配布しているアプリは **アドホック署名** で、Apple の公証（notarization）を受けていません。そのため、ダブルクリックで開くと Gatekeeper に「開発元を検証できません」と止められます。右クリック →「開く」でも開けない場合は、内容を確認したうえでターミナルから隔離属性を外してください。
>
> ```bash
> xattr -dr com.apple.quarantine "/Applications/Discord Editor.app"
> ```

#### Android

1. 端末のブラウザで `discord-editor-android-vX.Y.Z.apk` をダウンロードして開きます（パソコンからは `adb install -r discord-editor-android-vX.Y.Z.apk` でも入れられます）。
2. 「提供元不明のアプリ」の確認が出たら、APK を開いたアプリ（ブラウザやファイル管理アプリ）にインストールを許可します。

> [!IMPORTANT]
> 配布している APK は CI の **デバッグ鍵で署名** されたもので、Google Play などのストア配布には対応していません。別の鍵で署名した版（自分でビルドした APK など）が入っている場合は、署名が一致しないため、いったんアンインストールしてから入れ直してください。

### ソースからビルドする

#### macOS

必要な環境: macOS 14 以降、Swift 6 ツールチェーン（Xcode 16 以降、または同等の Command Line Tools）。

```bash
cd macos
swift test                    # 単体テスト（Core 140 件 + MCP 46 件）を実行
./scripts/build-app.sh        # macos/dist/Discord Editor.app を作成（アドホック署名、既定バージョン 0.2.0）
open "dist/Discord Editor.app"

swift build -c release        # MCP サーバー .build/release/DiscordEditorMCP も同時にビルドされる
python3 scripts/mcp-e2e.py    # MCP サーバーを実際の stdio で検証
```

- 下書きは `~/Library/Application Support/DiscordEditor/library.json` に保存されます。
- 実データに触れずに動作を試すには、`--demo` を付けて起動します。

  ```bash
  "dist/Discord Editor.app/Contents/MacOS/DiscordEditorApp" --demo --show-window
  ```

- 自分でビルドしたアプリを別の Mac へコピーした場合も、上の「ダウンロードする」と同じ Gatekeeper の手順が必要です。

#### Android

必要な環境: JDK 21、Android SDK（`platforms/android-36.1`、`build-tools/36.1.0`）。対象端末は Android 8.0（API 26）以降です。

```bash
cd android
./gradlew :core:test :app:testDebugUnitTest :app:lintDebug   # テストと lint を実行
./scripts/build-apk.sh                                       # android/dist/discord-editor-android.apk を作成
adb install -r dist/discord-editor-android.apk
```

- `build-apk.sh` は `JAVA_HOME` が未設定なら `/usr/libexec/java_home -v 21` → Homebrew の `openjdk@21` → `PATH` 上の `java` の順に、`ANDROID_HOME` が未設定なら `$ANDROID_SDK_ROOT` → `~/Library/Android/sdk` → `~/Android/Sdk` の順に自動探索します。
- `:app:testDebugUnitTest` は Robolectric で実際の Compose 画面を描画し、`412×915dp` の縦画面スクリーンショットを `android/verify/` に出力します。
- 生成される APK はローカルのデバッグ鍵で署名されます。自分の端末での利用・検証用です。

---

## MCP サーバー連携

`DiscordEditorMCP` は、Claude Desktop・Cursor・Claude Code などの MCP ホストから Discord Editor の装飾エンジンを呼び出せる、ローカル専用の [Model Context Protocol](https://modelcontextprotocol.io/) サーバーです。

- **ローカル stdio・完全オフライン**: 標準入出力で JSON-RPC 2.0 を話すだけで、ネットワーク通信は一切しません。外部パッケージにも依存していません。
- **アプリと同じエンジン**: macOS アプリの `DiscordEditorCore` をそのまま呼び出すため、入れ子の装飾解除や日本語・絵文字の扱いがアプリと一致します。GUI アプリのターゲットとは分離しています。
- **下書きを共有**: macOS アプリと同じ `library.json`（`schemaVersion: 1`）を読み書きします。`--library <path>` で別のファイルを指定すれば、実際の下書きに触れずに試せます。壊れたファイルや新しい版のファイルは上書きせず、エラーとして報告します。

| ツール | できること |
| --- | --- |
| `format_selection` | 太字・斜体・下線・取り消し線・スポイラー・コード・見出し・サブテキスト・引用・リスト・コードブロック・リンクの付け外し |
| `apply_ansi_color` | ANSI カラーブロックの作成と色付け・リセット（実際の ESC 文字を含む） |
| `format_timestamp` | `<t:UNIX:STYLE>` の日時タグを作成し、7 形式の日本語表示例を返す |
| `parse_markdown` | Discord Markdown を構造化 JSON にし、2,000 / 4,000 文字の上限を判定 |
| `library_list` / `library_save` / `library_delete` | 下書き・定型文の一覧・保存・削除（原子的書き込み） |

Claude Desktop などへの登録例:

```json
{
  "mcpServers": {
    "discord-editor": {
      "command": "/Users/YOU/bin/DiscordEditorMCP",
      "args": ["--library", "/Users/YOU/discord-editor-mcp/library.json"]
    }
  }
}
```

引数・出力例・エラー仕様は [docs/MCP.md](docs/MCP.md) にまとめています。起動中の macOS アプリは `library.json` の外部変更を自動で再読み込みし、入力中の下書きがある場合は他項目の追加・更新を安全に統合します（実際の下書きに触れずに試したいときは `--library` で別ファイルを指定できます）。

---

## バージョン番号とリリース手順

バージョンは [Semantic Versioning](https://semver.org/lang/ja/) に従い、Git タグ `vMAJOR.MINOR.PATCH`（例: `v0.2.0`）で表します。リリース候補は `vMAJOR.MINOR.PATCH-rc.N`（例: `v0.3.0-rc.1`）とし、GitHub Releases ではプレリリースとして公開されます。

| 対象 | タグ `v0.3.0-rc.1` を push したときの値 | タグなしのローカルビルド |
| --- | --- | --- |
| macOS `CFBundleShortVersionString` | `0.3.0`（数字以外の部分は除く） | `0.2.0`（`VERSION` 環境変数で変更可） |
| Android `versionName` | `0.3.0-rc.1`（`-PversionName`） | `0.2.0` |
| Android `versionCode` | `MAJOR×10000 + MINOR×100 + PATCH` = `300`（`-PversionCode`） | `1` |

リリースの手順:

```bash
git tag v0.2.0
git push origin v0.2.0
```

タグを push すると、`.github/workflows/ci.yml` が次を自動で行います。

1. macOS ジョブ: テスト・release ビルド・MCP の E2E 検証のあと、`build-app.sh` でアプリを作り、`codesign --verify` で署名を確かめてから zip にします。MCP サーバー単体もアドホック署名して、`README-MCP.txt` と一緒に zip にします。展開し直して署名をもう一度確かめます。
2. Android ジョブ: テスト・lint・APK ビルドのあと、`apksigner verify` で署名を確かめます。
3. Release ジョブ: 3 つの成果物と `SHA256SUMS.txt` を GitHub Release に添付し、日本語・英語のリリースノート（Gatekeeper の回避手順とデバッグ鍵署名の注意を含む）を付けます。同じタグで再実行すると、添付ファイルとノートを置き換えます。

---

## プロジェクト構成と設計

```text
discord-editor/
├── macos/                           # Swift Package（macOS 14+）
│   ├── Sources/DiscordEditorCore/   # UI 非依存ロジック（装飾・パーサー・ANSI・日時・library.json）
│   ├── Sources/DiscordEditorApp/    # SwiftUI + AppKit アプリ本体（メニューバー・ポップオーバー・プレビュー）
│   ├── Sources/DiscordEditorMCPLib/ # MCP サーバーのプロトコル処理と 7 ツール（Core だけに依存）
│   ├── Sources/DiscordEditorMCP/    # MCP サーバーの実行ファイル（stdio）
│   ├── Tests/DiscordEditorCoreTests/
│   ├── Tests/DiscordEditorMCPTests/
│   ├── packaging/README-MCP.txt     # MCP サーバーの配布 zip に同梱する説明
│   └── scripts/                     # build-app.sh・mcp-e2e.py（MCP の実プロセス検証）
├── android/                         # Gradle マルチモジュール
│   ├── core/                        # 純粋な Kotlin/JVM モジュール（macOS の Core と同一仕様）
│   ├── app/                         # Jetpack Compose / Material 3 アプリ本体
│   └── scripts/build-apk.sh
├── docs/                            # 仕様（SPEC*.md）・受け入れ基準（ACCEPTANCE*.md）・MCP.md・ANDROID-REGEX-AUDIT.md
└── assets/                          # README 用ビジュアル・スクリーンショット
```

- **ロジックと UI の分離・2 OS 間の仕様統一**: 装飾のトグル、行頭記法の切り替え、Markdown パーサー、ANSI SGR の生成と解析、日時タグ、文字数、`library.json` の読み書きは、macOS では `DiscordEditorCore`、Android では `:core` に分離し、UI に依存せずテストしています。Android のテストには macOS 版が出力した `library.json` を読み込む互換テストを含めています。
- **日本語と絵文字を壊さない文字列処理**: CRLF・単独 CR・Unicode 行区切り（`U+2028` / `U+2029` / `U+0085`）を正規化し、日本語の多バイト文字・ZWJ 絵文字・国旗絵文字のサロゲートペアを途中で割らないよう選択範囲を補正します。
- **テストと CI**: macOS は Swift Testing、Android は JUnit と Robolectric（Compose の画面描画・ライフサイクル・プロフィール保存を含む）で検証しています。`.github/workflows/ci.yml` で macOS・Android 双方のテストとビルド、MCP サーバーの実プロセス検証を自動実行し、`v*` タグでは GitHub Releases への配布まで行います。
- **Android 実機だけで起きる正規表現エラーの防止**: Android の正規表現エンジン（ICU）はデスクトップ JVM と違い、一部のフラグを受け付けません。JVM 上のテストでは再現できないため、起動経路・コンパイル済みパターンの反射検査・ソースの静的スキャンの 3 層で防いでいます。詳細は [docs/ANDROID-REGEX-AUDIT.md](docs/ANDROID-REGEX-AUDIT.md) を参照してください。

---

## セキュリティとプライバシー

- **100% オフライン・テレメトリゼロ**: ネットワーク通信、解析データの送信、アップデート確認、アカウント連携、Discord API 接続は一切行いません。書いた文章がアプリの外へ出るのは、自分でコピー・共有・エクスポートしたときだけです。
- **Android 権限ゼロ**: マニフェストに権限を 1 つも宣言していません（`INTERNET` もストレージ・メディア権限もありません）。ファイルの読み書きは Storage Access Framework のみを使い、ユーザーが選んだ 1 ファイルだけにアクセスします。`library.json` はクラウドバックアップと端末間転送からも除外しています。
- **安全なデータ保存**: `library.json` は一時ファイル経由で原子的に書き込み、クラッシュしても途中状態のファイルを残しません。読み込めないファイルは削除や上書きをせず別名で退避します。マスクドリンクは `http://` と `https://` のみ許可します。

設計の詳細と脆弱性の報告方法は [SECURITY.md](SECURITY.md) を参照してください。

---

## ライセンス

[MIT License](LICENSE) © 2026 ximanuki

Discord は Discord Inc. の商標です。このプロジェクトは Discord Inc. とは関係がなく、Discord Inc. による承認や支援も受けていません。
