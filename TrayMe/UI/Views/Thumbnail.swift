import AppKit
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

/// Small previews, made in the background and kept in memory.
final class ThumbnailCache {
    static let shared = ThumbnailCache()

    private final class Entry {
        let image: CGImage
        /// When the file was last changed, for previews of files on the shelf.
        let changed: Date?
        init(_ image: CGImage, changed: Date? = nil) {
            self.image = image
            self.changed = changed
        }
    }

    private let cache = NSCache<NSString, Entry>()

    /// Room for about 800 previews. Older ones are made again when they are needed.
    private init() { cache.totalCostLimit = 64 * 1_024 * 1_024 }

    func removeAll() { cache.removeAllObjects() }

    func cached(_ url: URL, _ size: Int) -> CGImage? {
        cache.object(forKey: key(url, size))?.image
    }

    func clipImage(_ url: URL, size: Int) async -> CGImage? {
        if let image = cached(url, size) { return image }
        guard let image = await Self.decode(url, size) else { return nil }
        cache.setObject(Entry(image), forKey: key(url, size), cost: image.bytesPerRow * image.height)
        return image
    }

    static let filePixels = 144

    func cachedFilePreview(_ url: URL) -> CGImage? {
        cached(url, Self.filePixels)
    }

    /// Makes a new preview only when there is none, or when the file changed since.
    func filePreview(_ url: URL) async -> CGImage? {
        let name = key(url, Self.filePixels)
        if cache.object(forKey: name) == nil {
            // A card that only flies past while scrolling is gone again by now.
            try? await Task.sleep(for: .milliseconds(40))
            if Task.isCancelled { return nil }
        }
        let changed = await Self.changeDate(url)
        if let entry = cache.object(forKey: name), entry.changed == changed { return entry.image }
        guard let image = await Self.makePreview(url, Self.filePixels) else { return nil }
        cache.setObject(Entry(image, changed: changed), forKey: name, cost: image.bytesPerRow * image.height)
        return image
    }

    @concurrent
    private static func changeDate(_ url: URL) async -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    /// Stops when the task is cancelled, so cards on screen don't wait for cards that are gone.
    @concurrent
    private static func makePreview(_ url: URL, _ pixels: Int) async -> CGImage? {
        nonisolated(unsafe) let request = QLThumbnailGenerator.Request(
            fileAt: url, size: CGSize(width: pixels / 2, height: pixels / 2), scale: 2, representationTypes: .all
        )
        let preview = try? await withTaskCancellationHandler {
            try await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
        } onCancel: {
            QLThumbnailGenerator.shared.cancel(request)
        }
        return preview.flatMap { ImageFiles.preview($0.cgImage, maxPixels: pixels) }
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

/// One picture per file type, shown until there is a preview. Each is drawn once, in the background,
/// because drawing icons card by card makes scrolling stutter.
private enum FileIcons {
    private static var icons: [String: CGImage] = [:]
    private static var drawing: [String: Task<CGImage?, Never>] = [:]

    static func cached(_ type: String) -> CGImage? { icons[type] }

    static func icon(for type: String) async -> CGImage? {
        if let icon = icons[type] { return icon }
        let task = drawing[type] ?? Task { await draw(type, ThumbnailCache.filePixels) }
        drawing[type] = task
        let icon = await task.value
        icons[type] = icon
        drawing[type] = nil
        return icon
    }

    @concurrent
    private static func draw(_ type: String, _ pixels: Int) async -> CGImage? {
        var area = NSRect(x: 0, y: 0, width: pixels, height: pixels)
        return NSWorkspace.shared.icon(for: UTType(filenameExtension: type) ?? .data)
            .cgImage(forProposedRect: &area, context: nil, hints: nil)
            .map { ImageFiles.preview($0, maxPixels: pixels) }
    }
}

struct FileThumbnail: View {
    private struct Request: Equatable {
        let file: FileItem
        let version: Date
    }

    let file: FileItem
    /// Changes each time the panel opens, so edited files are noticed.
    let version: Date
    @State private var image: CGImage?
    @State private var icon: CGImage?

    var body: some View {
        ZStack {
            if let image = image ?? ThumbnailCache.shared.cachedFilePreview(file.url)
                ?? icon ?? FileIcons.cached(file.fileType) {
                Image(decorative: image, scale: 2)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            }
        }
        .task(id: Request(file: file, version: version)) {
            if FileIcons.cached(file.fileType) == nil { icon = await FileIcons.icon(for: file.fileType) }
            guard !file.isMissing else { return }
            let preview = await ThumbnailCache.shared.filePreview(file.url)
            if let preview, preview !== image, !Task.isCancelled { image = preview }
        }
        // The cache keeps recent previews. Hundreds of cards must not keep theirs as well.
        .onDisappear { image = nil }
    }
}
