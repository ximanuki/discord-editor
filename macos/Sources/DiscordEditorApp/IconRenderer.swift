import AppKit

/// Draws the app icon procedurally so `build-app.sh` can generate a crisp `AppIcon.icns` at every size.
enum IconRenderer {
    static func image(size: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
            draw(size: size)
            return true
        }
    }

    static func draw(size s: CGFloat) {
        // macOS icon grid: 824/1024 body with soft shadow.
        let inset = s * 0.0977
        let body = NSRect(x: inset, y: inset * 1.15, width: s - inset * 2, height: s - inset * 2)
        let radius = body.width * 0.2237
        let shape = NSBezierPath(roundedRect: body, xRadius: radius, yRadius: radius)

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
        shadow.shadowBlurRadius = s * 0.025
        shadow.shadowOffset = NSSize(width: 0, height: -s * 0.012)
        shadow.set()
        NSColor(hex: 0x4752C4).setFill()
        shape.fill()
        NSGraphicsContext.restoreGraphicsState()

        let gradient = NSGradient(colors: [NSColor(hex: 0x7A86FF), NSColor(hex: 0x5865F2), NSColor(hex: 0x3B44B8)],
                                  atLocations: [0, 0.55, 1], colorSpace: .sRGB)
        gradient?.draw(in: shape, angle: -70)

        // Chat bubble.
        let bubbleRect = NSRect(x: body.minX + body.width * 0.15, y: body.minY + body.height * 0.25,
                                width: body.width * 0.70, height: body.height * 0.52)
        let bubble = NSBezierPath(roundedRect: bubbleRect, xRadius: bubbleRect.height * 0.30, yRadius: bubbleRect.height * 0.30)
        let tail = NSBezierPath()
        tail.move(to: NSPoint(x: bubbleRect.minX + bubbleRect.width * 0.22, y: bubbleRect.minY + 2))
        tail.line(to: NSPoint(x: bubbleRect.minX + bubbleRect.width * 0.12, y: bubbleRect.minY - bubbleRect.height * 0.22))
        tail.line(to: NSPoint(x: bubbleRect.minX + bubbleRect.width * 0.40, y: bubbleRect.minY + 2))
        tail.close()
        NSColor.white.setFill()
        bubble.fill()
        tail.fill()

        // Markdown "**B**" mark inside the bubble.
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let markerAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: bubbleRect.height * 0.36, weight: .heavy),
            .foregroundColor: NSColor(hex: 0x5865F2, alpha: 0.55),
            .paragraphStyle: paragraph,
        ]
        let letterAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: bubbleRect.height * 0.56, weight: .black),
            .foregroundColor: NSColor(hex: 0x2B2D31),
            .paragraphStyle: paragraph,
        ]
        let text = NSMutableAttributedString(string: "**", attributes: markerAttributes)
        text.append(NSAttributedString(string: "B", attributes: letterAttributes))
        text.append(NSAttributedString(string: "**", attributes: markerAttributes))
        let textSize = text.size()
        text.draw(in: NSRect(x: bubbleRect.minX, y: bubbleRect.midY - textSize.height / 2 + bubbleRect.height * 0.02,
                             width: bubbleRect.width, height: textSize.height))

        // ANSI colour dots.
        let colors: [UInt32] = [0xDC322F, 0xB58900, 0x859900, 0x2AA198]
        let dot = body.width * 0.055
        let totalWidth = CGFloat(colors.count) * dot + CGFloat(colors.count - 1) * dot * 0.6
        var x = body.midX - totalWidth / 2
        for color in colors {
            NSColor(hex: color).setFill()
            NSBezierPath(ovalIn: NSRect(x: x, y: body.minY + body.height * 0.09, width: dot, height: dot)).fill()
            x += dot * 1.6
        }
    }

    static func writePNG(to url: URL, size: Int) throws {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { throw CocoaError(.fileWriteUnknown) }
        rep.size = NSSize(width: size, height: size)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        draw(size: CGFloat(size))
        NSGraphicsContext.restoreGraphicsState()
        guard let data = rep.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: url)
    }
}
