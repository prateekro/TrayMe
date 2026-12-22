import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Image work that is safe to run away from the main thread.
nonisolated enum ImageFiles {
    nonisolated struct Encoded: Sendable {
        let png: Data
        let width: Int
        let height: Int
        let hash: String
    }

    /// Turns copied image data into PNG. Data that is already PNG is kept as is.
    static func encode(_ data: Data) -> Encoded? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int,
              let height = info[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { return nil }

        let png: Data
        if CGImageSourceGetType(source) as String? == UTType.png.identifier {
            png = data
        } else {
            guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                  let encoded = pngData(image, dpi: info[kCGImagePropertyDPIWidth] as? Double) else { return nil }
            png = encoded
        }
        return Encoded(png: png, width: width, height: height, hash: hash(png))
    }

    static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func pngData(_ image: CGImage, dpi: Double? = nil) -> Data? {
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        var properties: [CFString: Any] = [:]
        if let dpi, dpi > 0 {
            properties[kCGImagePropertyDPIWidth] = dpi
            properties[kCGImagePropertyDPIHeight] = dpi
        }
        CGImageDestinationAddImage(target, image, properties as CFDictionary)
        return CGImageDestinationFinalize(target) ? data as Data : nil
    }

    static func load(_ url: URL) -> (image: CGImage, dpi: Double)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        return (image, info?[kCGImagePropertyDPIWidth] as? Double ?? 72)
    }

    /// The same picture with at most this many pixels on its long side.
    static func fitted(_ image: CGImage, maxPixels: Int) -> CGImage {
        let long = max(image.width, image.height)
        guard long > maxPixels else { return image }
        let scale = Double(maxPixels) / Double(long)
        let width = max(1, Int((Double(image.width) * scale).rounded()))
        let height = max(1, Int((Double(image.height) * scale).rounded()))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return image }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? image
    }

    /// Decodes only as many pixels as are shown, and keeps the proportions.
    static func thumbnail(_ url: URL, maxPixels: Int) -> CGImage? {
        guard FileManager.default.fileExists(atPath: url.path), let source = CGImageSourceCreateWithURL(
            url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary
        ) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels
        ] as CFDictionary)
    }
}
