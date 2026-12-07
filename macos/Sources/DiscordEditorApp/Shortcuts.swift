import AppKit
import DiscordEditorCore

/// High-level actions reachable from shortcuts, menus, toolbars and the floating bar.
enum AppAction: Equatable {
    case format(FormattingCommand)
    case link
    case ansiPalette
    case timestamp
    case copy
    case toggleSidebar
    case toggleCheatsheet

    /// Actions that edit the active draft; they only run while a Markdown editor has keyboard focus.
    var editsDocument: Bool {
        switch self {
        case .format, .link, .ansiPalette, .timestamp: true
        case .copy, .toggleSidebar, .toggleCheatsheet: false
        }
    }

    @MainActor
    func perform(on store: EditorDocumentStore) {
        switch self {
        case .format(let command): store.perform(command)
        case .link: store.openLinkPopover()
        case .ansiPalette: store.openANSIPalette()
        case .timestamp: store.openTimestampPicker()
        case .copy: store.copyToClipboard()
        case .toggleSidebar: store.toggleSidebar()
        case .toggleCheatsheet: store.toggleCheatsheet()
        }
    }
}

/// One keyboard shortcut definition (shared by the key monitor, the menu bar and the cheatsheet).
struct ShortcutSpec: Identifiable {
    let id: String
    let title: String
    let group: String
    let display: String
    /// Menu key equivalent (lowercase character).
    let key: String
    let modifiers: NSEvent.ModifierFlags
    /// Physical key codes (ANSI + JIS) that also match — only for digits and punctuation that change with Shift.
    /// Letters match by character alone so non-QWERTY layouts (Dvorak ⌘C / ⌘X …) are never hijacked.
    let keyCodes: [UInt16]
    let action: AppAction

    func matches(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard flags == modifiers else { return false }
        if keyCodes.contains(event.keyCode) { return true }
        guard let chars = event.charactersIgnoringModifiers?.lowercased() else { return false }
        return chars == key
    }
}

enum Shortcuts {
    static let all: [ShortcutSpec] = [
        ShortcutSpec(id: "bold", title: "太字", group: "インライン", display: "⌘B", key: "b", modifiers: [.command], keyCodes: [], action: .format(.inline(.bold))),
        ShortcutSpec(id: "italic", title: "斜体", group: "インライン", display: "⌘I", key: "i", modifiers: [.command], keyCodes: [], action: .format(.inline(.italic))),
        ShortcutSpec(id: "underline", title: "下線", group: "インライン", display: "⌘U", key: "u", modifiers: [.command], keyCodes: [], action: .format(.inline(.underline))),
        ShortcutSpec(id: "strike", title: "取り消し線", group: "インライン", display: "⌘⇧X", key: "x", modifiers: [.command, .shift], keyCodes: [], action: .format(.inline(.strikethrough))),
        ShortcutSpec(id: "spoiler", title: "スポイラー（伏せ字）", group: "インライン", display: "⌘⇧S", key: "s", modifiers: [.command, .shift], keyCodes: [], action: .format(.inline(.spoiler))),
        ShortcutSpec(id: "code", title: "インラインコード", group: "インライン", display: "⌘E", key: "e", modifiers: [.command], keyCodes: [], action: .format(.inline(.code))),
        ShortcutSpec(id: "link", title: "リンクを挿入", group: "インライン", display: "⌘K", key: "k", modifiers: [.command], keyCodes: [], action: .link),
        ShortcutSpec(id: "timestamp", title: "日時スタンプを挿入", group: "インライン", display: "⌘⇧T", key: "t", modifiers: [.command, .shift], keyCodes: [], action: .timestamp),
        ShortcutSpec(id: "h1", title: "見出し 1", group: "行", display: "⌘1", key: "1", modifiers: [.command], keyCodes: [18], action: .format(.line(.heading1))),
        ShortcutSpec(id: "h2", title: "見出し 2", group: "行", display: "⌘2", key: "2", modifiers: [.command], keyCodes: [19], action: .format(.line(.heading2))),
        ShortcutSpec(id: "h3", title: "見出し 3", group: "行", display: "⌘3", key: "3", modifiers: [.command], keyCodes: [20], action: .format(.line(.heading3))),
        ShortcutSpec(id: "subtext", title: "サブテキスト（小さい文字）", group: "行", display: "⌘0", key: "0", modifiers: [.command], keyCodes: [29], action: .format(.line(.subtext))),
        ShortcutSpec(id: "quote", title: "引用", group: "行", display: "⌘⇧.", key: ".", modifiers: [.command, .shift], keyCodes: [47], action: .format(.line(.quote))),
        ShortcutSpec(id: "bullet", title: "箇条書き", group: "行", display: "⌘⇧L", key: "l", modifiers: [.command, .shift], keyCodes: [], action: .format(.line(.bullet))),
        ShortcutSpec(id: "codeblock", title: "コードブロック", group: "行", display: "⌘⌥C", key: "c", modifiers: [.command, .option], keyCodes: [], action: .format(.codeBlock)),
        ShortcutSpec(id: "ansi", title: "ANSI カラーパレット", group: "色", display: "⌘⇧A", key: "a", modifiers: [.command, .shift], keyCodes: [], action: .ansiPalette),
        ShortcutSpec(id: "copy", title: "Discord 用にコピー", group: "全体", display: "⌘⇧C", key: "c", modifiers: [.command, .shift], keyCodes: [], action: .copy),
        ShortcutSpec(id: "sidebar", title: "下書き・定型文サイドバー", group: "全体", display: "⌘\\", key: "\\", modifiers: [.command], keyCodes: [42, 93], action: .toggleSidebar),
        ShortcutSpec(id: "cheatsheet", title: "ショートカット一覧", group: "全体", display: "⌘/", key: "/", modifiers: [.command], keyCodes: [44], action: .toggleCheatsheet),
    ]

    static func match(_ event: NSEvent) -> ShortcutSpec? {
        all.first { $0.matches(event) }
    }

    static func spec(_ id: String) -> ShortcutSpec? { all.first { $0.id == id } }
}
