import Foundation

/// Discord message length limits.
public enum MessageLimit: Int, CaseIterable, Sendable, Codable, Identifiable {
    case standard = 2000
    case nitro = 4000

    public var id: Int { rawValue }
    public var value: Int { rawValue }

    public var label: String {
        switch self {
        case .standard: "通常 2,000"
        case .nitro: "Nitro 4,000"
        }
    }
}

/// Counter state used to colour the counter bar.
public enum CharacterLimitStatus: Equatable, Sendable {
    /// Comfortably below the limit.
    case normal
    /// Past 90% of the limit (amber).
    case warning
    /// Above the limit (red) — Discord would reject the message.
    case over
}

public struct CharacterCount: Equatable, Sendable {
    public var count: Int
    public var limit: MessageLimit

    public var remaining: Int { limit.value - count }
    public var fraction: Double { Double(count) / Double(limit.value) }

    public var status: CharacterLimitStatus {
        if count > limit.value { return .over }
        if Double(count) > Double(limit.value) * 0.9 { return .warning }
        return .normal
    }

    public var isWithinLimit: Bool { count <= limit.value }

    /// `"1,234 / 2,000"`
    public var display: String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale(identifier: "en_US")
        let c = formatter.string(from: NSNumber(value: count)) ?? "\(count)"
        let l = formatter.string(from: NSNumber(value: limit.value)) ?? "\(limit.value)"
        return "\(c) / \(l)"
    }
}

public enum CharacterCounter {
    /// Discord counts message length in Unicode code points (an emoji such as 👍 counts as 1,
    /// a ZWJ family emoji counts each joined scalar). Raw markdown markers and ANSI escapes all count.
    public static func count(_ text: String) -> Int {
        text.unicodeScalars.count
    }

    public static func evaluate(_ text: String, limit: MessageLimit) -> CharacterCount {
        CharacterCount(count: count(text), limit: limit)
    }
}
