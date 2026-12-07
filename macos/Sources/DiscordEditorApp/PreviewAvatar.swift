import AppKit
import DiscordEditorCore

/// Loads, normalises (centre square, 256×256 PNG) and persists the custom preview avatar.
/// `directory == nil` (demo) keeps everything in memory and never touches the disk.
struct PreviewAvatarStorage {
    let directory: URL?

    static let fileName = "preview-avatar.png"

    static func defaultDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("DiscordEditor", isDirectory: true)
    }

    var fileURL: URL? { directory?.appendingPathComponent(Self.fileName) }

    /// Reads the saved avatar; a missing or unreadable file yields nil (the preset avatar is used).
    func load() -> NSImage? {
        guard let fileURL, FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL),
              let png = Self.normalizedPNG(from: data) else { return nil }
        return NSImage(data: png)
    }

    /// Writes the normalised PNG atomically (no-op in demo).
    func save(_ png: Data) throws {
        guard let directory, let fileURL else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try png.write(to: fileURL, options: .atomic)
    }

    func remove() {
        guard let fileURL else { return }
        try? FileManager.default.removeItem(at: fileURL)
    }

    static func normalizedPNG(from data: Data) -> Data? { AvatarImageNormalizer.normalizedPNG(from: data) }
}

/// Draws the Discord-style circular avatar: the custom image, or the preset colour with a white chat bubble.
enum AvatarDrawing {
    static func draw(in rect: NSRect, image: NSImage?, preset: AvatarPreset) {
        let circle = NSBezierPath(ovalIn: rect)
        if let image {
            NSGraphicsContext.saveGraphicsState()
            circle.addClip()
            image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
            NSGraphicsContext.restoreGraphicsState()
            return
        }
        let stops = preset.gradientStops
        NSGradient(starting: NSColor(hex: stops.light), ending: NSColor(hex: stops.dark))?.draw(in: circle, angle: -60)
        let pointSize = (rect.width * 0.425).rounded()
        guard let symbol = NSImage(systemSymbolName: "text.bubble.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: pointSize, weight: .semibold)) else { return }
        let tinted = NSImage(size: symbol.size, flipped: false) { r in
            symbol.draw(in: r)
            NSColor.white.set()
            r.fill(using: .sourceAtop)
            return true
        }
        let size = tinted.size
        tinted.draw(in: NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height),
                    from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}
