import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Testing
@testable import DiscordEditorCore

@Suite("Preview profile (name / avatar)")
struct PreviewProfileTests {
    @Test("Six presets with the documented colours, Blurple first and default")
    func presets() {
        #expect(AvatarPreset.allCases.map(\.hexString) == ["#5865F2", "#23A55A", "#F0B232", "#DA373C", "#EB459E", "#4E5058"])
        #expect(AvatarPreset.default == .blurple)
        #expect(AvatarPreset.allCases.allSatisfy { !$0.label.isEmpty })
        #expect(Set(AvatarPreset.allCases.map(\.rawValue)).count == 6)
    }

    @Test("Gradient stops are lighter / darker than the base colour")
    func gradient() {
        for preset in AvatarPreset.allCases {
            let (light, dark) = preset.gradientStops
            func sum(_ c: UInt32) -> UInt32 { ((c >> 16) & 0xFF) + ((c >> 8) & 0xFF) + (c & 0xFF) }
            #expect(sum(light) > sum(preset.hex))
            #expect(sum(dark) < sum(preset.hex))
        }
    }

    @Test("Unknown or missing preset raw values fall back to Blurple")
    func presetFallback() {
        #expect(AvatarPreset.from(rawValue: nil) == .blurple)
        #expect(AvatarPreset.from(rawValue: "purple") == .blurple)
        #expect(AvatarPreset.from(rawValue: "") == .blurple)
        #expect(AvatarPreset.from(rawValue: "pink") == .pink)
    }

    @Test("Empty / whitespace-only names become あなた")
    func emptyName() {
        #expect(PreviewProfile.normalizedName("") == "あなた")
        #expect(PreviewProfile.normalizedName("   \n\t ") == "あなた")
        #expect(PreviewProfile.normalizedName("\u{3000}") == "あなた")
    }

    @Test("Leading and trailing whitespace is trimmed")
    func trim() {
        #expect(PreviewProfile.normalizedName("  Alex  ") == "Alex")
        #expect(PreviewProfile.normalizedName("名 前") == "名 前")
    }

    @Test("Names are cut at 32 characters")
    func maxLength() {
        let long = String(repeating: "あ", count: 40)
        #expect(PreviewProfile.normalizedName(long).count == 32)
        #expect(PreviewProfile.normalizedName(String(repeating: "a", count: 32)) == String(repeating: "a", count: 32))
        #expect(PreviewProfile.clampedInput(String(repeating: "x", count: 33)).count == 32)
    }

    @Test("Emoji and combining marks are never split by the 32-character cut")
    func graphemeSafe() {
        let family = "👨‍👩‍👧‍👦"
        let name = String(repeating: family, count: 40)
        let clipped = PreviewProfile.normalizedName(name)
        #expect(clipped.count == 32)
        #expect(clipped == String(repeating: family, count: 32))
        let combining = String(repeating: "e\u{301}", count: 33)
        #expect(PreviewProfile.normalizedName(combining) == String(repeating: "e\u{301}", count: 32))
        let flags = String(repeating: "🇯🇵", count: 35)
        #expect(PreviewProfile.normalizedName(flags).unicodeScalars.count == 64)
    }

    @Test("Newlines and control characters become spaces")
    func singleLine() {
        #expect(PreviewProfile.normalizedName("A\nB") == "A B")
        #expect(PreviewProfile.normalizedName("A\u{0007}B") == "A B")
        #expect(PreviewProfile.normalizedName("A\r\nB") == "A B")
    }

    @Test("Loading stored values clamps the name and tolerates garbage")
    func load() {
        let loaded = PreviewProfile.load(name: String(repeating: "名", count: 50), preset: "nope")
        #expect(loaded.name.count == 32)
        #expect(loaded.preset == .blurple)
        #expect(PreviewProfile.load(name: nil, preset: nil) == .default)
        #expect(PreviewProfile.load(name: "Alex", preset: "gold") == PreviewProfile(name: "Alex", preset: .gold))
    }

    @Test("isDefault reflects the normalised name and preset")
    func isDefault() {
        #expect(PreviewProfile.default.isDefault)
        #expect(PreviewProfile(name: "  ", preset: .blurple).isDefault)
        #expect(!PreviewProfile(name: "Alex").isDefault)
        #expect(!PreviewProfile(preset: .green).isDefault)
    }

    @Test("Centre square crop")
    func crop() {
        #expect(PreviewProfile.centerSquareCrop(width: 400, height: 300)! == (50, 0, 300))
        #expect(PreviewProfile.centerSquareCrop(width: 300, height: 401)! == (0, 50, 300))
        #expect(PreviewProfile.centerSquareCrop(width: 256, height: 256)! == (0, 0, 256))
        #expect(PreviewProfile.centerSquareCrop(width: 0, height: 10) == nil)
        #expect(PreviewProfile.centerSquareCrop(width: 10, height: -1) == nil)
    }
}

@Suite("Avatar image normalisation")
struct AvatarImageNormalizerTests {
    /// Encodes a solid-colour test image; the left third is red so the centre crop can be checked.
    func makeImage(width: Int, height: Int, type: UTType = .png) -> Data {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width / 3, height: height))
        let out = NSMutableData()
        let dest = CGImageDestinationCreateWithData(out, type.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, context.makeImage()!, nil)
        CGImageDestinationFinalize(dest)
        return out as Data
    }

    func decode(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    @Test("Wide PNG becomes a 256×256 PNG cropped to the centre")
    func widePNG() throws {
        let png = try #require(AvatarImageNormalizer.normalizedPNG(from: makeImage(width: 900, height: 300)))
        #expect(png.starts(with: [0x89, 0x50, 0x4E, 0x47]))
        let image = try #require(decode(png))
        #expect(image.width == 256 && image.height == 256)
        // The red left third (x < 300) is outside the 300…600 centre square, so the left edge is blue.
        let ctx = CGContext(data: nil, width: 256, height: 256, bitsPerComponent: 8, bytesPerRow: 256 * 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: 256, height: 256))
        let px = ctx.data!.assumingMemoryBound(to: UInt8.self)
        let offset = 128 * 256 * 4 + 2 * 4
        #expect(px[offset] < 40 && px[offset + 2] > 200)
    }

    @Test("Tall JPEG and tiny images are normalised to 256×256")
    func tallAndTiny() throws {
        for (w, h, type) in [(300, 1200, UTType.jpeg), (8, 5, UTType.png), (5000, 3000, UTType.jpeg)] {
            let png = try #require(AvatarImageNormalizer.normalizedPNG(from: makeImage(width: w, height: h, type: type)))
            let image = try #require(decode(png))
            #expect(image.width == 256 && image.height == 256)
        }
    }

    @Test("Broken, empty or non-image data yields nil instead of crashing")
    func broken() {
        #expect(AvatarImageNormalizer.normalizedPNG(from: Data()) == nil)
        #expect(AvatarImageNormalizer.normalizedPNG(from: Data("not an image".utf8)) == nil)
        #expect(AvatarImageNormalizer.normalizedPNG(from: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0])) == nil)
        var truncated = makeImage(width: 200, height: 200)
        truncated = truncated.prefix(40)
        #expect(AvatarImageNormalizer.normalizedPNG(from: truncated) == nil)
    }
}
