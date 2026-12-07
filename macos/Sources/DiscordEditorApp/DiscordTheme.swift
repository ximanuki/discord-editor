import AppKit
import DiscordEditorCore
import SwiftUI

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }

    convenience init(_ rgb: HexColor) {
        self.init(srgbRed: CGFloat(rgb.red) / 255, green: CGFloat(rgb.green) / 255, blue: CGFloat(rgb.blue) / 255, alpha: 1)
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(nsColor: NSColor(hex: hex, alpha: opacity))
    }

    init(_ rgb: HexColor) {
        self.init(nsColor: NSColor(rgb))
    }

    static let blurple = Color(hex: 0x5865F2)

}

/// Primary call-to-action: Discord blurple fill, crisp white bold label.
struct BlurpleButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 16)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color(hex: configuration.isPressed ? 0x4752C4 : 0x5865F2))
            )
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(Rectangle())
    }
}

extension Color {
    static let blurpleHover = Color(hex: 0x4752C4)
    /// Discord's danger red (#DA373C). White text on it is 5.23:1.
    static let discordDanger = Color(hex: 0xDA373C)
}

/// Irreversible primary action (delete): Discord danger-red fill with a crisp white bold label.
/// Drawn by hand so macOS never tints it with system accent / Liquid Glass materials.
struct DestructiveButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        let fill: UInt32 = configuration.isPressed ? 0xA12828 : (hovering ? 0xC53034 : 0xDA373C)
        return configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 16)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color(hex: fill))
            )
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}

/// Neutral secondary action for dialogs (Cancel): faint primary-tinted fill and hairline border,
/// so it reads as "safe" without competing with the destructive or blurple CTA.
struct SecondaryDialogButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 14)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.14 : 0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.15), lineWidth: 1)
            )
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(Rectangle())
    }
}

/// Secondary destructive action inside popovers (e.g. "リンク解除"): red text on a clear background,
/// with a faint red rounded wash on hover. Red is brightened in dark mode to keep ≥ 4.5:1.
struct DestructiveGhostButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        let text = Color(hex: colorScheme == .dark ? 0xF26367 : 0xC62F34)
        let wash = configuration.isPressed ? 0.22 : (hovering ? 0.14 : 0)
        return configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(text)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.discordDanger.opacity(wash))
            )
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}

/// Discord client colours for the live preview.
enum PreviewTheme: String, CaseIterable, Identifiable, Sendable {
    case dark
    case light

    var id: String { rawValue }
    var label: String { self == .dark ? "Dark" : "Light" }

    var palette: DiscordPalette { self == .dark ? .dark : .light }
}

struct DiscordPalette: Sendable {
    let background: UInt32
    let panel: UInt32
    let text: UInt32
    let header: UInt32
    let muted: UInt32
    let link: UInt32
    let codeBlockBackground: UInt32
    let codeBlockBorder: UInt32
    let inlineCodeBackground: UInt32
    let codeText: UInt32
    let spoilerHidden: UInt32
    let spoilerRevealed: (UInt32, CGFloat)
    let quoteBar: UInt32
    let timestampBackground: (UInt32, CGFloat)

    static let dark = DiscordPalette(
        background: 0x313338,
        panel: 0x2B2D31,
        text: 0xDBDEE1,
        header: 0xF2F3F5,
        muted: 0x949BA4,
        link: 0x00A8FC,
        codeBlockBackground: 0x2B2D31,
        codeBlockBorder: 0x1E1F22,
        inlineCodeBackground: 0x1E1F22,
        codeText: 0xDBDEE1,
        spoilerHidden: 0x1E1F22,
        spoilerRevealed: (0xFFFFFF, 0.10),
        quoteBar: 0x4E5058,
        timestampBackground: (0xFFFFFF, 0.12)
    )

    static let light = DiscordPalette(
        background: 0xFFFFFF,
        panel: 0xF2F3F5,
        text: 0x313338,
        header: 0x060607,
        muted: 0x5C5E66,
        link: 0x006CE7,
        codeBlockBackground: 0xF2F3F5,
        codeBlockBorder: 0xE3E5E8,
        inlineCodeBackground: 0xE3E5E8,
        codeText: 0x313338,
        spoilerHidden: 0xC4C9CE,
        spoilerRevealed: (0x000000, 0.08),
        quoteBar: 0xC4C9CE,
        timestampBackground: (0x000000, 0.08)
    )

    func color(_ hex: UInt32) -> NSColor { NSColor(hex: hex) }
}

/// Neutral segmented pill control: a dark track with an elevated grey active segment.
/// Unlike `.segmented`, it never turns system blue, so the blurple CTA stays the only accent.
struct NeutralSegmentedControl<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(value: Value, label: String)]
    var segmentWidth: CGFloat = 48
    var height: CGFloat = 24
    var fontSize: CGFloat = 11.5

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { index in
                let option = options[index]
                let isActive = option.value == selection
                Button {
                    selection = option.value
                } label: {
                    Text(option.label)
                        .font(.system(size: fontSize, weight: isActive ? .semibold : .medium))
                        .foregroundStyle(isActive ? Color.white : Color.white.opacity(0.6))
                        .frame(width: segmentWidth, height: height - 4)
                        .background(
                            Capsule(style: .circular)
                                .fill(isActive ? Color(hex: 0x464952) : Color.clear)
                        )
                        .contentShape(Capsule(style: .circular))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.label)
                .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(2)
        // True semicircular ends: a `.continuous` capsule flattens its ends at this height, which reads as a
        // vertical cut. One capsule draws both the track and its hairline (no separate clip / overlay layers whose
        // edges could show as double lines or flat cuts at the rounded ends).
        .background {
            Capsule(style: .circular)
                .fill(Color(hex: 0x24262B))
                .overlay(Capsule(style: .circular).strokeBorder(Color.white.opacity(0.06), lineWidth: 1))
        }
        .fixedSize()
    }
}
