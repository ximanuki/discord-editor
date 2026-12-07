import AppKit
import DiscordEditorCore

/// Draws background attributes (inline code, spoilers, timestamps) as rounded pills.
final class RoundedBackgroundLayoutManager: NSLayoutManager {
    override func fillBackgroundRectArray(_ rectArray: UnsafePointer<NSRect>, count rectCount: Int, forCharacterRange charRange: NSRange, color: NSColor) {
        color.setFill()
        // AppKit hands us line-fragment-tall rects that drift on wrapped lines with custom line heights,
        // so rebuild each pill from the glyph baseline and the run's font metrics instead.
        if let rects = glyphAlignedRects(for: charRange), !rects.isEmpty {
            for rect in rects {
                NSBezierPath(roundedRect: rect, xRadius: 3.5, yRadius: 3.5).fill()
            }
            return
        }
        for index in 0..<rectCount {
            let rect = rectArray[index].insetBy(dx: -1.5, dy: 0.5)
            NSBezierPath(roundedRect: rect, xRadius: 3.5, yRadius: 3.5).fill()
        }
    }

    private func glyphAlignedRects(for charRange: NSRange) -> [NSRect]? {
        guard let storage = textStorage, charRange.length > 0, NSMaxRange(charRange) <= storage.length,
              let container = textContainers.first,
              let font = storage.attribute(.font, at: charRange.location, effectiveRange: nil) as? NSFont else { return nil }
        let textView = container.textView
        let origin = MainActor.assumeIsolated { textView?.textContainerOrigin ?? .zero }
        let glyphs = glyphRange(forCharacterRange: charRange, actualCharacterRange: nil)
        guard glyphs.length > 0 else { return nil }
        var rects: [NSRect] = []
        enumerateLineFragments(forGlyphRange: glyphs) { fragment, _, _, lineGlyphs, _ in
            let sub = NSIntersectionRange(lineGlyphs, glyphs)
            guard sub.length > 0 else { return }
            let bounds = self.boundingRect(forGlyphRange: sub, in: container)
            guard bounds.width > 0.5 else { return }
            let baseline = fragment.minY + self.location(forGlyphAt: sub.location).y
            let top = baseline - font.ascender - 0.5
            let bottom = baseline - font.descender + 0.5
            rects.append(NSRect(x: bounds.minX + origin.x - 2, y: top + origin.y,
                                width: bounds.width + 4, height: bottom - top))
        }
        return rects
    }
}

/// Discord-style code block box with rounded corners and a 1px border.
final class CodeTextBlock: NSTextBlock {
    var fill: NSColor = .clear
    var stroke: NSColor = .clear

    override func drawBackground(withFrame frameRect: NSRect, in controlView: NSView, characterRange charRange: NSRange, layoutManager: NSLayoutManager) {
        let rect = frameRect.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5)
        fill.setFill()
        path.fill()
        stroke.setStroke()
        path.lineWidth = 1
        path.stroke()
    }
}

/// Discord block quote: a 4px rounded bar on the left.
final class QuoteTextBlock: NSTextBlock {
    var bar: NSColor = .gray

    override func drawBackground(withFrame frameRect: NSRect, in controlView: NSView, characterRange charRange: NSRange, layoutManager: NSLayoutManager) {
        let barRect = NSRect(x: frameRect.minX, y: frameRect.minY, width: 4, height: frameRect.height)
        bar.setFill()
        NSBezierPath(roundedRect: barRect, xRadius: 2, yRadius: 2).fill()
    }
}

/// Renders the Discord Markdown AST into an attributed string that mimics the Discord client.
@MainActor
struct PreviewRenderer {
    let palette: DiscordPalette
    let now: Date
    let revealed: Set<Int>
    var baseSize: CGFloat = 15

    static let spoilerScheme = "discord-editor-spoiler"
    /// Link on the author name that opens the profile settings.
    static let profileScheme = "discord-editor-profile"

    private final class Counter { var spoiler = 0 }

    private struct Context {
        var size: CGFloat
        var bold = false
        var italic = false
        var underline = false
        var strike = false
        var color: NSColor
        var spoilerID: Int?
        var spoilerHidden = false
        var link: URL?
        var paragraph: NSParagraphStyle
    }

