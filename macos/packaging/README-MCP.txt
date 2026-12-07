Discord Editor MCP server (DiscordEditorMCP)
===========================================

A local Model Context Protocol (MCP) server for writing Discord messages.
It runs over stdio (newline-delimited JSON-RPC 2.0), never uses the network,
and reuses the exact formatting engine of the Discord Editor macOS app.

Discord 向けの文章を整えるローカル MCP サーバーです。標準入出力（stdio）だけで動き、
ネットワーク通信は一切しません。macOS 版 Discord Editor と同じ装飾エンジンを使います。

Requirements / 動作環境
-----------------------
macOS 14 or later, Apple Silicon. / macOS 14 以降・Apple Silicon。

1. Unblock the binary (Gatekeeper) / 初回の Gatekeeper 対策
-----------------------------------------------------------
The binary is ad-hoc signed and NOT notarized by Apple. After unzipping, review the
files and remove the quarantine attribute, otherwise macOS refuses to run it:

このバイナリはアドホック署名で、Apple の公証（notarization）は受けていません。
展開後、内容を確認したうえで隔離属性を外してください（外さないと macOS が実行を止めます）:

    xattr -dr com.apple.quarantine DiscordEditorMCP
    ./DiscordEditorMCP --version

Move it somewhere permanent, e.g. ~/bin/DiscordEditorMCP, and use that absolute path below.
置き場所を決めて（例: ~/bin/DiscordEditorMCP）、以下の設定ではその絶対パスを書きます。

2. Register it with an MCP host / MCP ホストへの登録
----------------------------------------------------
Claude Desktop (~/Library/Application Support/Claude/claude_desktop_config.json),
Cursor (~/.cursor/mcp.json) and most other hosts use the same shape:

    {
      "mcpServers": {
        "discord-editor": {
          "command": "/Users/YOU/bin/DiscordEditorMCP",
          "args": []
        }
      }
    }

To keep the server away from your real drafts, give it its own library file:
実際の下書きに触れずに試すには、別の library.json を指定します:

          "args": ["--library", "/Users/YOU/discord-editor-mcp-test/library.json"]

Claude Code:  claude mcp add discord-editor -- /Users/YOU/bin/DiscordEditorMCP

3. Tools / ツール
-----------------
format_selection   bold / italic / underline / strikethrough / spoiler / code,
                   heading1-3, cycle_heading, subtext, quote, bullet, numbered,
                   code_block, link, unlink, clear_formatting (nested markers kept)
apply_ansi_color   ANSI colour blocks with real ESC (0x1B) bytes, or reset
format_timestamp   <t:UNIX:STYLE> tags with Japanese previews of all 7 styles
parse_markdown     Discord Markdown -> structured JSON + character count (2,000 / 4,000)
library_list       list drafts / templates in library.json (read-only)
library_save       create / update a draft or template (atomic write)
library_delete     delete one entry (atomic write)

Offsets (start / end) are UTF-16 code units, the same as JavaScript string indices.
start / end は UTF-16 単位（JavaScript の文字列インデックスと同じ）です。
Offsets inside an emoji or other grapheme cluster are rejected with JSON-RPC -32602.
絵文字などの文字の途中を指す start / end は -32602 エラーで拒否します（target 指定が安全です）。

4. library.json
---------------
Resolution order / 参照先の優先順位:
  --library <path>  >  $DISCORD_EDITOR_LIBRARY_PATH  >
  ~/Library/Application Support/DiscordEditor/library.json  (shared with the macOS app)

- library_list never creates or rewrites the file.
- A corrupted file or a newer schemaVersion is reported as an error and left untouched.
- The running macOS app watches library.json and automatically reloads external changes from
  MCP (preserving unsaved local edits in the active draft while merging external changes to
  other items). Use --library with a separate file if you want to experiment without touching
  your real drafts.
- library_list はファイルを作成・変更しません。壊れたファイルや新しい schemaVersion は
  エラーとして報告し、上書きしません。
- 起動中の macOS アプリは library.json を監視しており、MCP からの追加・更新・削除を
  自動で再読み込みします（入力中の下書きがある場合はローカル編集を保持しつつ他項目を統合）。
  実際の下書きに触れずに試したいときは --library で別ファイルを指定してください。

Full documentation: docs/MCP.md in the source repository.
詳しい仕様はソースリポジトリの docs/MCP.md を参照してください。

License: MIT (see LICENSE).
