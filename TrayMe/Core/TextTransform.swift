import Foundation

/// Ways to copy a text clip in another form.
nonisolated enum TextTransform: String, CaseIterable, Identifiable, Sendable {
    case uppercase, lowercase, titleCase
    case camelCase, snakeCase, kebabCase
    case tidy, oneLine, bullets, sortedLines, uniqueLines, withoutMarkdown
    case prettyJSON, compactJSON
    case urlDecoded, urlEncoded, base64Decoded, base64Encoded

    var id: Self { self }

    var label: String {
        switch self {
        case .uppercase: "UPPERCASE"
        case .lowercase: "lowercase"
        case .titleCase: "Title Case"
        case .camelCase: "camelCase"
        case .snakeCase: "snake_case"
        case .kebabCase: "kebab-case"
        case .tidy: "Without Extra Spaces"
        case .oneLine: "One Line"
        case .bullets: "Bullet List"
        case .sortedLines: "Sorted Lines"
        case .uniqueLines: "Lines Without Repeats"
        case .withoutMarkdown: "Text Without Markdown"
        case .prettyJSON: "Formatted JSON"
        case .compactJSON: "Compact JSON"
        case .urlDecoded: "Decoded URL"
        case .urlEncoded: "Encoded URL"
        case .base64Decoded: "Decoded Base64"
        case .base64Encoded: "Base64"
        }
    }

    /// The forms that make sense for a text, in groups. Looks only at the start of long text.
    static func groups(for text: String) -> [[TextTransform]] {
        let sample = String(text.prefix(4_000))
        let trimmed = sample.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let hasLines = trimmed.contains(where: \.isNewline)
        let isName = !hasLines && trimmed.count <= 60 && words(trimmed).count > 1 && trimmed.allSatisfy {
            $0.isLetter || $0.isNumber || " _-".contains($0)
        }
        let isJSON = "{[".contains(trimmed.first ?? " ")

        var lines: [TextTransform] = []
        if sample.contains("  ") || trimmed != sample { lines.append(.tidy) }
        if hasLines { lines += [.oneLine, .bullets, .sortedLines, .uniqueLines] }
        if looksLikeMarkdown(sample) { lines.append(.withoutMarkdown) }

        var codes: [TextTransform] = isJSON ? [.prettyJSON, .compactJSON] : []
        if sample.contains("%") { codes.append(.urlDecoded) }
        codes.append(.urlEncoded)
        if decodeBase64(trimmed) != nil { codes.append(.base64Decoded) }
        codes.append(.base64Encoded)

        return [[.uppercase, .lowercase, .titleCase], isName ? [.camelCase, .snakeCase, .kebabCase] : [], lines, codes]
            .filter { !$0.isEmpty }
    }

    @concurrent
    func applied(to text: String) async -> String? { apply(to: text) }

    /// Returns nil when the text can't take this form.
    func apply(to text: String) -> String? {
        switch self {
        case .uppercase: return text.localizedUppercase
        case .lowercase: return text.localizedLowercase
        case .titleCase: return text.localizedCapitalized
        case .camelCase:
            let words = Self.words(text)
            return (words.prefix(1) + words.dropFirst().map(\.capitalized)).joined()
        case .snakeCase: return Self.words(text).joined(separator: "_")
        case .kebabCase: return Self.words(text).joined(separator: "-")
        case .tidy:
            return Self.lines(text)
                .map { $0.split(whereSeparator: { " \t\u{A0}".contains($0) }).joined(separator: " ") }
                .joined(separator: "\n")
                .replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        case .oneLine: return Self.filledLines(text).joined(separator: " ")
        case .bullets:
            return Self.filledLines(text)
                .map { $0.hasPrefix("- ") ? $0 : "- " + $0 }
                .joined(separator: "\n")
        case .sortedLines:
            return Self.filledLines(text)
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
                .joined(separator: "\n")
        case .uniqueLines:
            var seen = Set<String>()
            return Self.lines(text).filter { $0.isEmpty || seen.insert($0).inserted }.joined(separator: "\n")
        case .withoutMarkdown: return Markdown.plainText(text)
        case .prettyJSON: return Self.json(text, isPretty: true)
        case .compactJSON: return Self.json(text, isPretty: false)
        case .urlDecoded: return text.removingPercentEncoding
        case .urlEncoded:
            let safe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
            return text.addingPercentEncoding(withAllowedCharacters: safe)
        case .base64Decoded: return Self.decodeBase64(text.trimmingCharacters(in: .whitespacesAndNewlines))
        case .base64Encoded: return Data(text.utf8).base64EncodedString()
        }
    }

    private static func lines(_ text: String) -> [String] {
        text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
    }

    private static func filledLines(_ text: String) -> [String] {
        lines(text).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// "userName", "user_name" and "User name" all give ["user", "name"].
    private static func words(_ text: String) -> [String] {
        var words: [String] = []
        var word = ""
        var previous: Character = " "
        for character in text {
            let isPart = character.isLetter || character.isNumber
            let startsHump = character.isUppercase && previous.isLowercase
            if !isPart || startsHump, !word.isEmpty {
                words.append(word.lowercased())
                word = ""
            }
            if isPart { word.append(character) }
            previous = character
        }
        if !word.isEmpty { words.append(word.lowercased()) }
        return words
    }

    private static func looksLikeMarkdown(_ text: String) -> Bool {
        text.contains("**") || text.contains("](") || text.contains("`")
            || text.range(of: #"(?m)^(#{1,6} |> |[-*] \[[ xX]\] )"#, options: .regularExpression) != nil
    }

    /// Only changes the space between values. Writing the parsed JSON again would shuffle the keys
    /// and round long numbers.
    private static func json(_ text: String, isPretty: Bool) -> String? {
        guard (try? JSONSerialization.jsonObject(with: Data(text.utf8))) != nil else { return nil }
        var result = "".unicodeScalars
        var depth = 0
        var isInString = false, isEscaped = false, isJustOpened = false
        func startLine() {
            if isPretty { result.append(contentsOf: ("\n" + String(repeating: "  ", count: depth)).unicodeScalars) }
        }
        for scalar in text.unicodeScalars {
            if isInString {
                result.append(scalar)
                if isEscaped {
                    isEscaped = false
                } else if scalar == "\\" {
                    isEscaped = true
                } else if scalar == "\"" {
                    isInString = false
                }
                continue
            }
            if scalar.properties.isWhitespace { continue }
            let closes = scalar == "}" || scalar == "]"
            if closes { depth -= 1 }
            if closes != isJustOpened { startLine() }
            isJustOpened = false
            result.append(scalar)
            switch scalar {
            case "{", "[":
                depth += 1
                isJustOpened = true
            case ",": startLine()
            case ":": if isPretty { result.append(" ") }
            case "\"": isInString = true
            default: break
            }
        }
        return String(result)
    }

    /// Nil unless the result is readable text.
    private static func decodeBase64(_ text: String) -> String? {
        guard text.count >= 8, text.count.isMultiple(of: 4), let data = Data(base64Encoded: text),
              let decoded = String(data: data, encoding: .utf8),
              !decoded.unicodeScalars.contains(where: { $0.value < 32 && !"\n\r\t".unicodeScalars.contains($0) })
        else { return nil }
        return decoded
    }
}
