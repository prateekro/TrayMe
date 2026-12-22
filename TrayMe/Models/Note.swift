import Foundation

nonisolated struct Note: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var title: String
    var content: String
    var createdDate: Date
    var modifiedDate: Date
    var isPinned: Bool

    init(id: UUID = UUID(), title: String = "", content: String = "",
         created: Date = .now, modified: Date? = nil, isPinned: Bool = false) {
        self.id = id
        self.title = title
        self.content = content
        self.createdDate = created
        self.modifiedDate = modified ?? created
        self.isPinned = isPinned
    }

    var isEmpty: Bool { title.isEmpty && content.isEmpty }

    /// The title, or else the first line that has text.
    var displayTitle: String {
        if !title.isEmpty { return title }
        let line = content.prefix(400).split(whereSeparator: \.isNewline)
            .lazy.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "# \t")) }
            .first { !$0.isEmpty }
        return line.map { String($0.prefix(60)) } ?? "New note"
    }

    /// The start of the text, without the line that is already shown as the title.
    var preview: String {
        var lines = content.prefix(400).split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "# \t")) }
            .filter { !$0.isEmpty }
        if title.isEmpty, !lines.isEmpty { lines.removeFirst() }
        return String(lines.joined(separator: " ").prefix(100))
    }

    /// Title and text as one Markdown document.
    var markdown: String {
        title.isEmpty ? content : "# \(title)\n\n\(content)"
    }

    /// A safe file name without an extension.
    var fileName: String {
        let unsafe = CharacterSet(charactersIn: "/\\:?%*|\"<>").union(.newlines).union(.controlCharacters)
        let name = displayTitle.components(separatedBy: unsafe).joined(separator: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return name.isEmpty ? "Note" : name
    }
}

nonisolated enum NoteSort: String, CaseIterable, Sendable {
    case modified, created, title, length

    var label: String {
        switch self {
        case .modified: "Last edited"
        case .created: "Date created"
        case .title: "Title"
        case .length: "Length"
        }
    }

    /// Pinned notes always come first.
    func areInOrder(_ a: Note, _ b: Note) -> Bool {
        if a.isPinned != b.isPinned { return a.isPinned }
        switch self {
        case .modified: return a.modifiedDate > b.modifiedDate
        case .created: return a.createdDate > b.createdDate
        case .title: return a.displayTitle.localizedStandardCompare(b.displayTitle) == .orderedAscending
        case .length: return a.content.utf8.count > b.content.utf8.count
        }
    }
}
