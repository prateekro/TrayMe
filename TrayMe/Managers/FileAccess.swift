import Foundation
import os

/// Disk work for the file shelf. Everything here runs away from the main thread.
nonisolated enum FileAccess {
    nonisolated struct Resolved: Sendable {
        let id: FileItem.ID
        let url: URL
        let isMissing: Bool
        /// True when the app must keep access open and close it later.
        let isScoped: Bool
    }

    nonisolated struct Added: Sendable {
        /// How many of the given files were handled, whatever the result.
        var handled = 0
        var items: [FileItem] = []
        /// Items whose access stays open until they are removed.
        var openAccess: [FileItem.ID: URL] = [:]
        var failed: [String] = []
        var duplicates = 0
    }

    /// What is on the shelf already, arranged so that each new file is compared with a few others, not with all.
    nonisolated struct Shelf: Sendable {
        fileprivate var paths: Set<String>
        fileprivate let copies: [Int64: [FileItem]]
    }

    @concurrent
    static func shelf(of items: [FileItem], storage: URL) async -> Shelf {
        let copies = items.filter { $0.isStored(in: storage) }
        return Shelf(paths: Set(items.map { $0.url.standardizedFileURL.path }),
                     copies: Dictionary(grouping: copies, by: \.size))
    }

    /// Finds each file again after a restart, even if it was moved or renamed.
    @concurrent
    static func resolve(_ items: [FileItem], bookmarks: URL) async -> [Resolved] {
        items.map { item in
            let bookmark = bookmarkURL(item.id, in: bookmarks)
            guard let data = try? Data(contentsOf: bookmark) else {
                return Resolved(id: item.id, url: item.url, isMissing: isMissing(item.url), isScoped: false)
            }
            var isStale = false
            guard let url = try? URL(
                resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI, .withoutMounting],
                relativeTo: nil, bookmarkDataIsStale: &isStale
            ) else {
                return Resolved(id: item.id, url: item.url, isMissing: true, isScoped: false)
            }
            let isScoped = url.startAccessingSecurityScopedResource()
            if isStale { saveBookmark(for: url, id: item.id, in: bookmarks) }
            return Resolved(id: item.id, url: url, isMissing: isMissing(url), isScoped: isScoped)
        }
    }

    @concurrent
    static func findMissing(_ items: [FileItem]) async -> Set<FileItem.ID> {
        Set(items.filter { isMissing($0.url) }.map(\.id))
    }

    /// True for a file that another app may delete at any moment, such as a photo inside the photo library
    /// or a screenshot that isn't saved yet. A link to it would soon be broken, so it is always copied.
    static func isBorrowed(_ url: URL) -> Bool {
        let path = url.path
        if path.contains("/" + Transit.folderName + "/") || path.contains("/TemporaryItems/") { return true }
        guard !path.hasPrefix(NSHomeDirectory() + "/") else { return false }
        return ["/Library/Mail/", "/Library/Containers/", "/Library/Group Containers/", ".photoslibrary/"]
            .contains { path.contains($0) }
    }

    /// Adds files as references, or as copies in `storage`.
    /// Returns after about `time`, so the first files of a big batch show up while the rest are added.
    @concurrent
    static func add(
        _ urls: ArraySlice<URL>, to shelf: Shelf, storage: URL, copies: Bool, bookmarks: URL, for time: Duration
    ) async -> (added: Added, shelf: Shelf) {
        var result = Added()
        var shelf = shelf
        let end = ContinuousClock.now + time
        for url in urls {
            if result.handled > 0, ContinuousClock.now > end { break }
            result.handled += 1
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            guard !shelf.paths.contains(url.standardizedFileURL.path) else {
                result.duplicates += 1
                continue
            }
            if copies || isBorrowed(url) {
                if shelf.copies[size(url)]?.contains(where: { isSameFile($0, url) }) == true {
                    result.duplicates += 1
                    continue
                }
                guard let copy = copy(url, to: storage) else {
                    result.failed.append(url.lastPathComponent)
                    continue
                }
                result.items.append(FileItem(url: copy, size: size(copy)))
            } else {
                guard !isMissing(url) else {
                    result.failed.append(url.lastPathComponent)
                    continue
                }
                let item = FileItem(url: url, size: size(url))
                saveBookmark(for: url, id: item.id, in: bookmarks)
                // Kept open so previews and drags work until the file is removed.
                if url.startAccessingSecurityScopedResource() { result.openAccess[item.id] = url }
                result.items.append(item)
            }
            shelf.paths.insert(url.standardizedFileURL.path)
        }
        return (result, shelf)
    }

    @concurrent
    static func delete(_ urls: [URL]) async {
        for url in urls {
            do {
                try FileManager.default.removeItem(at: url)
            } catch CocoaError.fileNoSuchFile {
                continue
            } catch {
                Log.files.error("Could not delete a file: \(error.localizedDescription)")
            }
        }
    }

    static func bookmarkURL(_ id: UUID, in folder: URL) -> URL {
        folder.appendingPathComponent(id.uuidString).appendingPathExtension("bookmark")
    }

    /// "Plan.pdf", then "Plan 2.pdf", "Plan 3.pdf"…
    static func freeURL(for name: String, in folder: URL) -> URL {
        let original = folder.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: original.path) else { return original }
        let base = original.deletingPathExtension().lastPathComponent
        let type = original.pathExtension
        var number = 2
        while true {
            let next = type.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(type)"
            let url = folder.appendingPathComponent(next)
            if !FileManager.default.fileExists(atPath: url.path) { return url }
            number += 1
        }
    }

    private static func copy(_ url: URL, to folder: URL) -> URL? {
        let target = freeURL(for: url.lastPathComponent, in: folder)
        do {
            try FileManager.default.copyItem(at: url, to: target)
            return target
        } catch {
            Log.files.error("Could not copy a file: \(error.localizedDescription)")
            return nil
        }
    }

    private static func isSameFile(_ item: FileItem, _ url: URL) -> Bool {
        item.fileType == url.pathExtension
            && FileManager.default.contentsEqual(atPath: item.url.path, andPath: url.path)
    }

    private static func isMissing(_ url: URL) -> Bool {
        !FileManager.default.fileExists(atPath: url.path)
    }

    private static func size(_ url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
        return values?.isDirectory == true ? 0 : Int64(values?.fileSize ?? 0)
    }

    private static func saveBookmark(for url: URL, id: UUID, in folder: URL) {
        do {
            let data = try url.bookmarkData(
                options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                includingResourceValuesForKeys: nil, relativeTo: nil
            )
            try data.write(to: bookmarkURL(id, in: folder), options: .atomic)
        } catch {
            Log.files.error("Could not remember a file: \(error.localizedDescription)")
        }
    }
}
