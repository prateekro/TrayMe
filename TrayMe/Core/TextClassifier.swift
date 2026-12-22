import Foundation

/// Decides whether copied text is a link, code or plain text.
/// Looks only at the start of long text, so the cost is constant.
nonisolated enum TextClassifier {
    nonisolated enum Kind: Equatable { case text, url, code }

    private static let sampleLength = 4_000
    private static let linkDetector = try? NSDataDetector(
        types: NSTextCheckingResult.CheckingType.link.rawValue
    )

    static func kind(of text: String) -> Kind {
        let sample = String(text.prefix(sampleLength)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sample.isEmpty else { return .text }
        if isLink(sample) { return .url }
        return isCode(sample) ? .code : .text
    }

    static func isLink(_ text: String) -> Bool {
        guard text.count <= 2_048, !text.contains(where: \.isWhitespace) else { return false }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = linkDetector?.firstMatch(in: text, range: range),
              match.range == range,
              let scheme = match.url?.scheme?.lowercased() else { return false }
        return scheme != "mailto"
    }

    /// Something a person can be reached at.
    nonisolated enum Contact: Equatable, Sendable { case email, phone, address }

    private static let contactDetector = try? NSDataDetector(
        types: NSTextCheckingResult.CheckingType([.link, .phoneNumber, .address]).rawValue
    )

    /// Only when the whole text is one email address, phone number or street address.
    static func contact(in text: String) -> Contact? {
        guard text.utf8.count <= 250 else { return nil }
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.contains(where: { $0 == "@" || $0.isNumber }) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = contactDetector?.firstMatch(in: text, range: range), match.range == range else { return nil }
        switch match.resultType {
        case .link: return match.url?.scheme == "mailto" ? .email : nil
        case .address: return .address
        case .phoneNumber:
            // A long number alone is more likely an order or account number.
            let isWritten = text.hasPrefix("+") || text.contains { " -().".contains($0) }
            return isWritten && text.filter(\.isNumber).count >= 7 ? .phone : nil
        default: return nil
        }
    }

    // One of these is enough on its own.
    private static let strong: [NSRegularExpression] = compile([
        #"^\s*(import\s+[\w.{*]+(\s+from\s+['"].+)?|from\s+[\w.]+\s+import\s+.+|#include\s*[<"].+|using\s+[\w.]+;|package\s+[\w.]+;?)\s*$"#,
        #"^\s*(public |private |internal |static |final |async |export |default )*(func|function|def|fn|class|struct|enum|interface|protocol|extension)\s+\w+\s*[(<:{].*$"#,
        #"^\s*(SELECT\b.+\bFROM\b|INSERT\s+INTO\b|UPDATE\b.+\bSET\b|DELETE\s+FROM\b|CREATE\s+(TABLE|INDEX|VIEW)\b|ALTER\s+TABLE\b)"#,
        #"^\s*(let|var|const|val)\s+\w+(\s*:\s*[\w<>\[\]?]+)?\s*=\s*\S+"#,
        #"^\s*(for\s+\w+(\s*,\s*\w+)*\s+in\s+.+|with\s+.+\s+as\s+\w+)\s*:"#,
        #"^\s*(for|while|if|else if|switch)\s*\(.*\)\s*\{?\s*$"#,
        #"^\s*(\$\s+)?(git|npm|npx|yarn|pnpm|pip3?|brew|docker|kubectl|curl|sudo|chmod|mkdir|cargo|swift|python3?|node)\s+[-\w./]+(\s+\S+)*\s*$"#,
        #"^\s*</?[a-zA-Z][\w-]*(\s+[\w:-]+(=("[^"]*"|'[^']*'))?)*\s*/?>"#,
        #"^#!/"#
    ])

    // Two different ones are needed.
    private static let weak: [NSRegularExpression] = compile([
        #";\s*$"#,
        #"[{}]\s*$"#,
        #"\b\w+\([^)]*\)"#,
        #"(=>|->|::|&&|\|\||==|!=|\+=)"#,
        #"^\s*(//|/\*|#\s?\w|--\s)"#,
        #"^\s*(return|throw|await|yield)\b"#,
        #"^\s*[\w.\[\]]+\s*=\s*\S+"#
    ])

    private static func compile(_ patterns: [String]) -> [NSRegularExpression] {
        patterns.compactMap { try? NSRegularExpression(pattern: $0, options: [.anchorsMatchLines]) }
    }

    static func isCode(_ text: String) -> Bool {
        if isJSON(text) { return true }
        let range = NSRange(text.startIndex..., in: text)
        for pattern in strong where pattern.firstMatch(in: text, range: range) != nil {
            // "import duties apply" reads like prose; one line of code rarely ends like a sentence.
            if !readsLikeSentence(text) { return true }
        }
        let hits = weak.reduce(0) { $0 + ($1.firstMatch(in: text, range: range) == nil ? 0 : 1) }
        return hits >= 2 && !readsLikeSentence(text)
    }

    private static func isJSON(_ text: String) -> Bool {
        guard let first = text.first, let last = text.last,
              (first == "{" && last == "}") || (first == "[" && last == "]"),
              text.count > 2, let data = text.data(using: .utf8) else { return false }
        return (try? JSONSerialization.jsonObject(with: data)) != nil
    }

    /// True for a single line that is mostly ordinary words.
    private static func readsLikeSentence(_ text: String) -> Bool {
        guard !text.contains("\n") else { return false }
        let symbols = text.filter { "{}()[]<>=;$#/\\|&*_`:\"".contains($0) }.count
        let words = text.split(separator: " ").count
        return words >= 4 && symbols == 0 && !text.contains("--") && !text.contains(" -")
            && !looksLikeCommand(text)
    }

    private static func looksLikeCommand(_ text: String) -> Bool {
        let words = text.split(separator: " ").map(String.init)
        guard let first = words.first else { return false }
        if ["SELECT", "INSERT", "UPDATE", "DELETE"].contains(first) { return true }
        if words.count >= 4, first == "from", words[2] == "import" { return true }
        return words.count <= 5
            && ["git", "npm", "npx", "yarn", "brew", "docker", "kubectl"].contains(first)
    }
}
