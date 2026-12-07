import Foundation

/// Every text-transforming command the editor exposes (toolbar, floating bar and shortcuts).
public enum FormattingCommand: Equatable, Sendable {
    case inline(InlineStyle)
    case line(LinePrefix)
    case cycleHeading
    case codeBlock
    case link(url: String, label: String?)
    case unlink
    case ansi(ANSIStyle)
    case ansiReset
    case clearFormatting
    case timestamp(unix: Int64, style: TimestampStyle)
}

/// Aggregated formatting state of a selection, used to highlight toggle buttons.
public struct FormattingState: Equatable, Sendable {
    public var inline: Set<InlineStyle>
    public var lines: Set<LinePrefix>
    public var inCodeBlock: Bool
    public var inANSIBlock: Bool
    public var ansiStyle: ANSIStyle?
    public var link: MaskedLink?

    public static let empty = FormattingState(inline: [], lines: [], inCodeBlock: false, inANSIBlock: false, ansiStyle: nil, link: nil)

    public var headingLevel: Int? {
        if lines.contains(.heading1) { return 1 }
        if lines.contains(.heading2) { return 2 }
        if lines.contains(.heading3) { return 3 }
        return nil
    }
}

public enum FormattingEngine {
    public static func apply(_ command: FormattingCommand, to text: String, selection: EditorSelection) -> TextEdit {
        switch command {
        case .inline(let style):
            InlineFormatter.toggle(style, in: text, selection: selection)
        case .line(let prefix):
            LineFormatter.toggle(prefix, in: text, selection: selection)
        case .cycleHeading:
            LineFormatter.cycleHeading(in: text, selection: selection)
        case .codeBlock:
            CodeBlockFormatter.toggle(in: text, selection: selection)
        case .link(let url, let label):
            LinkFormatter.apply(url: url, label: label, in: text, selection: selection)
        case .unlink:
            LinkFormatter.unlink(in: text, selection: selection)
        case .ansi(let style):
            ANSIFormatter.apply(style, in: text, selection: selection)
        case .ansiReset:
            ANSIFormatter.reset(in: text, selection: selection)
        case .clearFormatting:
            InlineFormatter.clearFormatting(in: text, selection: selection)
        case .timestamp(let unix, let style):
            TimestampTag.insert(unix: unix, style: style, in: text, selection: selection)
        }
    }

    public static func state(for text: String, selection: EditorSelection) -> FormattingState {
        let selection = selection.clamped(toLength: (text as NSString).length)
        let block = CodeBlockFormatter.enclosingBlock(in: text, selection: selection)
        let inBlock = block != nil
        return FormattingState(
            inline: inBlock ? [] : InlineFormatter.activeStyles(in: text, selection: selection),
            lines: inBlock ? [] : LineFormatter.activePrefixes(in: text, selection: selection),
            inCodeBlock: inBlock,
            inANSIBlock: block?.isANSI ?? false,
            ansiStyle: ANSIFormatter.activeStyle(in: text, selection: selection),
            link: LinkFormatter.link(in: text, selection: selection)
        )
    }
}

/// Deterministic demo content used by `--demo` launches and tests.
public enum DemoContent {
    /// 2026-12-07 21:00 JST — the fixed "now" for demo mode.
    public static let now = Date(timeIntervalSince1970: 1_796_644_800)
    /// 2026-12-12 21:00 JST
    public static let eventUnix: Int64 = 1_797_076_800

    public static let title = "週末オフ会のお知らせ"

    public static var text: String {
        let esc = "\u{1B}"
        return """
        # 🎮 週末オフ会のお知らせ
        **12月12日（土）** に、*ゆるっと* オンラインのオフ会を開催します！
        __集合場所__ はいつものボイスチャンネル。~~金曜開催~~ → 土曜に変更です。
        開始：<t:\(eventUnix):F>（<t:\(eventUnix):R>）
        > 景品の中身は ||当日までヒミツ|| です 🎁


        詳細は [イベントページ](https://example.com/event) をチェック。
        ```ansi
        \(esc)[1;35m■ 参加枠\(esc)[0m  \(esc)[32m残り 8 名\(esc)[0m
        \(esc)[1;33m■ 締切\(esc)[0m    \(esc)[31m12/11 23:59\(esc)[0m
        \(esc)[4;36m■ 持ち物\(esc)[0m  \(esc)[37;45m マイク推奨 \(esc)[0m
        ```
        -# 途中参加・途中退出も大歓迎です。質問はこのスレッドへ。
        """
    }

    /// The pre-selected span (the spoiler text) so the floating bar shows `伏` as active above it.
    public static var selection: EditorSelection {
        let ns = text as NSString
        let range = ns.range(of: "当日までヒミツ")
        return EditorSelection(range)
    }
}
