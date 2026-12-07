import AppKit
import DiscordEditorCore
import SwiftUI

/// Discord-style round avatar drawn next to the message. Clicking it opens the profile settings.
final class AvatarView: NSView {
    override var isFlipped: Bool { true }

    var image: NSImage? { didSet { needsDisplay = true } }
    var preset: AvatarPreset = .default { didSet { needsDisplay = true } }
    var onClick: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        toolTip = PreviewTextView.profileTooltip
        setAccessibilityRole(.button)
        setAccessibilityLabel("プレビューのアイコン（クリックしてプロフィールを変更）")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ dirtyRect: NSRect) {
        AvatarDrawing.draw(in: bounds, image: image, preset: preset)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
    }

    override func accessibilityPerformPress() -> Bool {
        onClick?()
        return true
    }
}

/// Non-editable text view laid out like a Discord message (avatar gutter on the left).
final class PreviewTextView: NSTextView {
    static let leftGutter: CGFloat = 72
    static let topInset: CGFloat = 16
    static let profileTooltip = "クリックしてプロフィールを変更"

    private(set) var avatar: AvatarView?

    override var textContainerOrigin: NSPoint { NSPoint(x: Self.leftGutter, y: Self.topInset) }

    func installAvatar() {
        let avatar = AvatarView(frame: NSRect(x: 16, y: Self.topInset + 1, width: 40, height: 40))
        avatar.autoresizingMask = [.maxXMargin, .maxYMargin]
        addSubview(avatar)
        self.avatar = avatar
    }
}

/// Right-pane live Discord preview (Dark / Light).
struct DiscordPreviewView: NSViewRepresentable {
    let store: EditorDocumentStore
    var surface: EditorSurface = .main
    var baseSize: CGFloat = 15

    func makeCoordinator() -> Coordinator { Coordinator(store: store, surface: surface, baseSize: baseSize) }

    func makeNSView(context: Context) -> NSScrollView {
        let storage = NSTextStorage()
        let layoutManager = RoundedBackgroundLayoutManager()
        storage.addLayoutManager(layoutManager)
        let container = NSTextContainer(containerSize: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layoutManager.addTextContainer(container)

        let textView = PreviewTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 400), textContainer: container)
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = true
        textView.drawsBackground = true
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        // Container width = view width − 2×44 → with origin x = 72 the right margin is 16.
        textView.textContainerInset = NSSize(width: 44, height: PreviewTextView.topInset)
        textView.linkTextAttributes = [.cursor: NSCursor.pointingHand]
        textView.delegate = context.coordinator
        textView.setAccessibilityLabel("Discord プレビュー")
        textView.installAvatar()
        let coordinator = context.coordinator
        textView.avatar?.onClick = { [weak coordinator] in coordinator?.openProfile() }

        let scrollView = NSScrollView()
        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        context.coordinator.textView = textView
        context.coordinator.scrollView = scrollView
        context.coordinator.render()
        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        // Touch observed properties so SwiftUI re-invokes us when they change.
        _ = (store.text, store.previewTheme, store.revealedSpoilers,
             store.previewAuthorName, store.previewAvatarPreset, store.previewAvatarRevision)
        context.coordinator.baseSize = baseSize
        context.coordinator.render()
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        let store: EditorDocumentStore
        let surface: EditorSurface
        weak var textView: PreviewTextView?
        weak var scrollView: NSScrollView?
        var baseSize: CGFloat
        private var lastKey: String?

        init(store: EditorDocumentStore, surface: EditorSurface, baseSize: CGFloat) {
            self.store = store
            self.surface = surface
            self.baseSize = baseSize
        }

        func openProfile() {
            store.activeSurface = surface
            store.openProfileSettings()
        }

        func render() {
            guard let textView, let storage = textView.textStorage else { return }
            textView.avatar?.preset = store.previewAvatarPreset
            textView.avatar?.image = store.previewAvatarImage
            let author = store.previewDisplayName
            let key = "\(baseSize)|\(author)|\(store.previewTheme.rawValue)|\(store.revealedSpoilers.sorted())|\(store.text)"
            guard key != lastKey else { return }
            lastKey = key
            let palette = store.previewTheme.palette
            let background = palette.color(palette.background)
            textView.backgroundColor = background
            scrollView?.backgroundColor = background
            scrollView?.appearance = NSAppearance(named: store.previewTheme == .dark ? .darkAqua : .aqua)
            let now = store.now()
            var renderer = PreviewRenderer(palette: palette, now: now, revealed: store.revealedSpoilers)
            renderer.baseSize = baseSize
            let time = "今日 " + now.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
            let attributed = renderer.render(store.blocks, author: author, time: time)
            storage.setAttributedString(attributed)
            textView.needsDisplay = true
        }

        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            let url = (link as? URL) ?? (link as? String).flatMap(URL.init(string:))
            guard let url else { return false }
            if url.scheme == PreviewRenderer.profileScheme {
                openProfile()
                return true
            }
            if url.scheme == PreviewRenderer.spoilerScheme, let id = Int(url.absoluteString.split(separator: ":").last ?? "") {
                store.toggleSpoiler(id)
                return true
            }
            if url.scheme == "http" || url.scheme == "https" {
                NSWorkspace.shared.open(url)
                return true
            }
            return false
        }
    }
}