    func render(_ blocks: [BlockNode], author: String = "あなた", time: String) -> NSAttributedString {
        let output = NSMutableAttributedString()
        let counter = Counter()

        // Message header: author + timestamp.
        let header = NSMutableAttributedString(string: author, attributes: [
            .font: NSFont.systemFont(ofSize: 15.5, weight: .semibold),
            .foregroundColor: palette.color(palette.header),
            .paragraphStyle: paragraph(lineHeight: 22, spacingAfter: 1),
            .link: URL(string: "\(Self.profileScheme):open") as Any,
            .toolTip: "クリックしてプロフィールを変更",
            .cursor: NSCursor.pointingHand,
        ])
        header.append(NSAttributedString(string: "  " + time, attributes: [
            .font: NSFont.systemFont(ofSize: 11.5, weight: .medium),
            .foregroundColor: palette.color(palette.muted),
            .baselineOffset: 1,
        ]))
        output.append(header)

        for block in blocks {
            output.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: baseSize), .paragraphStyle: bodyParagraph]))
            output.append(render(block, counter: counter))
        }
        return output
    }

    // MARK: Blocks

    /// Body line height: Discord's ~1.47 ratio plus 3pt so wrapped timestamp / code pills never touch.
    private var bodyLineHeight: CGFloat { (baseSize * 1.4667).rounded() + 3 }
    private var bodyParagraph: NSParagraphStyle { paragraph(lineHeight: bodyLineHeight) }

    private func paragraph(lineHeight: CGFloat, spacingBefore: CGFloat = 0, spacingAfter: CGFloat = 0, indent: CGFloat = 0, firstIndent: CGFloat? = nil) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = lineHeight
        style.maximumLineHeight = lineHeight
        style.paragraphSpacingBefore = spacingBefore
        style.paragraphSpacing = spacingAfter
        style.headIndent = indent
        style.firstLineHeadIndent = firstIndent ?? indent
        style.lineBreakMode = .byWordWrapping
        if indent > 0 {
            style.tabStops = [NSTextTab(textAlignment: .left, location: indent)]
            style.defaultTabInterval = indent
        }
        return style
    }

    private func render(_ block: BlockNode, counter: Counter) -> NSAttributedString {
        switch block {
        case .blank:
            return NSAttributedString(string: "", attributes: [.font: NSFont.systemFont(ofSize: baseSize), .paragraphStyle: bodyParagraph])
        case .paragraph(let nodes):
            return inline(nodes, Context(size: baseSize, color: palette.color(palette.text), paragraph: bodyParagraph), counter: counter)
        case .heading(let level, let nodes):
            // Scales with the surface's body size (15 in the main window, 14 in the compact Quick panel).
            let scale = baseSize / 15
            let size: CGFloat = (level == 1 ? 24 : (level == 2 ? 20 : 16)) * (scale < 1 ? scale * 0.94 : 1)
            let lineHeight: CGFloat = (size * 1.33).rounded()
            let para = paragraph(lineHeight: lineHeight, spacingBefore: level == 1 ? 6 : 4, spacingAfter: 2)
            var context = Context(size: size, color: palette.color(palette.header), paragraph: para)
            context.bold = true
            return inline(nodes, context, counter: counter)
        case .subtext(let nodes):
            let para = paragraph(lineHeight: 17)
            return inline(nodes, Context(size: 12.5, color: palette.color(palette.muted), paragraph: para), counter: counter)
        case .bulletItem(let nodes):
            let para = paragraph(lineHeight: bodyLineHeight, indent: 22, firstIndent: 6)
            let result = NSMutableAttributedString(string: "•\t", attributes: [
                .font: NSFont.systemFont(ofSize: baseSize, weight: .bold),
                .foregroundColor: palette.color(palette.text),
                .paragraphStyle: para,
            ])
            result.append(inline(nodes, Context(size: baseSize, color: palette.color(palette.text), paragraph: para), counter: counter))
            return result
        case .numberedItem(let number, let nodes):
            let para = paragraph(lineHeight: bodyLineHeight, indent: 26, firstIndent: 4)
            let result = NSMutableAttributedString(string: "\(number).\t", attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: baseSize, weight: .regular),
                .foregroundColor: palette.color(palette.text),
                .paragraphStyle: para,
            ])
            result.append(inline(nodes, Context(size: baseSize, color: palette.color(palette.text), paragraph: para), counter: counter))
            return result
        case .quote(let inner):
            let quoted = NSMutableAttributedString()
            for (index, block) in inner.enumerated() {
                if index > 0 {
                    quoted.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: baseSize), .paragraphStyle: bodyParagraph]))
                }
                quoted.append(render(block, counter: counter))
            }
            let quoteBlock = QuoteTextBlock()
            quoteBlock.bar = palette.color(palette.quoteBar)
            quoteBlock.setWidth(16, type: .absoluteValueType, for: .padding, edge: .minX)
            quoteBlock.setWidth(1, type: .absoluteValueType, for: .padding, edge: .minY)
            quoteBlock.setWidth(1, type: .absoluteValueType, for: .padding, edge: .maxY)
            quoteBlock.setContentWidth(100, type: .percentageValueType)
            applyTextBlock(quoteBlock, to: quoted)
            return quoted
        case .codeBlock(_, let code):
            return codeBlock(code.components(separatedBy: "\n").map { [ANSISpan(text: $0)] })
        case .ansiBlock(let spans):
            // Split spans into lines so each line is its own paragraph inside the shared block.
            var lines: [[ANSISpan]] = [[]]
            for span in spans {
                let parts = span.text.components(separatedBy: "\n")
                for (index, part) in parts.enumerated() {
                    if index > 0 { lines.append([]) }
                    if !part.isEmpty { lines[lines.count - 1].append(ANSISpan(text: part, style: span.style)) }
                }
            }
            return codeBlock(lines)
        }
    }

    private func applyTextBlock(_ block: NSTextBlock, to string: NSMutableAttributedString) {
        let full = NSRange(location: 0, length: string.length)
        guard full.length > 0 else { return }
        string.enumerateAttribute(.paragraphStyle, in: full) { value, range, _ in
            let base = (value as? NSParagraphStyle) ?? bodyParagraph
            guard let mutable = base.mutableCopy() as? NSMutableParagraphStyle else { return }
            mutable.textBlocks = mutable.textBlocks + [block]
            string.addAttribute(.paragraphStyle, value: mutable, range: range)
        }
    }

    private func codeBlock(_ lines: [[ANSISpan]]) -> NSAttributedString {
        let block = CodeTextBlock()
        block.fill = palette.color(palette.codeBlockBackground)
        block.stroke = palette.color(palette.codeBlockBorder)
        block.setWidth(10, type: .absoluteValueType, for: .padding)
        block.setWidth(4, type: .absoluteValueType, for: .margin, edge: .minY)
        block.setWidth(4, type: .absoluteValueType, for: .margin, edge: .maxY)
        block.setContentWidth(100, type: .percentageValueType)
        let para = paragraph(lineHeight: 18)
        let result = NSMutableAttributedString()
        for (index, line) in lines.enumerated() {
            if index > 0 {
                result.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.monospacedSystemFont(ofSize: 13, weight: .regular), .paragraphStyle: para]))
            }
            if line.isEmpty {
                result.append(NSAttributedString(string: "\u{200B}", attributes: [.font: NSFont.monospacedSystemFont(ofSize: 13, weight: .regular), .paragraphStyle: para]))
            }
            for span in line {
                var attributes: [NSAttributedString.Key: Any] = [
                    .font: NSFont.monospacedSystemFont(ofSize: 13, weight: span.style.bold ? .bold : .regular),
                    .foregroundColor: span.style.foreground.map { NSColor($0.color) } ?? palette.color(palette.codeText),
                    .paragraphStyle: para,
                ]
                if let background = span.style.background {
                    attributes[.backgroundColor] = NSColor(background.color)
                }
                if span.style.underline { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
                result.append(NSAttributedString(string: span.text, attributes: attributes))
            }
        }
        applyTextBlock(block, to: result)
        return result
    }

    // MARK: Inline

    private func inline(_ nodes: [InlineNode], _ context: Context, counter: Counter) -> NSAttributedString {
        let result = NSMutableAttributedString()
        if nodes.isEmpty {
            result.append(NSAttributedString(string: "", attributes: attributes(context)))
        }
        for node in nodes {
            switch node {
            case .text(let text):
                result.append(NSAttributedString(string: text, attributes: attributes(context)))
            case .bold(let children):
                var c = context; c.bold = true
                result.append(inline(children, c, counter: counter))
            case .italic(let children):
                var c = context; c.italic = true
                result.append(inline(children, c, counter: counter))
            case .underline(let children):
                var c = context; c.underline = true
                result.append(inline(children, c, counter: counter))
            case .strikethrough(let children):
                var c = context; c.strike = true
                result.append(inline(children, c, counter: counter))
            case .spoiler(let children):
                counter.spoiler += 1
                var c = context
                if c.spoilerID == nil {
                    c.spoilerID = counter.spoiler
                    c.spoilerHidden = !revealed.contains(counter.spoiler)
                }
                result.append(inline(children, c, counter: counter))
            case .code(let code):
                var attrs = attributes(context)
                attrs[.font] = NSFont.monospacedSystemFont(ofSize: context.size * 0.87, weight: context.bold ? .semibold : .regular)
                if !context.spoilerHidden { attrs[.backgroundColor] = palette.color(palette.inlineCodeBackground) }
                result.append(NSAttributedString(string: code, attributes: attrs))
            case .link(let label, let url):
                var c = context
                c.link = URL(string: url)
                if !c.spoilerHidden { c.color = palette.color(palette.link) }
                result.append(inline(label, c, counter: counter))
            case .timestamp(let unix, let style):
                let formatted = DiscordTimestampFormatter.format(unix: unix, style: style, now: now)
                var attrs = attributes(context)
                if context.spoilerHidden {
                    // Hidden inside a spoiler: plain (masked) text so the spoiler bar stays continuous.
                    attrs[.toolTip] = attrs[.toolTip] ?? DiscordTimestampFormatter.tooltip(unix: unix)
                    result.append(NSAttributedString(string: formatted.replacingOccurrences(of: " ", with: "\u{00A0}"), attributes: attrs))
                } else {
                    attrs[.toolTip] = DiscordTimestampFormatter.tooltip(unix: unix)
                    result.append(timestampChip(formatted, attributes: attrs))
                }
            }
        }
        return result
    }

    /// Horizontal padding inside a timestamp pill, and clear space outside it, in points.
    static let chipPadding: CGFloat = 6
    static let chipMargin: CGFloat = 3

    /// A timestamp chip as one inline attachment: a rounded pill with exactly symmetric padding, drawn
    /// into a 2× bitmap so it stays crisp on Retina. The attachment character keeps the tooltip and link.
    private func timestampChip(_ text: String, attributes attrs: [NSAttributedString.Key: Any]) -> NSAttributedString {
        let font = (attrs[.font] as? NSFont) ?? NSFont.systemFont(ofSize: baseSize)
        var labelAttrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: attrs[.foregroundColor] ?? palette.color(palette.text)]
        for key in [NSAttributedString.Key.obliqueness, .strikethroughStyle, .strikethroughColor, .underlineStyle, .underlineColor] {
            labelAttrs[key] = attrs[key]
        }
        let label = NSAttributedString(string: text, attributes: labelAttrs)
        let pad = Self.chipPadding, margin = Self.chipMargin
        let textWidth = ceil(label.size().width)
        let pillHeight = ceil(font.ascender - font.descender) + 2
        let baselineInImage = 1 - font.descender
        let size = NSSize(width: textWidth + (pad + margin) * 2, height: pillHeight)
        let scale: CGFloat = 2
        let fill = NSColor(hex: palette.timestampBackground.0, alpha: palette.timestampBackground.1)

        let image = NSImage(size: size)
        if let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) {
            rep.size = size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            let pill = NSRect(x: margin, y: 0, width: size.width - margin * 2, height: size.height)
            fill.setFill()
            NSBezierPath(roundedRect: pill, xRadius: 4, yRadius: 4).fill()
            // Without .usesLineFragmentOrigin the rect origin is the first baseline.
            label.draw(with: NSRect(x: margin + pad, y: baselineInImage, width: textWidth + 1, height: pillHeight), options: [])
            NSGraphicsContext.restoreGraphicsState()
            image.addRepresentation(rep)
        }
        image.accessibilityDescription = text

        let attachment = NSTextAttachment()
        attachment.image = image
        attachment.bounds = NSRect(x: 0, y: -baselineInImage, width: size.width, height: size.height)
        let chip = NSMutableAttributedString(attachment: attachment)
        var chipAttrs = attrs
        chipAttrs.removeValue(forKey: .backgroundColor)
        chip.addAttributes(chipAttrs, range: NSRange(location: 0, length: chip.length))
        return chip
    }

    private func attributes(_ context: Context) -> [NSAttributedString.Key: Any] {
        let font = NSFont.systemFont(ofSize: context.size, weight: context.bold ? .bold : .regular)
        var attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: context.color,
            .paragraphStyle: context.paragraph,
        ]
        // Synthetic slant works for Latin and CJK alike (Japanese fonts have no italic face).
        if context.italic { attrs[.obliqueness] = 0.22 }
        if context.underline {
            attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
            attrs[.underlineColor] = context.color
        }
        if context.strike {
            // Discord draws a solid line through the glyphs in the text colour.
            attrs[.strikethroughStyle] = NSUnderlineStyle.thick.rawValue
            attrs[.strikethroughColor] = context.color
        }
        if let link = context.link, context.spoilerID == nil || !context.spoilerHidden {
            attrs[.link] = link
        }
        if let id = context.spoilerID {
            attrs[.link] = URL(string: "\(Self.spoilerScheme):\(id)")
            if context.spoilerHidden {
                let hidden = palette.color(palette.spoilerHidden)
                attrs[.foregroundColor] = hidden
                attrs[.backgroundColor] = hidden
                attrs[.underlineStyle] = nil
                attrs[.strikethroughStyle] = nil
                attrs[.strikethroughColor] = nil
                attrs[.obliqueness] = nil
                attrs[.toolTip] = "クリックでネタバレを表示"
            } else {
                attrs[.backgroundColor] = NSColor(hex: palette.spoilerRevealed.0, alpha: palette.spoilerRevealed.1)
                attrs[.toolTip] = "クリックで再び隠す"
            }
        }
        return attrs
    }
}
