import Foundation
import os

/// Images and formatting that belong to clips, stored as `<clip id>.<extension>`.
nonisolated struct ClipFolder: Sendable {
    let url: URL

    func image(_ id: UUID) -> URL { file(id, "png") }
    func rtf(_ id: UUID) -> URL { file(id, "rtf") }
    func html(_ id: UUID) -> URL { file(id, "html") }

    private func file(_ id: UUID, _ type: String) -> URL {
        url.appendingPathComponent(id.uuidString).appendingPathExtension(type)
    }

    /// Converts and writes copied image data.
    @concurrent
    func storeImage(_ data: Data, id: UUID) async -> ImageFiles.Encoded? {
        guard let encoded = ImageFiles.encode(data) else { return nil }
        do {
            try encoded.png.write(to: image(id), options: .atomic)
            return encoded
        } catch {
            Log.clipboard.error("Could not store an image: \(error.localizedDescription)")
            return nil
        }
    }

    @concurrent
    func storeFormatting(rtf rtfData: Data?, html htmlData: Data?, id: UUID) async {
        for (data, url) in [(rtfData, rtf(id)), (htmlData, html(id))] {
            if let data {
                try? data.write(to: url, options: .atomic)
            } else {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    @concurrent
    func remove(_ id: UUID) async {
        for url in [image(id), rtf(id), html(id)] {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Deletes files whose clip is gone. Recent files are left alone, because
    /// their clip may still be on its way into the list.
    @concurrent
    func removeOrphans(keeping ids: Set<UUID>, olderThan age: TimeInterval = 60) async {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: [.contentModificationDateKey]
        )) ?? []
        let limit = Date.now.addingTimeInterval(-age)
        for file in files {
            guard let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent),
                  !ids.contains(id),
                  let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  date < limit else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }

    /// Moves images saved by older versions out of the Caches folder, which macOS may empty.
    func adoptImages(from legacy: URL) {
        let files = (try? FileManager.default.contentsOfDirectory(at: legacy, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "png" {
            let target = url.appendingPathComponent(file.lastPathComponent)
            guard !FileManager.default.fileExists(atPath: target.path) else { continue }
            try? FileManager.default.moveItem(at: file, to: target)
        }
    }
}
