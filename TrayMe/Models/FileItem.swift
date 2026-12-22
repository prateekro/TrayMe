import Foundation

nonisolated struct FileItem: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var url: URL
    var name: String
    let fileType: String
    var size: Int64
    let addedDate: Date
    /// Checked when the app starts and when the panel opens. Not saved.
    var isMissing = false

    private nonisolated enum CodingKeys: String, CodingKey {
        case id, url, name, fileType, size, addedDate
    }

    init(id: UUID = UUID(), url: URL, size: Int64, added: Date = .now) {
        self.id = id
        self.url = url
        self.name = url.lastPathComponent
        self.fileType = url.pathExtension
        self.size = size
        self.addedDate = added
    }

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    /// True when the file is a copy that TrayMe owns. Every card asks this, so it never touches the disk.
    func isStored(in folder: URL) -> Bool {
        let path = url.path
        return path.hasPrefix(folder.path + "/") && !path.contains("/../")
    }
}
