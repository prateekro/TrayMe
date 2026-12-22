import Foundation
import os

/// Every folder the app writes to.
///
/// Launch with `-TrayMeDataFolder Demo` to use a separate folder, so tests and
/// demos never touch real notes or clips.
nonisolated enum AppPaths {
    static let support = folder(in: .applicationSupportDirectory)
    static let caches = folder(in: .cachesDirectory)

    static var clipboardFile: URL { support.appendingPathComponent("clipboard.json") }
    static var filesFile: URL { support.appendingPathComponent("files.json") }
    static var notesFile: URL { support.appendingPathComponent("notes.json") }

    static var clipboardData: URL { subfolder("ClipboardData") }
    static var bookmarks: URL { subfolder("Bookmarks") }
    static var storedFiles: URL { subfolder("StoredFiles") }

    /// Where versions before 1.1 kept copied images. macOS may empty this folder.
    static var legacyClipboardImages: URL {
        caches.appendingPathComponent("ClipboardImages", isDirectory: true)
    }

    /// The name of a separate data folder, or nil for the real one.
    static let demoName: String? = {
        let name = UserDefaults.standard.string(forKey: "TrayMeDataFolder") ?? ""
        return name.isEmpty ? nil : name
    }()

    private static func folder(in directory: FileManager.SearchPathDirectory) -> URL {
        var name = "TrayMe"
        if let demoName { name += "-" + demoName }
        let base = FileManager.default.urls(for: directory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return make(base.appendingPathComponent(name, isDirectory: true))
    }

    private static func subfolder(_ name: String) -> URL {
        make(support.appendingPathComponent(name, isDirectory: true))
    }

    private static func make(_ url: URL) -> URL {
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        } catch {
            Log.storage.error("Could not create a folder: \(error.localizedDescription)")
        }
        return url
    }
}
