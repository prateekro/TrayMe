import CoreGraphics
import CoreImage
import Foundation

/// The full state of an edited image. Undo keeps a list of these, which is
/// cheap: the pixels are shared until they really change.
nonisolated struct EditorDocument: Equatable, @unchecked Sendable {
    var image: CGImage
    var look = Look()
    var marks: [ImageMark] = []

    var size: CGSize { CGSize(width: image.width, height: image.height) }

    static func == (a: EditorDocument, b: EditorDocument) -> Bool {
        a.image === b.image && a.look == b.look && a.marks == b.marks
    }
}

/// Color changes. They apply to the image, not to the marks on it.
nonisolated struct Look: Equatable, Sendable {
    nonisolated enum Filter: String, CaseIterable, Sendable {
        case none = "None"
        case mono = "Mono", noir = "Noir", tonal = "Tonal"
        case sepia = "Sepia", chrome = "Chrome", fade = "Fade"
        case instant = "Instant", transfer = "Transfer"
        case vintage = "Vintage", highContrast = "High Contrast"

        fileprivate func apply(to image: CIImage) -> CIImage {
            switch self {
            case .none: image
            case .mono: image.applyingFilter("CIPhotoEffectMono")
            case .noir: image.applyingFilter("CIPhotoEffectNoir")
            case .tonal: image.applyingFilter("CIPhotoEffectTonal")
            case .sepia: image.applyingFilter("CISepiaTone")
            case .chrome: image.applyingFilter("CIPhotoEffectChrome")
            case .fade: image.applyingFilter("CIPhotoEffectFade")
            case .instant: image.applyingFilter("CIPhotoEffectInstant")
            case .transfer: image.applyingFilter("CIPhotoEffectTransfer")
            case .vintage:
                image.applyingFilter("CISepiaTone", parameters: [kCIInputIntensityKey: 0.7])
                    .applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: -0.05])
            case .highContrast:
                image.applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 1.5])
            }
        }
    }

    /// Each from -1 to 1, with 0 for no change.
    var brightness = 0.0
    var contrast = 0.0
    var saturation = 0.0
    /// From 0 to 1.
    var sharpness = 0.0
    var filter = Filter.none

    func apply(to image: CIImage) -> CIImage {
        var result = image
        if brightness != 0 || contrast != 0 || saturation != 0 {
            result = result.applyingFilter("CIColorControls", parameters: [
                kCIInputBrightnessKey: brightness * 0.5,
                kCIInputContrastKey: contrast < 0 ? 1 + contrast * 0.75 : 1 + contrast,
                kCIInputSaturationKey: 1 + saturation
            ])
        }
        result = filter.apply(to: result)
        if sharpness > 0 {
            // The radius is a share of the image, so the small preview and the full export look the same.
            // Without clamping, the edges of the image would turn dark.
            let radius = max(image.extent.width, image.extent.height) * 0.0012
            result = result.clampedToExtent().applyingFilter("CIUnsharpMask", parameters: [
                kCIInputRadiusKey: max(radius, 0.5), kCIInputIntensityKey: sharpness * 1.5
            ]).cropped(to: image.extent)
        }
        return result
    }
}

