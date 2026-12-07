import Foundation

/// `tools/list` definitions. Every schema is closed (`additionalProperties: false`) and the server enforces the
/// same rules, so a typo in an argument name is reported instead of silently ignored.
extension DiscordEditorTools {
    public static let toolNames = [
        "format_selection", "apply_ansi_color", "format_timestamp", "parse_markdown",
        "library_list", "library_save", "library_delete",
    ]

    static let formatCommands = [
        "bold", "italic", "underline", "strikethrough", "spoiler", "code",
        "heading1", "heading2", "heading3", "cycle_heading", "subtext", "quote", "bullet", "numbered",
        "code_block", "link", "unlink", "clear_formatting",
    ]

    static let foregroundNames = ["gray", "red", "green", "yellow", "blue", "pink", "cyan", "white"]
    static let backgroundNames = ["fireflyDarkBlue", "orange", "marbleBlue", "grayishTurquoise", "gray", "indigo", "lightGray", "white"]
    static let timestampStyles = ["t", "T", "d", "D", "f", "F", "R"]
    static let presets = ["now", "plus_1h", "plus_3h", "tomorrow_21"]

    private static func enumSchema(_ values: [String], _ description: String) -> JSONValue {
        ["type": "string", "enum": .array(values.map(JSONValue.string)), "description": .string(description)]
    }

    private static func strings(_ values: [String]) -> JSONValue { .array(values.map(JSONValue.string)) }

    private static func object(_ properties: [String: JSONValue], required: [String] = []) -> JSONValue {
        var schema: [String: JSONValue] = [
            "type": "object",
            "properties": .object(properties),
            "additionalProperties": false,
        ]
        if !required.isEmpty { schema["required"] = strings(required) }
        return .object(schema)
    }

    private static func tool(_ name: String, _ description: String, _ schema: JSONValue) -> JSONValue {
        ["name": .string(name), "description": .string(description), "inputSchema": schema]
    }

    /// Selection arguments shared by the text tools.
    private static let selectionProperties: [String: JSONValue] = [
        "start": ["type": "integer", "minimum": 0, "description": "Selection start in UTF-16 code units (JavaScript string index)."],
        "end": ["type": "integer", "minimum": 0, "description": "Selection end (exclusive) in UTF-16 code units. Omit for a caret at start."],
        "target": ["type": "string", "minLength": 1, "description": "Select this exact substring instead of start/end. Must be unique unless 'occurrence' is given."],
        "occurrence": ["type": "integer", "minimum": 1, "description": "1-based occurrence of 'target' to select when it appears more than once."],
    ]

    private static func merged(_ base: [String: JSONValue], _ extra: [String: JSONValue]) -> [String: JSONValue] {
        base.merging(extra) { _, new in new }
    }

    private static let timeZoneProperty: JSONValue = [
        "type": "string", "description": "IANA time zone ID used for previews, e.g. \"Asia/Tokyo\". Defaults to the system time zone.",
    ]

