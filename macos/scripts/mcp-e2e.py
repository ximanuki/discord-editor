#!/usr/bin/env python3
"""End-to-end check of the DiscordEditorMCP binary as a real MCP client would use it.

Starts the server as a subprocess, talks newline-delimited JSON-RPC 2.0 over real stdin/stdout pipes,
and checks every tool plus the library safety rules. Uses only the Python standard library and a
temporary library.json, so it never touches the user's real library.

    python3 macos/scripts/mcp-e2e.py [--binary macos/.build/release/DiscordEditorMCP] [--save-library out.json]
"""
from __future__ import annotations

import argparse
import json
import os
import re
import select
import shutil
import subprocess
import sys
import tempfile
import uuid

ISO_DATE = re.compile(r"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?(Z|[+-]\d{2}:?\d{2})$")  # Android LibraryCodec.isoDate
PASSED: list[str] = []


def check(condition: bool, label: str, detail: object = "") -> None:
    if not condition:
        raise AssertionError(f"FAILED: {label} {detail}")
    PASSED.append(label)
    print(f"  ok  {label}")


class Client:
    def __init__(self, binary: str, library: str) -> None:
        env = {k: v for k, v in os.environ.items() if k != "DISCORD_EDITOR_LIBRARY_PATH"}
        self.proc = subprocess.Popen(
            [binary, "--library", library],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env,
        )
        self.next_id = 0

    def send_raw(self, line: str) -> None:
        assert self.proc.stdin is not None
        self.proc.stdin.write((line + "\n").encode("utf-8"))
        self.proc.stdin.flush()

    def read_line(self, timeout: float = 10.0) -> str:
        assert self.proc.stdout is not None
        ready, _, _ = select.select([self.proc.stdout], [], [], timeout)
        if not ready:
            raise AssertionError("FAILED: no response within timeout (stdout not flushed?)")
        line = self.proc.stdout.readline().decode("utf-8")
        if not line:
            raise AssertionError("FAILED: server closed stdout")
        return line

    def request(self, method: str, params: dict | None = None) -> dict:
        self.next_id += 1
        message: dict = {"jsonrpc": "2.0", "id": self.next_id, "method": method}
        if params is not None:
            message["params"] = params
        self.send_raw(json.dumps(message, ensure_ascii=False))
        response = json.loads(self.read_line())
        assert response.get("id") == self.next_id, f"id mismatch: {response}"
        return response

    def notify(self, method: str, params: dict | None = None) -> None:
        message: dict = {"jsonrpc": "2.0", "method": method}
        if params is not None:
            message["params"] = params
        self.send_raw(json.dumps(message))

    def call(self, name: str, arguments: dict) -> tuple[dict, bool, str]:
        response = self.request("tools/call", {"name": name, "arguments": arguments})
        if "error" in response:
            raise AssertionError(f"FAILED: {name} returned JSON-RPC error {response['error']}")
        result = response["result"]
        text = result["content"][0]["text"]
        assert result["content"][0]["type"] == "text"
        if result.get("isError"):
            return {}, True, text
        return json.loads(text), False, text

    def close(self) -> tuple[int, str]:
        assert self.proc.stdin is not None and self.proc.stderr is not None
        self.proc.stdin.close()
        code = self.proc.wait(timeout=10)
        stderr = self.proc.stderr.read().decode("utf-8")
        if self.proc.stdout is not None:
            rest = self.proc.stdout.read().decode("utf-8")
            if rest.strip():
                raise AssertionError(f"FAILED: unexpected extra stdout: {rest!r}")
        return code, stderr


def validate_library_codec(path: str) -> dict:
    """The same rules android/core LibraryCodec.decode enforces (strict schemaVersion 1)."""
    with open(path, encoding="utf-8") as handle:
        root = json.load(handle)
    check(isinstance(root, dict) and root.get("schemaVersion") == 1, "library.json schemaVersion == 1")
    items = root.get("items")
    check(isinstance(items, list), "library.json items is a list")
    for index, item in enumerate(items):
        uuid.UUID(item["id"])
        assert item["kind"] in ("draft", "template"), f"items[{index}].kind"
        assert isinstance(item["title"], str) and isinstance(item["content"], str), f"items[{index}] strings"
        assert "\r" not in item["content"], f"items[{index}] has CR"
        assert isinstance(item["tags"], list) and all(isinstance(t, str) for t in item["tags"]), f"items[{index}].tags"
        assert isinstance(item["pinned"], bool), f"items[{index}].pinned"
        assert ISO_DATE.match(item["updatedAt"]), f"items[{index}].updatedAt {item['updatedAt']}"
    check(True, f"all {len(items)} entries satisfy Android LibraryCodec rules (UUID / kind / tags / bool / ISO 8601)")
    return root


