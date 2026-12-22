import Foundation

/// Finds passwords, keys and card numbers in copied text.
/// The rules are strict on purpose: a missed secret is still local, but a false
/// alarm would hide something the user wanted to keep.
nonisolated enum SecretDetector {
    private static let sampleLength = 20_000

    private static let patterns: [NSRegularExpression] = [
        #"-----BEGIN (?:[A-Z]+ )*PRIVATE KEY(?: BLOCK)?-----"#,
        #"\b(?:AKIA|ASIA)[0-9A-Z]{16}\b"#,
        #"\bgh[pousr]_[A-Za-z0-9]{36,}\b"#,
        #"\bgithub_pat_[A-Za-z0-9_]{50,}\b"#,
        #"\bglpat-[A-Za-z0-9_-]{20,}\b"#,
        #"\bxox[abeoprs]-[A-Za-z0-9-]{20,}\b"#,
        #"\bsk-(?:ant-|proj-)?[A-Za-z0-9_-]{32,}\b"#,
        #"\b[rs]k_live_[A-Za-z0-9]{20,}\b"#,
        #"\bAIza[0-9A-Za-z_-]{35}\b"#,
        #"\beyJ[A-Za-z0-9_-]{8,}\.eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}"#,
        #"\b(?:mysql|postgres|postgresql|mongodb(?:\+srv)?|redis|amqp)://[^\s:/@]+:[^\s@]+@"#,
        #"\A\s*(?i:password|passwd|pwd|passcode)\s*[:=]\s*\S{6,}\s*\z"#
    ].compactMap { try? NSRegularExpression(pattern: $0) }

    static func containsSecret(_ text: String) -> Bool {
        let sample = String(text.prefix(sampleLength))
        if isCardNumber(sample) { return true }
        let range = NSRange(sample.startIndex..., in: sample)
        return patterns.contains { $0.firstMatch(in: sample, range: range) != nil }
    }

    /// The whole text must be one card number, with a valid check digit.
    static func isCardNumber(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (13...23).contains(trimmed.count),
              trimmed.allSatisfy({ ("0"..."9").contains($0) || $0 == " " || $0 == "-" }) else { return false }
        let digits = trimmed.compactMap(\.wholeNumberValue)
        guard (13...19).contains(digits.count), let first = digits.first, (2...6).contains(first),
              Set(digits).count > 1 else { return false }
        var sum = 0
        for (offset, digit) in digits.reversed().enumerated() {
            if offset.isMultiple(of: 2) {
                sum += digit
            } else {
                sum += digit * 2 > 9 ? digit * 2 - 9 : digit * 2
            }
        }
        return sum.isMultiple(of: 10)
    }
}
