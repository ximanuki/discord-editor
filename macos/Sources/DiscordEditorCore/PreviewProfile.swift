import Foundation

/// Avatar colours offered when no custom image is set (Discord default-avatar palette).
public enum AvatarPreset: String, CaseIterable, Sendable, Codable, Identifiable {
    case blurple
    case green
    case gold
    case red
    case pink
    case slate

    public static let `default`: AvatarPreset = .blurple

    public var id: String { rawValue }

    /// Base colour as 0xRRGGBB.
    public var hex: UInt32 {
        switch self {
        case .blurple: 0x5865F2
        case .green: 0x23A55A
        case .gold: 0xF0B232
        case .red: 0xDA373C
        case .pink: 0xEB459E
        case .slate: 0x4E5058
        }
    }

    /// "#RRGGBB".
    public var hexString: String { String(format: "#%06X", hex) }

    public var label: String {
        switch self {
        case .blurple: "ブラープル"
        case .green: "グリーン"
        case .gold: "ゴールド"
        case .red: "レッド"
        case .pink: "ピンク"
        case .slate: "スレート"
        }
    }

    /// Slightly lighter / darker stops for the subtle avatar gradient.
    public var gradientStops: (light: UInt32, dark: UInt32) {
        (Self.mix(hex, with: 0xFFFFFF, amount: 0.16), Self.mix(hex, with: 0x000000, amount: 0.18))
    }

    /// Unknown / missing raw values fall back to the default instead of failing.
    public static func from(rawValue raw: String?) -> AvatarPreset {
        raw.flatMap(AvatarPreset.init(rawValue:)) ?? .default
    }

    static func mix(_ a: UInt32, with b: UInt32, amount t: Double) -> UInt32 {
        func channel(_ shift: UInt32) -> UInt32 {
            let x = Double((a >> shift) & 0xFF), y = Double((b >> shift) & 0xFF)
            return UInt32((x + (y - x) * t).rounded()) & 0xFF
        }
        return (channel(16) << 16) | (channel(8) << 8) | channel(0)
    }
}

/// The name / avatar shown in the Discord preview header.
public struct PreviewProfile: Equatable, Sendable {
    public static let defaultName = "あなた"
    /// Discord's display-name limit.
    public static let maxNameLength = 32

    public enum DefaultsKey {
        public static let name = "previewAuthorName"
        public static let preset = "previewAvatarPreset"
        public static let hasImage = "previewAvatarHasImage"
    }

    /// Raw name as typed (kept so the text field does not fight the user while typing).
    public var name: String
    public var preset: AvatarPreset

    public init(name: String = PreviewProfile.defaultName, preset: AvatarPreset = .default) {
        self.name = name
        self.preset = preset
    }

    public static let `default` = PreviewProfile()

    /// What the preview actually shows.
    public var displayName: String { Self.normalizedName(name) }

    public var isDefault: Bool { displayName == Self.defaultName && preset == .default }

    /// Single line, trimmed, at most 32 grapheme clusters, "あなた" when empty.
    public static func normalizedName(_ raw: String) -> String {
        let clipped = clampedInput(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        return clipped.isEmpty ? defaultName : clipped
    }

    /// Input-side clamp: control characters / newlines become spaces and the text is cut to 32 characters
    /// (grapheme clusters, so emoji and combining marks are never split). Leading/trailing spaces are kept
    /// so typing "名 前" is not disrupted.
    public static func clampedInput(_ raw: String) -> String {
        var out = ""
        var count = 0
        for character in raw {
            guard count < maxNameLength else { break }
            if character.unicodeScalars.allSatisfy({ CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) }) {
                out.append(" ")
            } else {
                out.append(character)
            }
            count += 1
        }
        return out
    }

    /// Side of the normalised avatar PNG.
    public static let avatarPixelSize = 256

    /// Centre square of a `width × height` image (integer pixels), or nil for an empty image.
    public static func centerSquareCrop(width: Int, height: Int) -> (x: Int, y: Int, side: Int)? {
        guard width > 0, height > 0 else { return nil }
        let side = min(width, height)
        return ((width - side) / 2, (height - side) / 2, side)
    }

    /// Reads a stored profile; unknown or missing values fall back to the defaults.
    public static func load(name: String?, preset: String?) -> PreviewProfile {
        PreviewProfile(name: name.map(clampedInput) ?? defaultName, preset: AvatarPreset.from(rawValue: preset))
    }
}