/// Every change to pixels. All of it runs away from the main thread.
nonisolated enum EditorRenderer {
    nonisolated enum Change: Sendable {
        case rotateLeft, rotateRight, flipHorizontal, flipVertical
        /// A part of the image, in shares from 0 to 1.
        case crop(CGRect)
        case resize(width: Int, height: Int)
    }

    private static let coreImage = CIContext(options: [.cacheIntermediates: false])

    /// The image with its look but without marks, no larger than `maxPixels`.
    @concurrent
    static func preview(_ document: EditorDocument, maxPixels: Int) async -> CGImage? {
        let longest = max(document.image.width, document.image.height)
        var image = document.image
        if longest > maxPixels {
            let scale = Double(maxPixels) / Double(longest)
            let width = max(1, Int(Double(image.width) * scale)), height = max(1, Int(Double(image.height) * scale))
            image = redraw(image, width: width, height: height) ?? image
        }
        return withLook(image, document.look)
    }

    /// The finished image at full size.
    @concurrent
    static func render(_ document: EditorDocument) async -> CGImage? { flatten(document) }

    @concurrent
    static func png(_ document: EditorDocument, dpi: Double) async -> Data? {
        flatten(document).flatMap { ImageFiles.pngData($0, dpi: dpi) }
    }

    /// Applies a change to what is visible now, so marks and colors move with the image.
    @concurrent
    static func apply(_ change: Change, to document: EditorDocument) async -> CGImage? {
        flatten(document).flatMap { transform($0, change) }
    }

    static func flatten(_ document: EditorDocument) -> CGImage? {
        guard let image = withLook(document.image, document.look) else { return nil }
        guard !document.marks.isEmpty else { return image }
        return redraw(image, width: image.width, height: image.height) { context in
            // Marks expect the origin at the top left.
            context.translateBy(x: 0, y: Double(image.height))
            context.scaleBy(x: 1, y: -1)
            for mark in document.marks { mark.draw(in: context, area: document.size) }
        }
    }

    static func transform(_ image: CGImage, _ change: Change) -> CGImage? {
        let width = Double(image.width), height = Double(image.height)
        let full = CGRect(x: 0, y: 0, width: width, height: height)
        switch change {
        case .rotateRight:
            return canvas(width: image.height, height: image.width, like: image) { context in
                context.translateBy(x: 0, y: width)
                context.rotate(by: -.pi / 2)
                context.draw(image, in: full)
            }
        case .rotateLeft:
            return canvas(width: image.height, height: image.width, like: image) { context in
                context.translateBy(x: height, y: 0)
                context.rotate(by: .pi / 2)
                context.draw(image, in: full)
            }
        case .flipHorizontal:
            return canvas(width: image.width, height: image.height, like: image) { context in
                context.translateBy(x: width, y: 0)
                context.scaleBy(x: -1, y: 1)
                context.draw(image, in: full)
            }
        case .flipVertical:
            return canvas(width: image.width, height: image.height, like: image) { context in
                context.translateBy(x: 0, y: height)
                context.scaleBy(x: 1, y: -1)
                context.draw(image, in: full)
            }
        case .crop(let part):
            let pixels = CGRect(x: part.minX * width, y: part.minY * height,
                                width: part.width * width, height: part.height * height)
            let x = pixels.minX.rounded(), y = pixels.minY.rounded()
            let rounded = CGRect(x: x, y: y, width: max(1, pixels.maxX.rounded() - x),
                                 height: max(1, pixels.maxY.rounded() - y))
            // A crop keeps a link to the original pixels. Drawing it again drops what was cut off.
            guard let cropped = image.cropping(to: rounded.intersection(full)) else { return nil }
            return redraw(cropped, width: cropped.width, height: cropped.height)
        case .resize(let newWidth, let newHeight):
            return redraw(image, width: max(1, newWidth), height: max(1, newHeight))
        }
    }

    private static func withLook(_ image: CGImage, _ look: Look) -> CGImage? {
        guard look != Look() else { return image }
        let input = CIImage(cgImage: image)
        return coreImage.createCGImage(
            look.apply(to: input), from: input.extent, format: .RGBA8, colorSpace: colorSpace(of: image)
        )
    }

    private static func redraw(_ image: CGImage, width: Int, height: Int,
                               then draw: (CGContext) -> Void = { _ in }) -> CGImage? {
        canvas(width: width, height: height, like: image) { context in
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            draw(context)
        }
    }

    private static func canvas(width: Int, height: Int, like image: CGImage,
                               draw: (CGContext) -> Void) -> CGImage? {
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace(of: image), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        draw(context)
        return context.makeImage()
    }

    /// Keeps wide colors, and gives gray or indexed images room for colored marks.
    private static func colorSpace(of image: CGImage) -> CGColorSpace {
        if let space = image.colorSpace, space.model == .rgb, space.supportsOutput { return space }
        return CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    }
}