def main() -> int:
    here = os.path.dirname(os.path.abspath(__file__))
    parser = argparse.ArgumentParser()
    parser.add_argument("--binary", default=os.path.join(here, "..", ".build", "release", "DiscordEditorMCP"))
    parser.add_argument("--save-library", help="copy the generated library.json here (for the Android decode check)")
    args = parser.parse_args()
    binary = os.path.abspath(args.binary)
    if not os.access(binary, os.X_OK):
        print(f"binary not found: {binary} (run: cd macos && swift build -c release)", file=sys.stderr)
        return 2

    workdir = tempfile.mkdtemp(prefix="discord-editor-mcp-e2e-")
    library = os.path.join(workdir, "library.json")
    client = Client(binary, library)
    try:
        print(f"server: {binary}\nlibrary: {library}")

        print("[protocol]")
        init = client.request("initialize", {
            "protocolVersion": "2025-03-26", "capabilities": {}, "clientInfo": {"name": "mcp-e2e.py", "version": "1"},
        })["result"]
        check(init["protocolVersion"] == "2025-03-26", "initialize negotiates 2025-03-26")
        check(init["capabilities"] == {"tools": {}}, "capabilities.tools == {}")
        check(init["serverInfo"] == {"name": "discord-editor-mcp", "version": "0.2.0"}, "serverInfo name/version")
        client.notify("notifications/initialized")
        check(client.request("ping")["result"] == {}, "notification gave no output; ping -> {}")
        tools = client.request("tools/list")["result"]["tools"]
        names = [tool["name"] for tool in tools]
        check(len(tools) == 7, "tools/list returns 7 tools", names)
        check(all(t["inputSchema"].get("additionalProperties") is False for t in tools), "every inputSchema is closed")
        client.send_raw("{broken json")
        check(json.loads(client.read_line())["error"]["code"] == -32700, "malformed JSON -> -32700")
        check(client.request("no/such/method")["error"]["code"] == -32601, "unknown method -> -32601")
        bad = client.request("tools/call", {"name": "format_selection", "arguments": {"text": 42, "command": "bold"}})
        check(bad["error"]["code"] == -32602, "wrong argument type -> -32602")

        print("[format_selection]")
        payload, is_error, _ = client.call("format_selection", {"text": "**__太字と下線__**", "command": "bold", "target": "太字と下線"})
        check(not is_error and payload["text"] == "__太字と下線__", "bold removed, nested underline kept", payload.get("text"))
        check(payload["activeStyles"]["inline"] == ["underline"], "activeStyles.inline == [underline]")
        _, is_error, text = client.call("format_selection", {"text": "猫と猫", "command": "bold", "target": "猫"})
        check(is_error and "2 箇所" in text, "ambiguous target -> isError (text untouched)")

        print("[UTF-16 grapheme boundaries]")

        def rejected(name: str, arguments: dict) -> bool:
            response = client.request("tools/call", {"name": name, "arguments": arguments})
            return response.get("error", {}).get("code") == -32602

        check(rejected("format_selection", {"text": "a😀b", "command": "bold", "start": 1, "end": 2}), "format_selection a😀b 1..2 -> -32602")
        check(rejected("format_selection", {"text": "a😀b", "command": "bold", "start": 2, "end": 3}), "format_selection a😀b 2..3 -> -32602")
        payload, is_error, _ = client.call("format_selection", {"text": "a😀b", "command": "bold", "start": 1, "end": 3})
        check(not is_error and payload["text"] == "a**😀**b", "format_selection a😀b 1..3 -> a**😀**b", payload.get("text"))
        check(rejected("apply_ansi_color", {"text": "a😀b", "foreground": "red", "start": 2, "end": 4}), "apply_ansi_color a😀b 2..4 -> -32602")
        check(rejected("format_timestamp", {"unix": 0, "text": "a😀b", "start": 2}), "format_timestamp a😀b start=2 -> -32602")
        payload, is_error, _ = client.call("format_timestamp", {"unix": 0, "text": "a😀b", "start": 3})
        check(not is_error and payload["text"] == "a😀<t:0:F>b", "format_timestamp a😀b start=3 -> a😀<t:0:F>b", payload.get("text"))
        check(rejected("format_selection", {"text": "a🇯🇵b", "command": "bold", "start": 3}), "flag a🇯🇵b start=3 -> -32602")
        check(rejected("format_selection", {"text": "a👨\u200d👩\u200d👧b", "command": "italic", "start": 1, "end": 3}), "ZWJ family split -> -32602")
        check(rejected("format_selection", {"text": "a🇯🇵b", "command": "bold", "target": "🇯"}), "target splitting a flag -> -32602")

        print("[apply_ansi_color]")
        payload, is_error, _ = client.call("apply_ansi_color", {"text": "警告メッセージ", "foreground": "red", "bold": True})
        check(not is_error and "\x1b[" in payload["text"], "result text contains a real ESC byte (0x1B)", repr(payload.get("text")))
        check(payload["text"] == "```ansi\n\x1b[1;31m警告メッセージ\x1b[0m\n```", "new ```ansi block with ESC[1;31m … ESC[0m")
        check(payload["escapeSequence"] == "\x1b[1;31m" and payload["hasEscByte"] is True, "escapeSequence / hasEscByte")

        print("[format_timestamp]")
        payload, is_error, _ = client.call("format_timestamp", {"iso8601": "2026-12-12T21:00:00+09:00", "timeZone": "Asia/Tokyo"})
        check(not is_error and re.fullmatch(r"<t:\d+:F>", payload["tag"]) is not None, "tag <t:UNIX:F>", payload.get("tag"))
        check(payload["tag"] == "<t:1797076800:F>", "unix 1797076800 for 2026-12-12 21:00 JST")
        check(payload["formattedPreview"] == "2026年12月12日土曜日 21:00", "Japanese preview", payload.get("formattedPreview"))
        check(len(payload["allStyles"]) == 7, "allStyles lists 7 styles")

        print("[parse_markdown]")
        source = "# お知らせ\n開始 <t:1797076800:R>\n```ansi\n\x1b[1;32m参加枠\x1b[0m 残り 8\n```\n-# 補足"
        payload, is_error, _ = client.call("parse_markdown", {"text": source, "timeZone": "Asia/Tokyo"})
        types = [block["type"] for block in payload["blocks"]]
        check(not is_error and types == ["heading", "paragraph", "ansiBlock", "subtext"], "block structure", types)
        check(any(n["type"] == "timestamp" for n in payload["blocks"][1]["inlines"]), "timestamp inline node")
        span = payload["blocks"][2]["spans"][0]
        check(span["foreground"]["code"] == 32 and span["bold"] is True and span["text"] == "参加枠", "ANSI span fg/bold/text")
        check(payload["characterCount"]["unicodeScalars"] == len(source) and payload["characterCount"]["withinStandard2000"], "character count (Unicode scalars)")

        print("[library]")
        payload, is_error, text = client.call("library_save", {"title": "MCP からの下書き", "content": "**太字**\r\n2 行目", "tags": ["mcp"]})
        check(not is_error and payload["action"] == "created", "library_save creates a draft", text)
        entry_id = payload["entry"]["id"]
        check(payload["entry"]["content"] == "**太字**\n2 行目", "CRLF normalised to LF")
        check(payload["totalItems"] == 4 and payload["createdLibraryFile"] is True, "file created with the 3 starter templates + draft")
        payload, is_error, _ = client.call("library_list", {"kind": "draft"})
        check(not is_error and payload["exists"] and [i["id"] for i in payload["items"]] == [entry_id], "library_list returns the saved draft")
        validate_library_codec(library)

        with open(library, "rb") as handle:
            good = handle.read()
        broken = b'{"schemaVersion": 1, "items": [ {"id": oops'
        with open(library, "wb") as handle:
            handle.write(broken)
        for tool, arguments in [("library_list", {}), ("library_save", {"title": "x"}), ("library_delete", {"id": entry_id})]:
            _, is_error, text = client.call(tool, arguments)
            check(is_error and "変更していません" in text, f"{tool} on corrupted file -> isError")
        with open(library, "rb") as handle:
            check(handle.read() == broken, "corrupted file left byte-for-byte untouched")
        check(sorted(os.listdir(workdir)) == ["library.json"], "no backup / temp files created next to it")
        with open(library, "wb") as handle:
            handle.write(good)

        payload, is_error, _ = client.call("library_delete", {"id": entry_id})
        check(not is_error and payload["deleted"]["id"] == entry_id and payload["totalItems"] == 3, "library_delete removes the draft")
        _, is_error, _ = client.call("library_delete", {"id": entry_id})
        check(is_error, "deleting again -> isError")
        payload, _, _ = client.call("library_save", {"title": "Android 互換チェック用", "content": "||ネタバレ|| と \x1b[31m赤\x1b[0m", "tags": ["互換"], "pinned": True})
        validate_library_codec(library)
        if args.save_library:
            shutil.copyfile(library, args.save_library)
            print(f"  saved library.json -> {args.save_library}")
    finally:
        code, stderr = client.close()
    check(code == 0, "server exits 0 when stdin closes")
    check("ready (stdio)" in stderr, "diagnostics only on stderr", stderr.strip())
    shutil.rmtree(workdir, ignore_errors=True)
    print(f"\nALL {len(PASSED)} CHECKS PASSED")
    return 0


if __name__ == "__main__":
    sys.exit(main())
