import AppKit
import DiscordEditorCore
import SwiftUI

/// Plain-text NSTextView tuned for Discord Markdown (no smart substitutions, IME-safe).
final class DiscordTextView: NSTextView {
    var onBecomeFirstResponder: (() -> Void)?

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { onBecomeFirstResponder?() }
        return accepted
    }

    override var acceptsFirstResponder: Bool { true }
}

/// Editor fonts & colours (system adaptive).
@MainActor
enum EditorStyle {
    static let font = NSFont.monospacedSystemFont(ofSize: 14, weight: .regular)

    static var paragraphStyle: NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineHeightMultiple = 1.18
        return style
    }

    static let marker = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(hex: 0x8891F2) : NSColor(hex: 0x5865F2)
    }
    static let prefix = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(hex: 0xA5ACFF) : NSColor(hex: 0x4752C4)
    }
    static let muted = NSColor.tertiaryLabelColor
    static let url = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(hex: 0x6CC4F5) : NSColor(hex: 0x006CE7)
    }
    static let timestamp = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(hex: 0x5ED3B5) : NSColor(hex: 0x1A8A6E)
    }
    static let escape = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(hex: 0xE3A15A) : NSColor(hex: 0xB0661B)
    }
    static let spoilerTint = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(white: 1, alpha: 0.06) : NSColor(white: 0, alpha: 0.05)
    }
}

