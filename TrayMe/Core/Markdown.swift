import Foundation

/// Splits Markdown into blocks for the note preview. Text inside a block is
/// left to AttributedString, which knows bold, italics, code and links.
nonisolated enum Markdown {
    nonisolated enum Block: Equatable, Sendable {
        case heading(level: Int, text: String)
        case paragraph(String)
        case bullet(indent: Int, text: String)
        case numbered(indent: Int, number: String, text: String)
        case task(indent: Int, isDone: Bool, text: String)
        case quote(String)
        case code(String)
        case divider
    }

    static func blocks(in source: String) -> [Block] {
        var blocks: [Block] = []
        var paragraph: [String] = []
        var code: [String]?

        func endParagraph() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: "\n"))) }
            paragraph = []
        }

        for line in source.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                if let lines = code {
                    blocks.append(.code(lines.joined(separator: "\n")))
                    code = nil
                } else {
                    endParagraph()
                    code = []
                }
            } else if code != nil {
                code?.append(line)
            } else if trimmed.isEmpty {
                endParagraph()
            } else if let block = block(for: trimmed, indent: indent(of: line)) {
                endParagraph()
                blocks.append(block)
            } else {
                paragraph.append(trimmed)
            }
        }
        endParagraph()
        // A code block that is still being written.
        if let lines = code { blocks.append(.code(lines.joined(separator: "\n"))) }
        return blocks
    }

    static func inline(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace, failurePolicy: .returnPartiallyParsedIfPossible
        )
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }

    /// The words without the Markdown marks. Addresses of links are kept behind their text.
    static func plainText(_ source: String) -> String {
        var result = ""
        var wasInList = false
        for block in blocks(in: source) {
            var isInList = false
            let text: String
            switch block {
            case .heading(_, let words), .paragraph(let words), .quote(let words):
                text = plainInline(words)
            case .bullet(let indent, let words), .task(let indent, _, let words):
                text = String(repeating: "  ", count: indent) + "- " + plainInline(words)
                isInList = true
            case .numbered(let indent, let number, let words):
                text = String(repeating: "  ", count: indent) + "\(number). " + plainInline(words)
                isInList = true
            case .code(let code): text = code
            case .divider: continue
            }
            if !result.isEmpty { result += isInList && wasInList ? "\n" : "\n\n" }
            result += text
            wasInList = isInList
        }
        return result
    }

    private static func plainInline(_ text: String) -> String {
        let styled = inline(text)
        return styled.runs.map { run in
            let words = String(styled[run.range].characters)
            guard let link = run.link?.absoluteString, link != words else { return words }
            return "\(words) (\(link))"
        }.joined()
    }

    private static func block(for line: String, indent: Int) -> Block? {
        let marks = line.prefix { $0 == "#" }.count
        if (1...6).contains(marks), line.dropFirst(marks).first == " " {
            return .heading(level: marks, text: rest(line, after: marks))
        }
        if line.hasPrefix(">") { return .quote(rest(line, after: 1)) }
        if let mark = line.first, "-*_".contains(mark), line.count >= 3, line.allSatisfy({ $0 == mark }) {
            return .divider
        }
        if let mark = line.first, "-*+".contains(mark), line.dropFirst().first == " " {
            let text = rest(line, after: 1)
            for (box, isDone) in [("[ ]", false), ("[x]", true), ("[X]", true)]
            where text == box || text.hasPrefix(box + " ") {
                return .task(indent: indent, isDone: isDone, text: rest(text, after: 3))
            }
            return .bullet(indent: indent, text: text)
        }
        let digits = line.prefix { ("0"..."9").contains($0) }
        let after = line.dropFirst(digits.count)
        if (1...9).contains(digits.count), after.hasPrefix(". ") || after.hasPrefix(") ") {
            return .numbered(indent: indent, number: String(digits), text: rest(line, after: digits.count + 1))
        }
        return nil
    }

    private static func rest(_ line: String, after count: Int) -> String {
        line.dropFirst(count).trimmingCharacters(in: .whitespaces)
    }

    private static func indent(of line: String) -> Int {
        var width = 0
        for character in line {
            if character == " " { width += 1 } else if character == "\t" { width += 4 } else { break }
        }
        return min(width / 2, 6)
    }
}
