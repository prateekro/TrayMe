import Foundation
import ImageIO
import os
import UniformTypeIdentifiers

/// Files on their way in or out of TrayMe: a copied picture that needs a name people can read,
/// or a photo that another app is still writing.
nonisolated enum Transit {
    static let folderName = "TrayMe-Transit"

    static var folder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(folderName, isDirectory: true)
    }

    /// An empty folder of its own, so two files with the same name can't collide.
    static func makeFolder(_ name: String = UUID().uuidString) -> URL? {
        let url = folder.appendingPathComponent(name, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        } catch {
            Log.files.error("Could not create a folder for a file in transit: \(error.localizedDescription)")
            return nil
        }
    }

    /// The same file under another name. macOS shares the contents, so this takes no time or space.
    static func copy(of url: URL, named name: String, id: UUID) -> URL? {
        guard let target = makeFolder(id.uuidString)?.appendingPathComponent(name) else { return nil }
        if FileManager.default.fileExists(atPath: target.path) { return target }
        do {
            try FileManager.default.copyItem(at: url, to: target)
            return target
        } catch {
            Log.files.error("Could not name a file: \(error.localizedDescription)")
            return nil
        }
    }

    /// Text as a file, for AirDrop.
    static func store(text: String, named name: String) -> URL? {
        guard let url = makeFolder()?.appendingPathComponent(name).appendingPathExtension("txt") else { return nil }
        do {
            try Data(text.utf8).write(to: url)
            return url
        } catch {
            Log.files.error("Could not store a text: \(error.localizedDescription)")
            return nil
        }
    }

    /// Writes a picture that arrived without a file. Formats everyone can open stay as they are.
    @concurrent
    static func store(image data: Data) async -> URL? {
        let kept: [UTType] = [.png, .jpeg, .heic, .gif, .webP]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source).flatMap({ UTType($0 as String) }) else { return nil }
        let isKept = kept.contains(type)
        guard let bytes = isKept ? data : ImageFiles.encode(data)?.png,
              let folder = makeFolder() else { return nil }
        let name = "Image." + (isKept ? type.preferredFilenameExtension ?? "png" : "png")
        let url = folder.appendingPathComponent(name)
        do {
            try bytes.write(to: url)
            return url
        } catch {
            Log.files.error("Could not store a picture: \(error.localizedDescription)")
            return nil
        }
    }

    /// Deletes what is left from earlier days. An app may still be reading today's files.
    @concurrent
    static func clean(olderThan age: TimeInterval = 86_400) async {
        let folders = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey]
        )) ?? []
        let limit = Date.now.addingTimeInterval(-age)
        for folder in folders {
            guard let date = try? folder.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  date < limit else { continue }
            try? FileManager.default.removeItem(at: folder)
        }
    }
}
