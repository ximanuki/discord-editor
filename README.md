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

現在、ビルド済みバイナリの配布は行っていません。手元の環境でソースからビルドして利用します。

### macOS

必要な環境: macOS 14 以降、Swift 6 ツールチェーン（Xcode 16 以降、または同等の Command Line Tools）。

```bash
cd macos
swift test                    # 単体テストを実行
./scripts/build-app.sh        # macos/dist/Discord Editor.app を作成（アドホック署名）
open "dist/Discord Editor.app"
```

- 下書きは `~/Library/Application Support/DiscordEditor/library.json` に保存されます。
- 実データに触れずに動作を試すには、`--demo` を付けて起動します。

  ```bash
  "dist/Discord Editor.app/Contents/MacOS/DiscordEditorApp" --demo --show-window
  ```

> [!IMPORTANT]
> `build-app.sh` が生成するアプリは **アドホック署名** であり、Apple の公証（notarization）を受けていません。自分でビルドした Mac ではそのまま起動できますが、別の Mac へコピーすると Gatekeeper に止められることがあります。その場合は Finder で右クリック →「開く」を選ぶか、内容を確認したうえで `xattr -dr com.apple.quarantine "Discord Editor.app"` を実行してください。

### Android

必要な環境: JDK 21、Android SDK（`platforms/android-36.1`、`build-tools/36.1.0`）。対象端末は Android 8.0（API 26）以降です。

```bash
cd android
./gradlew :core:test :app:testDebugUnitTest :app:lintDebug   # テストと lint を実行
./scripts/build-apk.sh                                       # android/dist/discord-editor-android.apk を作成
adb install -r dist/discord-editor-android.apk
```

- `build-apk.sh` は `JAVA_HOME` が未設定なら `/usr/libexec/java_home -v 21` → Homebrew の `openjdk@21` → `PATH` 上の `java` の順に、`ANDROID_HOME` が未設定なら `$ANDROID_SDK_ROOT` → `~/Library/Android/sdk` → `~/Android/Sdk` の順に自動探索します。
- `:app:testDebugUnitTest` は Robolectric で実際の Compose 画面を描画し、`412×915dp` の縦画面スクリーンショットを `android/verify/` に出力します。

> [!IMPORTANT]
> 生成される APK はローカルの **デバッグ鍵で署名** されたものです。自分の端末での利用・検証用であり、Google Play などのストア配布には使えません。インストール時には端末側で「提供元不明のアプリ」を許可する必要があります。

---

## プロジェクト構成と設計

```text
discord-editor/
├── macos/                         # Swift Package（macOS 14+）
│   ├── Sources/DiscordEditorCore/ # UI 非依存ロジック（装飾・パーサー・ANSI・日時・library.json）
│   ├── Sources/DiscordEditorApp/  # SwiftUI + AppKit アプリ本体（メニューバー・ポップオーバー・プレビュー）
│   ├── Tests/DiscordEditorCoreTests/
│   └── scripts/build-app.sh
├── android/                       # Gradle マルチモジュール
│   ├── core/                      # 純粋な Kotlin/JVM モジュール（macOS の Core と同一仕様）
│   ├── app/                       # Jetpack Compose / Material 3 アプリ本体
│   └── scripts/build-apk.sh
├── docs/                          # 仕様（SPEC*.md）と受け入れ基準（ACCEPTANCE*.md）
└── assets/                        # README 用ビジュアル・スクリーンショット
```

- **ロジックと UI の分離・2 OS 間の仕様統一**: 装飾のトグル、行頭記法の切り替え、Markdown パーサー、ANSI SGR の生成と解析、日時タグ、文字数、`library.json` の読み書きは、macOS では `DiscordEditorCore`、Android では `:core` に分離し、UI に依存せずテストしています。Android のテストには macOS 版が出力した `library.json` を読み込む互換テストを含めています。
- **日本語と絵文字を壊さない文字列処理**: CRLF・単独 CR・Unicode 行区切り（`U+2028` / `U+2029` / `U+0085`）を正規化し、日本語の多バイト文字・ZWJ 絵文字・国旗絵文字のサロゲートペアを途中で割らないよう選択範囲を補正します。
- **テストと CI**: macOS は Swift Testing、Android は JUnit と Robolectric（Compose の画面描画・ライフサイクル・プロフィール保存を含む）で検証しています。`.github/workflows/ci.yml` で macOS・Android 双方のテストとビルドを自動実行します。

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
