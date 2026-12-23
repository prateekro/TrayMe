import Foundation

nonisolated struct ClipboardItem: Identifiable, Codable, Hashable, Sendable {
    nonisolated enum Kind: String, Codable, Sendable {
        case text, url, code, image, file
    }

    let id: UUID
    /// The copied text, a short description of an image, or file paths, one per line.
    var content: String
    var timestamp: Date
    var isFavorite: Bool
    var type: Kind
    /// Identifies an image, so copying the same one twice doesn't add it twice.
    var imageHash: String?
    /// Text found in an image. Nil means it hasn't been looked for yet.
    var recognizedText: String?
    /// Formatting is stored next to the images, not in the JSON.
    var hasFormatting: Bool
    /// Looks like a password, key or card number. Kept in memory only.
    var isSecret: Bool
    /// The bundle identifier of the app it was copied from.
    var source: String?

    init(id: UUID = UUID(), content: String, type: Kind = .text, date: Date = .now, isFavorite: Bool = false,
         imageHash: String? = nil, recognizedText: String? = nil,
         hasFormatting: Bool = false, isSecret: Bool = false, source: String? = nil) {
        self.id = id
        self.content = content
        self.timestamp = date
        self.isFavorite = isFavorite
        self.type = type
        self.imageHash = imageHash
        self.recognizedText = recognizedText
        self.hasFormatting = hasFormatting
        self.isSecret = isSecret
        self.source = source
    }

    private nonisolated enum CodingKeys: String, CodingKey {
        case id, content, timestamp, isFavorite, type, imageHash, recognizedText, hasFormatting, source
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        content = try values.decode(String.self, forKey: .content)
        timestamp = try values.decode(Date.self, forKey: .timestamp)
        isFavorite = try values.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        // An unknown type from a newer version is shown as text instead of losing the file.
        type = Kind(rawValue: try values.decode(String.self, forKey: .type)) ?? .text
        imageHash = try values.decodeIfPresent(String.self, forKey: .imageHash)
        recognizedText = try values.decodeIfPresent(String.self, forKey: .recognizedText)
        hasFormatting = try values.decodeIfPresent(Bool.self, forKey: .hasFormatting) ?? false
        isSecret = false
        source = try values.decodeIfPresent(String.self, forKey: .source)
    }

    // MARK: Display

    /// Short text for one row. The cost doesn't grow with the size of the clip.
    var summary: String {
        if isSecret { return String(repeating: "•", count: 12) }
        switch type {
        case .file:
            let names = fileURLs.map(\.lastPathComponent)
            guard let first = names.first else { return content }
            return names.count == 1 ? first : "\(first) and \(names.count - 1) more"
        case .image:
            if let text = recognizedText, !text.isEmpty {
                return String(text.prefix(160)).replacingOccurrences(of: "\n", with: " ")
            }
            return content
        case .text, .url, .code:
            return String(content.prefix(400)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    var fileURLs: [URL] {
        guard type == .file else { return [] }
        return content.split(separator: "\n").map { URL(fileURLWithPath: String($0)) }
    }

    var symbol: String {
        if isSecret { return "lock" }
        return switch type {
        case .text:
            switch contact {
            case .email: "envelope"
            case .phone: "phone"
            case .address: "mappin.and.ellipse"
            case nil: "text.alignleft"
            }
        case .url: "link"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .image: "photo"
        case .file: fileURLs.count > 1 ? "doc.on.doc" : "doc"
        }
    }

    /// The web address of a link clip.
    var link: URL? {
        guard type == .url, let url = URL(string: content.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "https" || url.scheme == "http" else { return nil }
        return url
    }

    var contact: TextClassifier.Contact? {
        type == .text && !isSecret ? TextClassifier.contact(in: content) : nil
    }

    func contains(_ text: String) -> Bool {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        if content.range(of: text, options: options) != nil { return true }
        return recognizedText?.range(of: text, options: options) != nil
    }
}
