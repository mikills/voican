import Foundation

struct LiveDeltaNormalizer: Equatable, Sendable {
    private var pendingCommandTail: String = ""

    mutating func normalize(_ delta: String) -> String? {
        let hadLeadingSpace = delta.hasPrefix(" ")
        let trimmed = delta.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var working = pendingCommandTail + trimmed
        working = Self.collapseWhitespace(in: working)

        let extracted = Self.extractPendingCommandTail(from: working)
        pendingCommandTail = extracted.pendingTail

        guard !extracted.readyText.isEmpty else { return nil }

        let shouldStripAutoPeriod = !Self.endsWithPeriodCommand(extracted.readyText)
        var normalized = Self.parseSpokenCommands(in: extracted.readyText)
        normalized = Self.removeNonSpeechArtifacts(in: normalized)
        normalized = Self.removeSpacesBeforePunctuation(in: normalized)
        if shouldStripAutoPeriod {
            normalized = Self.stripTrailingAutoPeriod(in: normalized)
        }

        normalized = normalized.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return nil }

        if hadLeadingSpace, let first = normalized.first, !Self.isInlinePunctuation(first) {
            return " " + normalized
        }

        return normalized
    }

    mutating func reset() {
        pendingCommandTail = ""
    }

    private static func extractPendingCommandTail(from text: String) -> (readyText: String, pendingTail: String) {
        let words = text.split(separator: " ").map(String.init)
        guard !words.isEmpty else { return ("", "") }

        if let last = words.last, isCommandPrefix([last]) {
            let readyWords = words.dropLast()
            return (readyWords.joined(separator: " "), last + " ")
        }

        if words.count >= 2 {
            let trailingPair = Array(words.suffix(2))
            if isCommandPrefix(trailingPair) {
                let readyWords = words.dropLast(2)
                return (readyWords.joined(separator: " "), trailingPair.joined(separator: " ") + " ")
            }
        }

        return (text, "")
    }

    private static func isCommandPrefix(_ words: [String]) -> Bool {
        let lowered = words.map { normalizeCommandToken($0) }
        return spokenCommands.contains { command in
            lowered.count < command.words.count && Array(command.words.prefix(lowered.count)) == lowered
        }
    }

    private static func parseSpokenCommands(in text: String) -> String {
        let words = text.split(separator: " ").map(String.init)
        var output: [String] = []
        var index = 0

        while index < words.count {
            if let match = commandMatch(in: words, startingAt: index) {
                output.append(match.replacement)
                index += match.length
            } else {
                output.append(words[index])
                index += 1
            }
        }

        return output.joined(separator: " ")
    }

    private static func commandMatch(in words: [String], startingAt index: Int) -> (replacement: String, length: Int)? {
        for command in spokenCommands {
            guard index + command.words.count <= words.count else { continue }
            let candidate = words[index..<(index + command.words.count)].map { normalizeCommandToken($0) }
            if candidate == command.words {
                return (command.replacement, command.words.count)
            }
        }

        return nil
    }

    private static func normalizeCommandToken(_ token: String) -> String {
        token
            .lowercased()
            .trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
    }

    private static func endsWithPeriodCommand(_ text: String) -> Bool {
        let words = text.split(separator: " ").map { normalizeCommandToken(String($0)) }
        guard let last = words.last else { return false }
        if ["period", "point", "dot"].contains(last) { return true }
        guard words.count >= 2 else { return false }
        return Array(words.suffix(2)) == ["full", "stop"]
    }

    private static let spokenCommands: [(words: [String], replacement: String)] = [
        (["question", "mark"], "?"),
        (["exclamation", "mark"], "!"),
        (["full", "stop"], "."),
        (["open", "square", "bracket"], "["),
        (["close", "square", "bracket"], "]"),
        (["open", "parenthesis"], "("),
        (["close", "parenthesis"], ")"),
        (["open", "curly", "bracket"], "{"),
        (["close", "curly", "bracket"], "}"),
        (["open", "angle", "bracket"], "<"),
        (["close", "angle", "bracket"], ">"),
        (["at", "sign"], "@"),
        (["hashtag", "sign"], "#"),
        (["pound", "sterling", "sign"], "£"),
        (["dollar", "sign"], "$"),
        (["euro", "sign"], "€"),
        (["yen", "sign"], "¥"),
        (["cent", "sign"], "¢"),
        (["equal", "sign"], "="),
        (["greater", "than", "sign"], ">"),
        (["less", "than", "sign"], "<"),
        (["minus", "sign"], "-"),
        (["multiplication", "sign"], "x"),
        (["plus", "sign"], "+"),
        (["copyright", "sign"], "©"),
        (["registered", "sign"], "®"),
        (["trademark", "sign"], "™"),
        (["period"], "."),
        (["point"], "."),
        (["dot"], "."),
        (["comma"], ","),
        (["colon"], ":"),
        (["semicolon"], ";"),
        (["dash"], "–"),
        (["hyphen"], "-"),
        (["ellipsis"], "…"),
        (["apostrophe"], "'"),
        (["quote"], "\""),
        (["ampersand"], "&"),
        (["asterisk"], "*"),
        (["backslash"], "\\"),
        (["forward", "slash"], "/"),
        (["caret"], "^"),
        (["underscore"], "_"),
        (["vertical", "bar"], "|"),
        (["degree", "sign"], "°"),
    ].sorted { lhs, rhs in
        lhs.words.count > rhs.words.count
    }

    private static func collapseWhitespace(in text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func removeSpacesBeforePunctuation(in text: String) -> String {
        text.replacingOccurrences(
            of: #"\s+([,.;:!?\]\)\}>])"#,
            with: "$1",
            options: .regularExpression
        )
    }

    private static func removeNonSpeechArtifacts(in text: String) -> String {
        text.replacingOccurrences(
            of: #"\[\s*(silence|blank audio|no speech|inaudible|background noise|noise|music|applause|laughter)\s*\]"#,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
    }

    private static func stripTrailingAutoPeriod(in text: String) -> String {
        text.replacingOccurrences(
            of: #"\.+$"#,
            with: "",
            options: .regularExpression
        )
    }

    private static func isInlinePunctuation(_ character: Character) -> Bool {
        [",", ".", "!", "?", ";", ":", "]", ")", "}", ">"].contains(character)
    }
}
