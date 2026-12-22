import Foundation

/// The clipboard history as one file.
nonisolated enum ClipExport {
    nonisolated enum Format: String, CaseIterable, Sendable { case csv, json, text = "txt" }

    nonisolated struct Entry: Encodable, Equatable, Sendable {
        var date: Date
        var type: String
        var app: String?
        var isFavorite: Bool
        /// For an image, the text found in it or else its description. For files, their paths.
        var text: String
    }

    static func entry(_ item: ClipboardItem, app: String?) -> Entry {
        let found = item.recognizedText ?? ""
        return Entry(date: item.timestamp, type: item.type.rawValue, app: app, isFavorite: item.isFavorite,
                     text: found.isEmpty ? item.content : found)
    }

    @concurrent
    static func write(_ entries: [Entry], as format: Format, to url: URL) async throws {
        try data(entries, as: format).write(to: url, options: .atomic)
    }

    static func data(_ entries: [Entry], as format: Format) throws -> Data {
        switch format {
        case .json:
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            return try encoder.encode(entries)
        case .csv:
            let rows = entries.map { entry in
                [entry.date.ISO8601Format(), entry.type, entry.app ?? "", entry.isFavorite ? "yes" : "", entry.text]
                    .map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
                    .joined(separator: ",")
            }
            // Excel needs the mark at the start to read accents and emoji.
            return Data(("\u{FEFF}Date,Type,App,Favorite,Text\r\n" + rows.joined(separator: "\r\n") + "\r\n").utf8)
        case .text:
            return Data(entries.map(\.text).joined(separator: "\n\n---\n\n").utf8)
        }
    }
}