    public static let definitions: [JSONValue] = [
        tool(
            "format_selection",
            "Toggle Discord Markdown formatting on a selection exactly like the Discord Editor app (nested markers are kept: removing bold from **__x__** leaves __x__). "
                + "Without start/end/target the whole text is selected. Returns the new text, the new selection, the active styles and the Discord character count.",
            object(merged(selectionProperties, [
                "text": ["type": "string", "description": "The full message text (Discord Markdown)."],
                "command": enumSchema(formatCommands, "Formatting command. 'link' needs 'url'."),
                "url": ["type": "string", "description": "http(s) URL for the 'link' command."],
                "label": ["type": "string", "description": "Optional link label for 'link' (defaults to the selected text)."],
            ]), required: ["text", "command"])
        ),
        tool(
            "apply_ansi_color",
            "Colour a selection with Discord ANSI SGR codes. Outside a ```ansi block a new fenced block is created; inside one the selection is wrapped with ESC[..m … ESC[0m. "
                + "'reset: true' removes the SGR sequences inside the selection. Escapes are real ESC (0x1B) bytes. ANSI colours render on Discord desktop and web only.",
            object(merged(selectionProperties, [
                "text": ["type": "string", "description": "The full message text."],
                "foreground": [
                    "anyOf": [enumSchema(foregroundNames, "Foreground colour name."), ["type": "integer", "minimum": 30, "maximum": 37]],
                    "description": "Foreground colour: name or SGR code 30-37.",
                ],
                "background": [
                    "anyOf": [enumSchema(backgroundNames, "Background colour name."), ["type": "integer", "minimum": 40, "maximum": 47]],
                    "description": "Background colour: name or SGR code 40-47.",
                ],
                "bold": ["type": "boolean", "description": "SGR 1 (bold)."],
                "underline": ["type": "boolean", "description": "SGR 4 (underline)."],
                "reset": ["type": "boolean", "description": "Remove ANSI styling instead of applying it."],
            ]), required: ["text"])
        ),
        tool(
            "format_timestamp",
            "Build a Discord timestamp tag <t:UNIX:STYLE> with Japanese previews of all 7 styles. Give at most one of unix / iso8601 / preset (default preset 'now'). "
                + "When 'text' is given the tag is inserted at start/end/target (default: end of text); a caret inside an existing tag replaces that tag.",
            object(merged(selectionProperties, [
                "unix": ["type": "integer", "minimum": -8_640_000_000_000, "maximum": 8_640_000_000_000, "description": "Unix time in seconds."],
                "iso8601": ["type": "string", "description": "ISO 8601 date-time with offset, e.g. 2026-12-12T21:00:00+09:00."],
                "preset": enumSchema(presets, "Relative preset (tomorrow_21 = tomorrow 21:00 in timeZone)."),
                "style": enumSchema(timestampStyles, "t=short time, T=long time, d=short date, D=long date, f=short date/time, F=long date/time (default), R=relative."),
                "timeZone": timeZoneProperty,
                "text": ["type": "string", "description": "Optional message text to insert the tag into."],
            ]))
        ),
        tool(
            "parse_markdown",
            "Parse Discord Markdown into structured blocks (paragraph, heading, subtext, quote, bulletItem, numberedItem, codeBlock, ansiBlock, blank) with inline nodes, "
                + "and report the Discord character count (Unicode scalars) against the 2,000 / 4,000 limits.",
            object([
                "text": ["type": "string", "description": "The message text."],
                "timeZone": timeZoneProperty,
            ], required: ["text"])
        ),
        tool(
            "library_list",
            "List drafts and templates in the Discord Editor library.json (schemaVersion 1) shared with the macOS app. Read-only: never creates or rewrites the file. "
                + "A corrupted or newer-schema file is reported as an error and left untouched.",
            object([
                "kind": enumSchema(["all", "draft", "template"], "Which entries to list (default all)."),
                "query": ["type": "string", "description": "Case-insensitive search over title, content and tags."],
                "includeTemplatesIfNew": ["type": "boolean", "description": "When library.json does not exist yet, list the starter templates the app would create (not saved; ids are provisional)."],
            ])
        ),
        tool(
            "library_save",
            "Create or update a draft/template in library.json atomically. With 'id' the entry is updated; with 'fromTemplateId' a new draft is created from a template; "
                + "otherwise a new entry is created. If library.json does not exist it is created with the app's starter templates first.",
            object([
                "id": ["type": "string", "format": "uuid", "description": "Existing entry to update."],
                "kind": enumSchema(["draft", "template"], "Entry kind (default draft for new entries)."),
                "fromTemplateId": ["type": "string", "format": "uuid", "description": "Create a new draft from this template."],
                "title": ["type": "string", "description": "Title (blank keeps the current/default title)."],
                "content": ["type": "string", "description": "Message text (line endings are normalised to \\n)."],
                "tags": ["type": "array", "items": ["type": "string"], "description": "Replaces the tag list."],
                "pinned": ["type": "boolean", "description": "Pin to the top of the list."],
            ])
        ),
        tool(
            "library_delete",
            "Delete one draft/template by id from library.json and save atomically. An unknown id is an error and nothing is written.",
            object(["id": ["type": "string", "format": "uuid", "description": "Entry id to delete."]], required: ["id"])
        ),
    ]
}
