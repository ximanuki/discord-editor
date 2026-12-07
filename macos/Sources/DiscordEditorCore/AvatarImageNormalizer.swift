import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Turns arbitrary image bytes into the 256×256 centre-square PNG used as the preview avatar.
public enum AvatarImageNormalizer {
    /// Decodes any ImageIO-readable image with a bounded thumbnail (EXIF orientation applied),
    /// centre-crops it to a square and re-encodes it as a 256×256 PNG. Broken data returns nil.
    public static func normalizedPNG(from data: Data) -> Data? {
        let side = PreviewProfile.avatarPixelSize
        guard !data.isEmpty,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0 else { return nil }
        // Downsample while decoding so huge photos never get fully decoded into memory.
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let w = (props?[kCGImagePropertyPixelWidth] as? Int) ?? 0
        let h = (props?[kCGImagePropertyPixelHeight] as? Int) ?? 0
        guard w > 0, h > 0 else { return nil }
        // Short side should land at ≥ 256 px: the thumbnail max is applied to the long side.
        let longSide = Double(max(w, h)) * Double(side) / Double(max(1, min(w, h)))
        let maxPixel = Int(min(max(longSide.rounded(.up), Double(side)), 4096))
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let crop = PreviewProfile.centerSquareCrop(width: decoded.width, height: decoded.height),
              let square = decoded.cropping(to: CGRect(x: crop.x, y: crop.y, width: crop.side, height: crop.side)),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(square, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let output = context.makeImage() else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, output, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }
}