/// Subtle token colouring using layout-manager *temporary* attributes:
/// they never touch the text storage, undo stack, glyph metrics or caret geometry.
@MainActor
enum SyntaxHighlighter {
    private static let rules: [(NSRegularExpression, Int, NSColor, NSAttributedString.Key)] = {
        func rx(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression {
            // Patterns are compile-time constants.
            try! NSRegularExpression(pattern: pattern, options: options)
        }
        return [
            (rx(#"\|\|[^\n]+?\|\|"#), 0, EditorStyle.spoilerTint, .backgroundColor),
            (rx(#"^(#{1,3} |-# |>>> |> |- |\* |\d{1,9}\. )"#, .anchorsMatchLines), 1, EditorStyle.prefix, .foregroundColor),
            (rx(#"(\*{1,3}|_{2,3}|~~|\|\||`)"#), 1, EditorStyle.marker, .foregroundColor),
            (rx(#"^```[A-Za-z0-9+_-]*$"#, .anchorsMatchLines), 0, EditorStyle.muted, .foregroundColor),
            (rx(#"\]\((<?https?://[^\s)]+>?)\)"#), 0, EditorStyle.muted, .foregroundColor),
            (rx(#"\]\((<?https?://[^\s)]+>?)\)"#), 1, EditorStyle.url, .foregroundColor),
            (rx(#"(?<=\[)[^\[\]\n]*(?=\]\(https?://)"#), 0, EditorStyle.url, .foregroundColor),
            (rx(#"\[(?=[^\[\]\n]*\]\(https?://)"#), 0, EditorStyle.muted, .foregroundColor),
            (rx(#"<t:-?\d+(:[tTdDfFR])?>"#), 0, EditorStyle.timestamp, .foregroundColor),
            (rx("\u{1B}\\[[0-9;]*m"), 0, EditorStyle.escape, .foregroundColor),
        ]
    }()

    static func highlight(_ textView: NSTextView) {
        guard let layoutManager = textView.layoutManager, !textView.hasMarkedText() else { return }
        let string = textView.string
        let full = NSRange(location: 0, length: (string as NSString).length)
        layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: full)
        layoutManager.removeTemporaryAttribute(.backgroundColor, forCharacterRange: full)
        guard full.length > 0 else { return }
        let fences = CodeBlockFormatter.fencedBlocks(in: string)
        for (regex, group, color, key) in rules {
            regex.enumerateMatches(in: string, range: full) { match, _, _ in
                guard let match else { return }
                let range = match.range(at: group)
                guard range.location != NSNotFound, range.length > 0 else { return }
                // Inside fenced code only escape sequences are meaningful.
                if regex.pattern.hasPrefix("\u{1B}") == false,
                   fences.contains(where: { NSIntersectionRange($0.contentRange, range).length > 0 }) { return }
                layoutManager.addTemporaryAttribute(key, value: color, forCharacterRange: range)
            }
        }
    }
}

/// SwiftUI wrapper around the AppKit editor.
struct EditorTextView: NSViewRepresentable {
    let store: EditorDocumentStore
    let surface: EditorSurface
    var fontSize: CGFloat = 14

    func makeCoordinator() -> Coordinator {
        Coordinator(store: store, surface: surface)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let storage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        layoutManager.delegate = context.coordinator
        storage.addLayoutManager(layoutManager)
        let container = NSTextContainer(containerSize: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layoutManager.addTextContainer(container)

        let textView = DiscordTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 400), textContainer: container)
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.drawsBackground = true
        textView.backgroundColor = .textBackgroundColor
        textView.textColor = .labelColor
        textView.insertionPointColor = NSColor(hex: 0x5865F2)
        textView.selectedTextAttributes = [.backgroundColor: NSColor(hex: 0x5865F2, alpha: 0.32)]
        let font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        textView.font = font
        textView.defaultParagraphStyle = EditorStyle.paragraphStyle
        textView.typingAttributes = [.font: font, .foregroundColor: NSColor.labelColor, .paragraphStyle: EditorStyle.paragraphStyle]
        textView.textContainerInset = NSSize(width: 14, height: 14)
        textView.setAccessibilityLabel("Discord Markdown エディタ")

        let scrollView = NSScrollView()
        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor
        scrollView.contentView.postsBoundsChangedNotifications = true

        context.coordinator.attach(textView: textView, scrollView: scrollView)
        textView.delegate = context.coordinator
        context.coordinator.setText(store.text, selection: store.selection)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        guard let textView = coordinator.textView else { return }
        // Pull external changes (other surface, library switch) unless the user is composing with the IME.
        if coordinator.documentID != store.activeItemID {
            coordinator.discardComposition()
            coordinator.setText(store.text, selection: store.selection)
        } else if textView.string != store.text, !textView.hasMarkedText() {
            coordinator.setText(store.text, selection: store.selection)
        }
        _ = store.formattingState // track for floating bar refresh
        coordinator.updateFloatingBar()
        coordinator.scheduleFloatingBarUpdate()
    }

    static func dismantleNSView(_ nsView: NSScrollView, coordinator: Coordinator) {
        coordinator.detach()
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate, NSLayoutManagerDelegate, EditorHandle {
        let store: EditorDocumentStore
        let surface: EditorSurface
        weak var textView: DiscordTextView?
        weak var scrollView: NSScrollView?
        private var floatingBar: NSHostingView<FloatingFormatBar>?
        private let barPointer = FloatingBarPointer()
        private var observers: [any NSObjectProtocol] = []
        private var isApplyingExternalText = false
        /// The library item this editor's text belongs to; edits from a stale document are never written back.
        private(set) var documentID: UUID?
        /// The store text this editor last synchronised with.
        private var syncedText = ""

        init(store: EditorDocumentStore, surface: EditorSurface) {
            self.store = store
            self.surface = surface
        }

        func attach(textView: DiscordTextView, scrollView: NSScrollView) {
            self.textView = textView
            self.scrollView = scrollView
            store.register(self, for: surface)
            textView.onBecomeFirstResponder = { [weak self] in
                guard let self else { return }
                self.store.activeSurface = self.surface
                self.store.editorDidChangeSelection(self.currentSelection, surface: self.surface)
            }

            let bar = NSHostingView(rootView: FloatingFormatBar(store: store, surface: surface, compact: surface == .quick, pointer: barPointer))
            bar.isHidden = true
            bar.wantsLayer = true
            bar.layer?.zPosition = 10
            scrollView.addSubview(bar)
            floatingBar = bar

            let center = NotificationCenter.default
            observers.append(center.addObserver(forName: NSView.boundsDidChangeNotification, object: scrollView.contentView, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateFloatingBar() }
            })
            observers.append(center.addObserver(forName: NSView.frameDidChangeNotification, object: scrollView, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateFloatingBar() }
            })
            // Re-flow (window resize, wrap changes) moves glyphs without a selection change.
            textView.postsFrameChangedNotifications = true
            scrollView.contentView.postsFrameChangedNotifications = true
            for view in [textView as NSView, scrollView.contentView] {
                observers.append(center.addObserver(forName: NSView.frameDidChangeNotification, object: view, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.scheduleFloatingBarUpdate() }
                })
            }
            observers.append(center.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateFloatingBar() }
            })
            observers.append(center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateFloatingBar() }
            })
        }

        func detach() {
            for observer in observers { NotificationCenter.default.removeObserver(observer) }
            observers.removeAll()
        }

        // MARK: EditorHandle

        var isComposing: Bool { textView?.hasMarkedText() ?? false }
        var currentText: String { textView?.string ?? store.text }
        var currentSelection: EditorSelection {
            guard let textView else { return store.selection }
            return EditorSelection(textView.selectedRange())
        }

        /// Drops any in-progress IME composition (used before switching documents or when another surface edits).
        func discardComposition() {
            guard let textView, textView.hasMarkedText() else { return }
            isApplyingExternalText = true
            textView.inputContext?.discardMarkedText()
            textView.unmarkText()
            isApplyingExternalText = false
        }

        func focus() {
            guard let textView else { return }
            textView.window?.makeFirstResponder(textView)
        }

        /// Applies an engine edit as a single minimal replacement so NSTextView records proper undo.
        func apply(_ edit: TextEdit, actionName: String) {
            guard let textView, let storage = textView.textStorage else { return }
            let old = textView.string as NSString
            let new = edit.text as NSString
            if old.isEqual(to: edit.text) {
                textView.setSelectedRange(edit.selection.nsRange)
                store.editorDidChangeSelection(edit.selection, surface: surface)
                return
            }
            var prefix = 0
            let maxPrefix = min(old.length, new.length)
            while prefix < maxPrefix, old.character(at: prefix) == new.character(at: prefix) { prefix += 1 }
            var suffix = 0
            while suffix < old.length - prefix, suffix < new.length - prefix,
                  old.character(at: old.length - 1 - suffix) == new.character(at: new.length - 1 - suffix) {
                suffix += 1
            }
            // Snap the differing region outward to composed-character boundaries (surrogate pairs, emoji ZWJ
            // sequences) in both strings; the shared prefix/suffix are identical so the expansion is symmetric.
            var leftExpand = 0
            var rightExpand = 0
            for _ in 0..<4 {
                let oldCore = NSRange(location: prefix - leftExpand, length: old.length - prefix - suffix + leftExpand + rightExpand)
                let newCore = NSRange(location: prefix - leftExpand, length: new.length - prefix - suffix + leftExpand + rightExpand)
                let oldSnap = old.rangeOfComposedCharacterSequences(for: oldCore)
                let newSnap = new.rangeOfComposedCharacterSequences(for: newCore)
                let left = max(oldCore.location - oldSnap.location, newCore.location - newSnap.location)
                let right = max(NSMaxRange(oldSnap) - NSMaxRange(oldCore), NSMaxRange(newSnap) - NSMaxRange(newCore))
                if left == 0 && right == 0 { break }
                leftExpand = min(prefix, leftExpand + left)
                rightExpand = min(suffix, rightExpand + right)
            }
            let range = NSRange(location: prefix - leftExpand, length: old.length - prefix - suffix + leftExpand + rightExpand)
            let replacement = new.substring(with: NSRange(location: prefix - leftExpand, length: new.length - prefix - suffix + leftExpand + rightExpand))
            if textView.shouldChangeText(in: range, replacementString: replacement) {
                storage.beginEditing()
                storage.replaceCharacters(in: range, with: replacement)
                storage.setAttributes(textView.typingAttributes, range: NSRange(location: 0, length: storage.length))
                storage.endEditing()
                textView.didChangeText()
                textView.undoManager?.setActionName(actionName)
            }
            textView.setSelectedRange(edit.selection.clamped(toLength: (textView.string as NSString).length).nsRange)
            textView.scrollRangeToVisible(textView.selectedRange())
            store.editorDidChangeSelection(currentSelection, surface: surface)
            updateFloatingBar()
        }

        func setText(_ text: String, selection: EditorSelection) {
            guard let textView else { return }
            isApplyingExternalText = true
            defer { isApplyingExternalText = false }
            textView.string = text
            documentID = store.activeItemID
            syncedText = text
            if let storage = textView.textStorage {
                storage.setAttributes(textView.typingAttributes, range: NSRange(location: 0, length: storage.length))
            }
            textView.setSelectedRange(selection.clamped(toLength: (text as NSString).length).nsRange)
            textView.undoManager?.removeAllActions(withTarget: textView.textStorage as Any)
            SyntaxHighlighter.highlight(textView)
            updateFloatingBar()
        }

        // MARK: NSLayoutManagerDelegate

        /// Shows the invisible ESC (0x1B) byte of ANSI sequences as a visible `␛` glyph,
        /// keeping exactly one glyph per character so caret geometry never drifts.
        nonisolated func layoutManager(_ layoutManager: NSLayoutManager, shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
                                       properties props: UnsafePointer<NSLayoutManager.GlyphProperty>, characterIndexes charIndexes: UnsafePointer<Int>,
                                       font aFont: NSFont, forGlyphRange glyphRange: NSRange) -> Int {
            guard let storage = layoutManager.textStorage else { return 0 }
            let string = storage.string as NSString
            var hasEscape = false
            for index in 0..<glyphRange.length where string.character(at: charIndexes[index]) == 0x1B {
                hasEscape = true
                break
            }
            guard hasEscape else { return 0 }
            let substitute = Self.escapeGlyph(for: aFont)
            var newGlyphs = Array(UnsafeBufferPointer(start: glyphs, count: glyphRange.length))
            var newProps = Array(UnsafeBufferPointer(start: props, count: glyphRange.length))
            for index in 0..<glyphRange.length where string.character(at: charIndexes[index]) == 0x1B {
                if let substitute {
                    newGlyphs[index] = substitute
                    newProps[index] = []
                }
            }
            layoutManager.setGlyphs(newGlyphs, properties: newProps, characterIndexes: charIndexes, font: aFont, forGlyphRange: glyphRange)
            return glyphRange.length
        }

        nonisolated static func escapeGlyph(for font: NSFont) -> CGGlyph? {
            for candidate in ["␛", "⎋", "◆", "•"] {
                var chars = Array(candidate.utf16)
                var glyphs = [CGGlyph](repeating: 0, count: chars.count)
                if CTFontGetGlyphsForCharacters(font as CTFont, &chars, &glyphs, chars.count), glyphs[0] != 0 {
                    return glyphs[0]
                }
            }
            return nil
        }

        // MARK: NSTextViewDelegate

        func textDidChange(_ notification: Notification) {
            guard let textView, !isApplyingExternalText else { return }
            // A change that belongs to a different document (e.g. IME committed after a draft switch),
            // or that was based on text another surface has since replaced, must not overwrite the store.
            if documentID != store.activeItemID || syncedText != store.text {
                if !textView.hasMarkedText() {
                    setText(store.text, selection: store.selection)
                }
                return
            }
            if !textView.hasMarkedText() {
                SyntaxHighlighter.highlight(textView)
            }
            syncedText = textView.string
            store.editorDidChangeText(textView.string, selection: currentSelection, surface: surface)
            // Keep documentID synchronized when editorDidChangeText lazily creates a draft from an empty library.
            documentID = store.activeItemID
            updateFloatingBar()
        }

        func textView(_ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange, replacementString: String?) -> Bool {
            guard let replacementString, LineEndings.needsNormalization(replacementString) else { return true }
            // Normalise pasted / dropped CRLF, CR, NEL, LS and PS line breaks to LF.
            textView.insertText(LineEndings.normalize(replacementString), replacementRange: affectedCharRange)
            return false
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard !isApplyingExternalText else { return }
            store.editorDidChangeSelection(currentSelection, surface: surface)
            updateFloatingBar()
        }

        // MARK: Floating formatting bar

        /// Transparent padding around the pill inside the hosting view (room for its caret and shadow).
        static let barShadowInset: CGFloat = FloatingFormatBar.inset
        /// Height of the pointer caret below (or above) the pill.
        static let barCaretHeight: CGFloat = 5
        /// Gap between the caret tip and the selected text.
        static let barGap: CGFloat = 4

        private var barUpdatePending = false

        /// Coalesces updates and runs them after the current layout pass has finished.
        func scheduleFloatingBarUpdate() {
            guard !barUpdatePending else { return }
            barUpdatePending = true
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    self?.barUpdatePending = false
                    self?.updateFloatingBar()
                }
            }
        }

        func updateFloatingBar() {
            guard let textView, let scrollView, let bar = floatingBar,
                  let layoutManager = textView.layoutManager, let container = textView.textContainer else { return }
            let selection = textView.selectedRange()
            let isFrontmost = textView.window?.isKeyWindow ?? false
            guard selection.length > 0, !textView.hasMarkedText(), isFrontmost || store.isDemo,
                  textView.window?.firstResponder === textView || store.isDemo else {
                bar.isHidden = true
                return
            }
            layoutManager.ensureLayout(for: container)
            let glyphRange = layoutManager.glyphRange(forCharacterRange: selection, actualCharacterRange: nil)

            // The exact highlight rects of the selection (one per line), in text-container coordinates.
            var lineRects: [NSRect] = []
            layoutManager.enumerateEnclosingRects(forGlyphRange: glyphRange, withinSelectedGlyphRange: glyphRange, in: container) { rect, _ in
                if rect.width > 0.5 { lineRects.append(rect) }
            }
            guard let firstRect = lineRects.min(by: { $0.minY < $1.minY }),
                  let lastRect = lineRects.max(by: { $0.maxY < $1.maxY }) else {
                bar.isHidden = true
                return
            }
            let origin = textView.textContainerOrigin
            // Text-view coordinates (flipped): top edge of the first selected line, bottom edge of the last.
            let topLine = firstRect.offsetBy(dx: origin.x, dy: origin.y)
            let bottomLine = lastRect.offsetBy(dx: origin.x, dy: origin.y)
            let union = lineRects.reduce(lineRects[0]) { $0.union($1) }.offsetBy(dx: origin.x, dy: origin.y)
            guard union.intersects(textView.visibleRect) else {
                bar.isHidden = true
                return
            }

            // Work in the clip view's visible area expressed in text-view coordinates, then convert once.
            let visible = textView.visibleRect
            let size = bar.fittingSize
            let inset = Self.barShadowInset
            let pillHeight = size.height - inset * 2
            let pillWidth = size.width - inset * 2
            let edge: CGFloat = 10
            let scrollerWidth: CGFloat = scrollView.verticalScroller.map { $0.isHidden ? 0 : NSScroller.scrollerWidth(for: .regular, scrollerStyle: $0.scrollerStyle) } ?? 0

            // Vertical: pill sits `barGap` above the first selected line; flips below the last line when there is no room.
            let reach = Self.barGap + Self.barCaretHeight
            let aboveTop = topLine.minY - reach - pillHeight
            let belowTop = bottomLine.maxY + reach
            let fitsAbove = aboveTop >= visible.minY + 4
            let fitsBelow = belowTop + pillHeight <= visible.maxY - 4
            // Prefer the side with a blank neighbouring line so the bar never hides adjacent text.
            let preferred = FloatingBarPlacement.preferredSide(in: textView.string, selection: EditorSelection(selection))
            let pointsDown = preferred == .below ? !fitsBelow : fitsAbove
            var pillTop = pointsDown ? aboveTop : belowTop
            pillTop = min(max(visible.minY + 4, pillTop), visible.maxY - pillHeight - 4)
            let anchorLine = pointsDown ? topLine : bottomLine

            // Horizontal: centred on the selection, clamped away from edges and the scroller.
            var pillLeft = anchorLine.midX - pillWidth / 2
            let minLeft = visible.minX + edge
            let maxLeft = visible.maxX - edge - scrollerWidth - pillWidth
            pillLeft = maxLeft >= minLeft ? min(max(minLeft, pillLeft), maxLeft) : minLeft

            // The caret keeps pointing at the selection's centre even when the pill is clamped.
            let caretOffset = (anchorLine.midX - (pillLeft + pillWidth / 2)).rounded()
            if barPointer.offset != caretOffset { barPointer.offset = caretOffset }
            if barPointer.pointsDown != pointsDown { barPointer.pointsDown = pointsDown }

            let pillInText = NSRect(x: pillLeft, y: pillTop, width: pillWidth, height: pillHeight)
            let pillInScroll = scrollView.convert(pillInText, from: textView)
            let frame = NSRect(x: pillInScroll.minX - inset, y: pillInScroll.minY - inset, width: size.width, height: size.height)
            bar.frame = frame.integral.size == size ? frame.integral : NSRect(origin: NSPoint(x: frame.minX.rounded(), y: frame.minY.rounded()), size: size)
            bar.isHidden = false
        }
    }
}
