# Discord Editor MCP サーバー（`DiscordEditorMCP`）

`DiscordEditorMCP` は、Discord Editor の装飾エンジンを AI アシスタントや CLI から呼び出すための、ローカル専用の [Model Context Protocol](https://modelcontextprotocol.io/) サーバーです。標準入出力（stdio）で改行区切りの JSON-RPC 2.0 を話し、ネットワーク通信は一切しません。

- 装飾の付け外し・ANSI カラー・日時タグ・Markdown 解析・文字数判定は、macOS アプリと同じ `DiscordEditorCore` のコードをそのまま呼び出します。MCP 用に書き直したロジックはありません。
- 下書き・定型文は、macOS アプリと同じ `library.json`（`schemaVersion: 1`）を読み書きします。Android 版の `LibraryCodec` でもそのまま読める形式です。

---

## 1. 設計と選定理由

### Swift + `DiscordEditorCore` を直接使う理由

| 観点 | 内容 |
| --- | --- |
| 挙動の一致 | 入れ子の装飾解除（`**__x__**` の太字だけを外すと `__x__` が残る）、CRLF・`U+2028` の正規化、ANSI SGR の生成と解析、日時 7 形式の日本語表示は、すべて `DiscordEditorCore` の 140 件の単体テストで固定済みです。同じコードを呼べば、アプリと MCP の結果が食い違いません。ただし MCP では呼び出し側が UTF-16 の位置を直接指定できるため、サロゲートペアや書記素クラスタ（絵文字・国旗・ZWJ 結合・結合文字）の途中を指す `start` / `end` / `target` は、Core に渡す前に MCP 側で JSON-RPC エラー `-32602` として拒否します（4 章「共通: 選択範囲の指定」）。 |
| データの共有 | `LibraryStore`（一時ファイル経由の原子的書き込み、ISO 8601 の日付、`sortedKeys` の整形）を共有するため、`library.json` の差分がゼロになります。 |
| GUI と分離 | `macos/Package.swift` に `DiscordEditorMCPLib`（ライブラリ）と `DiscordEditorMCP`（実行ファイル）を独立したターゲットとして追加しました。依存先は `DiscordEditorCore` だけで、SwiftUI / AppKit の GUI には依存しません。 |
| オフライン・依存ゼロ | 外部パッケージを追加していません（`dependencies` は空のまま）。JSON-RPC と JSON Schema は Foundation だけで実装しています。 |
| 検証のしやすさ | プロトコル処理は `MCPServer.handle(line:)` という入出力から独立した関数なので、プロセスを起動せずに単体テストできます（`DiscordEditorMCPTests`）。実プロセスの stdio は `macos/scripts/mcp-e2e.py` で検証します。 |

### 今後の拡張（Linux / Windows）

現時点の配布物は macOS（Apple Silicon）用のみです。`DiscordEditorCore` は Foundation の `NSString` / `NSRegularExpression` / `DateFormatter` に依存しているため、Linux や Windows でそのまま動くかは検証していません。macOS 以外へ広げる場合は、Android 版と同一仕様で JVM 上でテスト済みの Kotlin `:core` を薄く包んだ MCP サーバー（JVM 実行）にする案が有力です。その場合もツール名・引数・出力形式は本書の仕様に合わせます。

---

## 2. 起動方法

動作環境: **macOS 14 以降**（`macos/Package.swift` の `.macOS(.v14)`）。配布しているビルド済みバイナリは Apple Silicon（arm64）用です。

```text
DiscordEditorMCP [--library <path>] [--version] [--help]
```

| オプション | 内容 |
| --- | --- |
| `--library <path>` | 読み書きする `library.json` のパス。`~` と相対パスも使えます。 |
| `--version` | `discord-editor-mcp 0.2.0` を表示して終了します。 |
| `--help` | 使い方を表示して終了します。 |

`library.json` の参照先は、次の優先順位で決まります。

1. `--library <path>`
2. 環境変数 `DISCORD_EDITOR_LIBRARY_PATH`
3. `~/Library/Application Support/DiscordEditor/library.json`（macOS アプリと共有。`LibraryStore.defaultURL()`）

試すときやテストでは `--library` で一時ファイルを指定すると、実際の下書きに一切触れません。

### 入手とビルド

- **ビルド済み**: [GitHub Releases](https://github.com/ximanuki/discord-editor/releases) の `discord-editor-mcp-macos-vX.Y.Z.zip`。アドホック署名で Apple の公証を受けていないため、展開後に `xattr -dr com.apple.quarantine DiscordEditorMCP` で隔離属性を外してください。
- **ソースから**:

  ```bash
  cd macos
  swift build -c release
  .build/release/DiscordEditorMCP --version
  ```

### MCP ホストの設定例

Claude Desktop（`~/Library/Application Support/Claude/claude_desktop_config.json`）、Cursor（`~/.cursor/mcp.json`）など、stdio サーバーに対応したホストは同じ形で登録できます。`command` には実行ファイルの絶対パスを書きます。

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

`args` を空にすると macOS アプリと同じ `library.json` を使います。Claude Code では次のように登録します。

```bash
claude mcp add discord-editor -- /Users/YOU/bin/DiscordEditorMCP
```

### macOS アプリと同じ `library.json` を同時に使うときの挙動

起動中の macOS アプリは `library.json`（親ディレクトリとファイル本体）を監視しており、`DiscordEditorMCP` の `library_save` / `library_delete` や外部からの原子的置換を自動的に再読み込みします（アプリのアクティブ化時にも念のため再確認します）。

- **未保存の編集がないとき**: MCP からの追加・更新・削除がそのままアプリへ反映されます。表示中の下書きが削除された場合は、残っている別項目へ安全に切り替わります。
- **編集中（未保存・IME 変換中）のとき**: 入力中のテキストは上書きせず保持したまま、他項目の追加・更新・削除だけをメモリへ統合するため、次の自動保存で MCP 側の追加分が消えることはありません。同じ下書きが両側で同時に書き換わった場合は、アプリで入力中の内容を優先します。
- **検証や試行のとき**: 実際の下書きに触れずに試したい場合は、これまでどおり `--library` で別のファイルを指定してください（アプリの `--demo` モードは監視も読み書きも行いません）。

---

## 3. プロトコル

| 項目 | 仕様 |
| --- | --- |
| トランスポート | stdio。1 行に 1 つの JSON-RPC 2.0 メッセージ（UTF-8）。 |
| プロトコル版 | `2025-03-26` と `2024-11-05`。クライアントが要求した版がどちらかならその版、それ以外なら `2025-03-26` を返します。 |
| stdout | JSON-RPC の応答だけを 1 行ずつ書き、書くたびに即座に送り出します（バッファリングなし）。 |
| stderr | 起動メッセージなどの診断だけを書きます。 |
| 終了 | stdin が閉じると終了コード 0 で終了します。 |
| バッチ | JSON 配列で送られた複数のリクエストにも応答します（通知への応答は含めません）。 |

### 対応メソッド

| メソッド | 応答 |
| --- | --- |
| `initialize` | `protocolVersion`、`capabilities: { "tools": {} }`、`serverInfo: { "name": "discord-editor-mcp", "version": "0.2.0" }`、`instructions` |
| `notifications/initialized` ほか通知 | 何も出力しません（`id` のないメッセージはすべて通知として扱います）。 |
| `ping` | `{}` |
| `tools/list` | 7 ツールの定義。`inputSchema` はすべて `additionalProperties: false` です。 |
| `tools/call` | `{ "content": [{ "type": "text", "text": "<JSON>" }], "isError": false }`。`text` はツール結果の JSON 文字列です。 |

### エラーの返し方

ツールの引数そのものが解釈できない場合は JSON-RPC のエラー、引数は正しいがテキストやライブラリの状態のせいで実行できない場合はツール結果の `isError: true` で返します。どちらの場合もテキストやファイルは変更しません。

| 種類 | 返し方 | 例 |
| --- | --- | --- |
| 不正な JSON | `-32700` Parse error（`id: null`） | 行が JSON として読めない |
| 不正なリクエスト | `-32600` Invalid Request | `jsonrpc` が `"2.0"` でない、`id` が `null`、メッセージがオブジェクトでない |
| 未対応のメソッド | `-32601` Method not found | `resources/list` など |
| 引数の誤り | `-32602` Invalid params | 必須引数がない、型が違う、未定義の引数名、`enum` 外の値、UUID・ISO 8601・タイムゾーンの書式違い、`start > end`、`start` / `end` / `target` がサロゲートペアや書記素クラスタの途中を指す、`unix` と `preset` の同時指定、`link` に `url` がない、http(s) 以外の URL |
| 実行できない | `isError: true`（本文に日本語＋英語の理由） | `target` が見つからない・複数ある、`end` がテキスト長を超える、`library.json` が壊れている・`schemaVersion` が新しい、指定した `id` がない |

---

## 4. ツール仕様

### 共通: 選択範囲の指定（`format_selection` / `apply_ansi_color` / `format_timestamp`）

| 引数 | 型 | 内容 |
| --- | --- | --- |
| `start` | integer ≥ 0 | 選択開始位置。**UTF-16 単位**（JavaScript の `String` のインデックスと同じ）。絵文字 `👍` は 2 単位です。 |
| `end` | integer ≥ 0 | 選択終了位置（この位置は含みません）。省略すると `start` の位置のキャレットになります。 |
| `target` | string | この文字列と完全一致する範囲を選びます。`start` / `end` とは同時に使えません。 |
| `occurrence` | integer ≥ 1 | `target` が複数あるときに何番目を選ぶか（1 始まり）。 |

`start` / `end` がサロゲートペアや書記素クラスタの途中を指す場合（例: `"a😀b"` の `start: 2`、`"a🇯🇵b"` の `start: 3`）は、`U+FFFD` に壊したり近い境界へ丸めたりせず、JSON-RPC エラー `-32602` で拒否します。エラー文には、その文字の正しい境界（例: `1..<3` なら `1` か `3`）を日本語と英語で示します。`target` が一致した範囲も同じ検査をします（`"🇯"` だけを `"a🇯🇵b"` から選ぶ指定は拒否）。絵文字を含むテキストでは、位置を計算するより `target` で指定するほうが安全です。

どれも省略した場合、`format_selection` と `apply_ansi_color` はテキスト全体を、`format_timestamp` はテキスト末尾のキャレットを対象にします。`target` が複数見つかり `occurrence` もない場合は、候補の開始位置を添えて `isError: true` を返します。

結果の `selection` は `{ start, end, length, selectedText }`、`characterCount` は次の形です。Discord と同じく Unicode スカラー値の数で数えます（ANSI のエスケープ文字や Markdown の記号も 1 文字ずつ数えます）。

```json
{
  "count": 19, "unicodeScalars": 19, "utf16Length": 19,
  "withinStandard2000": true, "withinNitro4000": true,
  "limit2000": { "limit": 2000, "remaining": 1981, "status": "normal", "withinLimit": true, "display": "19 / 2,000" },
  "limit4000": { "limit": 4000, "remaining": 3981, "status": "normal", "withinLimit": true, "display": "19 / 4,000" }
}
```

`status` は `normal`（上限の 90% 以下）、`warning`（90% 超）、`over`（上限超）のいずれかです。

### 4.1 `format_selection`

選択範囲の装飾を、アプリのツールバーと同じ規則で付け外しします（`FormattingEngine.apply`）。

| 引数 | 型 | 必須 | 内容 |
| --- | --- | --- | --- |
| `text` | string | ✓ | 本文 |
| `command` | enum | ✓ | `bold` `italic` `underline` `strikethrough` `spoiler` `code` `heading1` `heading2` `heading3` `cycle_heading` `subtext` `quote` `bullet` `numbered` `code_block` `link` `unlink` `clear_formatting` |
| `url` | string |  | `link` のときに必須。`http://` か `https://` の絶対 URL |
| `label` | string |  | `link` の表示名（省略時は選択中の文字列） |
| `start` `end` `target` `occurrence` |  |  | 選択範囲 |

戻り値: `command`、`changed`（本文が変わったか）、`text`、`selection`（適用後の選択範囲）、`activeStyles`、`characterCount`。`activeStyles` は適用後の選択範囲の状態（`FormattingEngine.state`）です。

```json
// 入力: { "text": "**__太字と下線__**", "command": "bold", "target": "太字と下線" }
{
  "command": "bold", "changed": true,
  "text": "__太字と下線__",
  "selection": { "start": 2, "end": 7, "length": 5, "selectedText": "太字と下線" },
  "activeStyles": {
    "inline": ["underline"], "lines": [], "headingLevel": null,
    "inCodeBlock": false, "inANSIBlock": false, "ansiStyle": null, "link": null
  },
  "characterCount": { "count": 9, "...": "..." }
}
```

### 4.2 `apply_ansi_color`

` ```ansi ` ブロックで使う ANSI SGR の色・装飾を付けます（`ANSIFormatter.apply` / `ANSIFormatter.reset`）。ANSI ブロックの外を選んだ場合は新しい ` ```ansi ` ブロックで囲み、ブロックの中なら選択範囲を `ESC[..m … ESC[0m` で囲みます。` ```js ` など別言語のブロックの中なら、言語名を `ansi` に切り替えます。

| 引数 | 型 | 内容 |
| --- | --- | --- |
| `text` | string（必須） | 本文 |
| `foreground` | 色名または 30–37 | `gray` `red` `green` `yellow` `blue` `pink` `cyan` `white` |
| `background` | 色名または 40–47 | `fireflyDarkBlue` `orange` `marbleBlue` `grayishTurquoise` `gray` `indigo` `lightGray` `white` |
| `bold` / `underline` | boolean | SGR 1 / SGR 4 |
| `reset` | boolean | `true` で選択範囲内の SGR を取り除きます。色の指定とは同時に使えません。 |
| `start` `end` `target` `occurrence` |  | 選択範囲 |

色も装飾も `reset` も指定しない場合は `-32602` です。

戻り値: `changed`、`text`、`selection`、`escapeSequence`（実際の ESC バイト `0x1B` を含む文字列。JSON では `\u001b` と表記されます）、`escapeSequenceVisible`（ESC を `\u001B` の 6 文字に置き換えた確認用の文字列）、`hasEscByte`、`style`、`ansiSpans`（結果の ANSI ブロックを解析したスパン）、`note`、`characterCount`、変更がなかった場合のみ `warning`。

```json
// 入力: { "text": "赤い文字", "foreground": "red", "bold": true }
{
  "text": "```ansi\n\u001b[1;31m赤い文字\u001b[0m\n```",
  "escapeSequence": "\u001b[1;31m",
  "hasEscByte": true,
  "note": "ANSI カラーは PC（デスクトップ）版・Web 版 Discord でのみ着色されます。モバイル版では色なしの等幅テキストとして表示されます。 / …"
}
```

### 4.3 `format_timestamp`

Discord の日時タグ `<t:UNIX:STYLE>` を作り、7 形式すべての日本語表示例を返します（`TimestampTag` / `DiscordTimestampFormatter` / `TimestampPreset`）。

| 引数 | 型 | 内容 |
| --- | --- | --- |
| `unix` | integer | Unix 時刻（秒）。±8,640,000,000,000 秒（Discord が表示できる範囲）まで |
| `iso8601` | string | オフセット付きの ISO 8601。例 `2026-12-12T21:00:00+09:00` |
| `preset` | enum | `now` `plus_1h` `plus_3h` `tomorrow_21`（`timeZone` での翌日 21:00） |
| `style` | enum | `t` `T` `d` `D` `f` `F`（既定） `R` |
| `timeZone` | string | IANA の ID（例 `Asia/Tokyo`）。省略時はシステムのタイムゾーン |
| `text` | string | 指定すると、選択範囲（既定は末尾）にタグを挿入した本文も返します。キャレットが既存のタグの中にあれば、そのタグを置き換えます |
| `start` `end` `target` `occurrence` |  | `text` の中の挿入位置 |

`unix` / `iso8601` / `preset` は 1 つまで指定できます。どれもなければ `preset: "now"` です。

```json
// 入力: { "iso8601": "2026-12-12T21:00:00+09:00", "style": "R", "timeZone": "Asia/Tokyo", "text": "開始：" }
{
  "tag": "<t:1797076800:R>", "unix": 1797076800, "style": "R", "styleLabel": "相対時間・定番",
  "formattedPreview": "5日後", "tooltip": "2026年12月12日 土曜日 21:00",
  "iso8601": "2026-12-12T21:00:00+09:00", "timeZone": "Asia/Tokyo", "source": "iso8601",
  "allStyles": [
    { "style": "R", "label": "相対時間・定番", "tag": "<t:1797076800:R>", "preview": "5日後" },
    { "style": "f", "label": "短い日時", "tag": "<t:1797076800:f>", "preview": "2026年12月12日 21:00" },
    { "style": "F", "label": "曜日つき日時", "tag": "<t:1797076800:F>", "preview": "2026年12月12日土曜日 21:00" },
    { "style": "d", "label": "日付・短", "tag": "<t:1797076800:d>", "preview": "2026/12/12" },
    { "style": "D", "label": "日付・長", "tag": "<t:1797076800:D>", "preview": "2026年12月12日" },
    { "style": "t", "label": "時刻・短", "tag": "<t:1797076800:t>", "preview": "21:00" },
    { "style": "T", "label": "時刻・秒つき", "tag": "<t:1797076800:T>", "preview": "21:00:00" }
  ],
  "text": "開始：<t:1797076800:R>",
  "selection": { "start": 19, "end": 19, "length": 0, "selectedText": "" },
  "replacedExistingTag": null
}
```

`R`（相対時間）の表示は、呼び出した時刻を基準に計算します。

### 4.4 `parse_markdown`

Discord Markdown を構造化 JSON にし（`MarkdownParser.parse`）、文字数を判定します。

| 引数 | 型 | 内容 |
| --- | --- | --- |
| `text` | string（必須） | 本文。CRLF・CR・`U+2028` などは `\n` に正規化してから解析します |
| `timeZone` | string | 日時タグの `preview` に使うタイムゾーン |

戻り値: `normalizedText`、`lineEndingsNormalized`、`characterCount`、`blockCount`、`blocks`、`timeZone`。

| ブロック `type` | 追加の項目 |
| --- | --- |
| `paragraph` / `subtext` / `bulletItem` | `inlines`、`plainText` |
| `heading` | `level`（1–3）、`inlines`、`plainText` |
| `numberedItem` | `number`、`inlines`、`plainText` |
| `quote` | `children`（ブロックの配列） |
| `codeBlock` | `language`、`code`、`plainText` |
| `ansiBlock` | `spans`（各 `text`・`foreground`・`background`・`bold`・`underline`）、`plainText` |
| `blank` | なし |

インラインノードの `type` は `text`（`text`）、`bold` `italic` `underline` `strikethrough` `spoiler`（`children`、`plainText`）、`code`（`text`）、`link`（`url`、`children`、`plainText`）、`timestamp`（`unix`、`style`、`tag`、`preview`）です。

```json
// 入力: "## 告知\n**集合** <t:1797076800:R>\n```ansi\n\u001b[1;31m残り 8 名\u001b[0m\n```"
{
  "blockCount": 3,
  "blocks": [
    { "type": "heading", "level": 2, "plainText": "告知", "inlines": [{ "type": "text", "text": "告知" }] },
    { "type": "paragraph", "plainText": "集合 <t:1797076800:R>", "inlines": [
      { "type": "bold", "plainText": "集合", "children": [{ "type": "text", "text": "集合" }] },
      { "type": "text", "text": " " },
      { "type": "timestamp", "unix": 1797076800, "style": "R", "tag": "<t:1797076800:R>", "preview": "5日後" }
    ] },
    { "type": "ansiBlock", "plainText": "残り 8 名", "spans": [
      { "text": "残り 8 名", "bold": true, "underline": false, "background": null,
        "foreground": { "name": "red", "code": 31, "japaneseName": "赤", "hex": "#dc322f" } }
    ] }
  ],
  "characterCount": { "count": 59, "withinStandard2000": true, "withinNitro4000": true, "...": "..." }
}
```

### 4.5 `library_list`

`library.json` の下書き・定型文を一覧します。**ファイルを作成・変更することはありません。**

| 引数 | 型 | 内容 |
| --- | --- | --- |
| `kind` | enum | `all`（既定） `draft` `template` |
| `query` | string | タイトル・本文・タグを大文字小文字を区別せずに検索 |
| `includeTemplatesIfNew` | boolean | `library.json` がまだない場合に、アプリ初回起動時に作られる定型文 3 件を表示します（保存はしません。`id` は呼ぶたびに変わる仮の値です） |

戻り値: `schemaVersion`、`libraryPath`、`exists`、`persisted`、`count`、`totalItems`、`items`、`note`。`items` の各要素は `id`（大文字の UUID）、`kind`、`title`、`content`、`tags`、`pinned`、`updatedAt`（ISO 8601）、`characterCount` です。並び順はアプリと同じで、`all` は下書き → 定型文の順、それぞれピン留め → 更新日時の新しい順です。

### 4.6 `library_save`

下書きまたは定型文を保存します。保存は `LibraryStore.save`（一時ファイルに書いてから置き換える原子的書き込み）です。

| 引数 | 型 | 内容 |
| --- | --- | --- |
| `id` | UUID | 既存のエントリーを更新します。存在しない `id` は `isError: true` |
| `kind` | enum | `draft`（新規の既定） `template`。`id` と一緒に指定すると種類を変更します |
| `fromTemplateId` | UUID | この定型文から新しい下書きを作ります（`id` とは同時に使えません） |
| `title` | string | 前後の空白を除いて保存。空なら現在の題名（新規は「無題の下書き」「新しい定型文」） |
| `content` | string | 改行は `LineEndings.normalize` で `\n` に揃えます |
| `tags` | string[] | タグを置き換えます（空白だけのタグは除きます） |
| `pinned` | boolean | ピン留め |

戻り値: `action`（`created` / `createdFromTemplate` / `updated` / `unchanged`）、`changed`、`createdLibraryFile`、`schemaVersion`、`libraryPath`、`entry`、`totalItems`。内容が変わらない更新はファイルに書かず `unchanged` を返します。

`library.json` がまだない場合は、アプリの初回起動と同じく定型文 3 件を入れてからエントリーを追加して作成します。こうしておくと、MCP が先にファイルを作っても、アプリから定型文が消えません。

### 4.7 `library_delete`

| 引数 | 型 | 内容 |
| --- | --- | --- |
| `id` | UUID（必須） | 削除するエントリー |

戻り値: `deleted`（削除したエントリー）、`schemaVersion`、`libraryPath`、`totalItems`。存在しない `id`、または `library.json` がない場合は `isError: true` を返し、何も書きません。

### `library.json` を守る規則

- 読み込めないファイル（JSON として壊れている、項目が欠けている、日付が ISO 8601 でない）や、`schemaVersion` が 2 以上のファイルは、3 つのツールすべてで `isError: true` を返し、**上書き・移動・退避を一切しません**。macOS アプリは起動時に読めないファイルを別名へ退避しますが、MCP サーバーはファイルに触れずに報告だけします。
- 保存する JSON は macOS アプリと同じ `LibraryStore` の出力（`schemaVersion: 1`、`sortedKeys`、ISO 8601 の日付）です。Android の `LibraryCodec.decode` で読めることを `:core` のテスト（`decodes the library json written by the DiscordEditorMCP server`）で確認しています。

---

## 5. 検証

| 検証 | コマンド | 内容 |
| --- | --- | --- |
| 単体テスト | `cd macos && swift test` | `DiscordEditorMCPTests` 46 件（プロトコル、エラーコード、7 ツール、Core との一致、書記素境界の拒否、破損ファイルの非破壊、CLI 引数、ライブ再読み込み連携）。既存の `DiscordEditorCoreTests` 140 件と合わせて実行されます |
| 実プロセス E2E | `python3 macos/scripts/mcp-e2e.py` | release ビルドの実行ファイルを子プロセスで起動し、実際の stdio パイプで `initialize` → `notifications/initialized` → `ping` → `tools/list` → 7 ツール → 破損ファイルの非破壊確認までを順に検証します。CI の macOS ジョブでも毎回実行します |
| Android 互換 | `cd android && ./gradlew :core:test` | MCP が書いた `library.json`（`android/core/src/test/resources/mcp-library-v1.json`）を `LibraryCodec` で読み、再エンコードしてバイト単位で一致することを確認します |
