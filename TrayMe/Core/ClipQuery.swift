import Foundation

/// A clipboard search. Every word must be in the clip's text or describe the clip:
/// "images yesterday", "from Safari", "invoice last week".
nonisolated struct ClipQuery: Sendable {
    private nonisolated struct Term: Sendable {
        /// Nil for "from Safari", which is never about the text.
        var text: String?
        var types: Set<ClipboardItem.Kind> = []
        var contact: TextClassifier.Contact?
        var since: Date?
        var until: Date?
        var sources: Set<String> = []
    }

    private let phrase: String
    private let terms: [Term]

    var isEmpty: Bool { terms.isEmpty }

    /// `appNames` maps bundle identifiers to names.
    init(_ query: String, appNames: [String: String] = [:], now: Date = .now, calendar: Calendar = .current) {
        phrase = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = phrase.split(whereSeparator: \.isWhitespace).map(String.init)
        var terms: [Term] = []
        var index = 0
        while index < words.count {
            let word = words[index]
            let next = index + 1 < words.count ? words[index + 1] : nil
            if word.lowercased() == "from", let next {
                let sources = Set(appNames.filter { Self.hasWord($0.value, startingWith: next) }.keys)
                if !sources.isEmpty {
                    terms.append(Term(text: nil, sources: sources))
                    index += 2
                    continue
                }
            }
            if word.lowercased() == "last", let next,
               let time = Self.pastTime(next.lowercased(), now: now, calendar: calendar) {
                terms.append(Term(text: "\(word) \(next)", since: time))
                index += 2
                continue
            }
            terms.append(Self.term(word, now: now, calendar: calendar))
            index += 1
        }
        self.terms = terms
    }

    func matches(_ item: ClipboardItem) -> Bool {
        // A protected clip must not show what it holds by turning up in a search.
        guard !item.isSecret else { return false }
        if terms.count > 1, item.contains(phrase) { return true }
        return terms.allSatisfy { Self.matches(item, $0) }
    }

    private static func matches(_ item: ClipboardItem, _ term: Term) -> Bool {
        if term.types.contains(item.type) { return true }
        if let source = item.source, term.sources.contains(source) { return true }
        if term.since != nil || term.until != nil,
           item.timestamp >= term.since ?? .distantPast, item.timestamp < term.until ?? .distantFuture { return true }
        if let contact = term.contact, item.contact == contact { return true }
        return term.text.map(item.contains) ?? false
    }

    private static func term(_ word: String, now: Date, calendar: Calendar) -> Term {
        var term = Term(text: word)
        let today = calendar.startOfDay(for: now)
        switch word.lowercased() {
        case "links", "urls": term.types = [.url]
        case "images", "pictures", "photos", "screenshots": term.types = [.image]
        case "files": term.types = [.file]
        case "code": term.types = [.code]
        case "emails": term.contact = .email
        case "phones": term.contact = .phone
        case "addresses": term.contact = .address
        case "today": term.since = today
        case "yesterday":
            term.since = calendar.date(byAdding: .day, value: -1, to: today)
            term.until = today
        default: break
        }
        return term
    }

    private static func pastTime(_ unit: String, now: Date, calendar: Calendar) -> Date? {
        switch unit {
        case "hour": calendar.date(byAdding: .hour, value: -1, to: now)
        case "week": calendar.date(byAdding: .day, value: -7, to: now)
        case "month": calendar.date(byAdding: .month, value: -1, to: now)
        default: nil
        }
    }

    private static func hasWord(_ name: String, startingWith start: String) -> Bool {
        name.split(separator: " ").contains {
            $0.range(of: start, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil
        }
    }
}
