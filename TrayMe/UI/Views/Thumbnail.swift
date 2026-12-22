import AppKit
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

/// Small previews, made in the background and kept in memory.
final class ThumbnailCache {
    static let shared = ThumbnailCache()

    private final class Entry {
        let image: CGImage
        init(_ image: CGImage) { self.image = image }
    }

    private let cache = NSCache<NSString, Entry>()

    private init() { cache.totalCostLimit = 64 * 1_024 * 1_024 }

    func cached(_ url: URL, _ size: Int) -> CGImage? {
        cache.object(forKey: key(url, size))?.image
    }

    func clipImage(_ url: URL, size: Int) async -> CGImage? {
        if let image = cached(url, size) { return image }
        guard let image = await Self.decode(url, size) else { return nil }
        cache.setObject(Entry(image), forKey: key(url, size), cost: image.bytesPerRow * image.height)
        return image
    }

    func cachedFilePreview(_ url: URL, version: Date) -> CGImage? {
        cache.object(forKey: fileKey(url, version))?.image
    }

    private func fileKey(_ url: URL, _ version: Date) -> NSString {
        "\(version.timeIntervalSinceReferenceDate) \(url.path)" as NSString
    }

    /// `version` changes each time the panel opens, so edited files get a new preview.
    func filePreview(_ url: URL, size: Int, version: Date) async -> CGImage? {
        let name = fileKey(url, version)
        if let entry = cache.object(forKey: name) { return entry.image }
        let request = QLThumbnailGenerator.Request(
            fileAt: url, size: CGSize(width: size / 2, height: size / 2), scale: 2, representationTypes: .all
        )
        guard let preview = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) else {
            return nil
        }
        let image = preview.cgImage
        cache.setObject(Entry(image), forKey: name, cost: image.bytesPerRow * image.height)
        return image
    }

    @concurrent
    private static func decode(_ url: URL, _ size: Int) async -> CGImage? {
        ImageFiles.thumbnail(url, maxPixels: size)
    }

    private func key(_ url: URL, _ size: Int) -> NSString { "\(size) \(url.path)" as NSString }
}

struct ClipThumbnail: View {
    let url: URL
    var pixels = 80
    var fills = true
    @State private var image: CGImage?
    @State private var isMissing = false

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 2)
                    .resizable()
                    .aspectRatio(contentMode: fills ? .fill : .fit)
            } else {
                Image(systemName: isMissing ? "photo.badge.exclamationmark" : "photo")
                    .foregroundStyle(.secondary)
            }
        }
        .task(id: url) {
            image = await ThumbnailCache.shared.clipImage(url, size: pixels)
            isMissing = image == nil
        }
    }
}

struct FileThumbnail: View {
    private struct Request: Equatable {
        let file: FileItem
        let version: Date
    }

    let file: FileItem
    let version: Date
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            if let image = image ?? ThumbnailCache.shared.cachedFilePreview(file.url, version: version) {
                Image(decorative: image, scale: 2)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Image(nsImage: NSWorkspace.shared.icon(for: UTType(filenameExtension: file.fileType) ?? .data))
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            }
        }
        .task(id: Request(file: file, version: version)) {
            guard !file.isMissing else { return }
            let preview = await ThumbnailCache.shared.filePreview(file.url, size: 144, version: version)
            if let preview, !Task.isCancelled { image = preview }
        }
    }
}
