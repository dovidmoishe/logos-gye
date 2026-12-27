import Foundation

/// Formatting rules for KJV text and passages. Foundation-only so the unit tests compile it directly.
enum ScriptureText {
    /// The KJV marks words the translators supplied with square brackets. Readers see them in italics.
    static func attributed(_ text: String) -> AttributedString {
        var result = AttributedString()
        var buffer = ""
        var supplied = false
        func flush() {
            guard !buffer.isEmpty else { return }
            var run = AttributedString(buffer)
            if supplied { run.inlinePresentationIntent = .emphasized }
            result += run
            buffer = ""
        }
        for character in text {
            switch character {
            case "[": flush(); supplied = true
            case "]": flush(); supplied = false
            default: buffer.append(character)
            }
        }
        flush()
        return result
    }

    /// Text for copying, sharing and VoiceOver, without translator brackets.
    static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "[", with: "").replacingOccurrences(of: "]", with: "")
    }

    /// Marks every word of `query` (two letters or more) as strongly emphasized, ignoring case and diacritics.
    static func emphasizing(_ query: String, in text: String) -> AttributedString {
        var result = attributed(text)
        let words = query.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init).filter { $0.count > 1 }
        let characters = String(result.characters)
        for word in words {
            var searchStart = characters.startIndex
            while let found = characters.range(of: word, options: [.caseInsensitive, .diacriticInsensitive], range: searchStart..<characters.endIndex) {
                let lower = characters.distance(from: characters.startIndex, to: found.lowerBound)
                let length = characters.distance(from: found.lowerBound, to: found.upperBound)
                let start = result.index(result.startIndex, offsetByCharacters: lower)
                let end = result.index(start, offsetByCharacters: length)
                result[start..<end].inlinePresentationIntent = .stronglyEmphasized
                searchStart = found.upperBound
            }
        }
        return result
    }

    /// "John 3:16" for one verse, "John 3:16–18" for a run, "John 3:16, 18" otherwise.
    static func reference(for verses: [ReadingVerse]) -> String {
        let sorted = verses.sorted { ($0.bookOrder ?? 0, $0.chapter, $0.verse) < ($1.bookOrder ?? 0, $1.chapter, $1.verse) }
        guard let first = sorted.first else { return "" }
        guard sorted.allSatisfy({ $0.book == first.book && $0.chapter == first.chapter }) else {
            return sorted.map(\.reference).joined(separator: "; ")
        }
        let numbers = sorted.map(\.verse)
        let contiguous = zip(numbers, numbers.dropFirst()).allSatisfy { $1 == $0 + 1 }
        let span: String
        if numbers.count == 1 { span = "\(numbers[0])" }
        else if contiguous { span = "\(numbers[0])–\(numbers[numbers.count - 1])" }
        else { span = numbers.map(String.init).joined(separator: ", ") }
        return "\(first.book) \(first.chapter):\(span)"
    }

    /// Passage text followed by its reference and translation, as people paste it into messages.
    static func citation(for verses: [ReadingVerse]) -> String {
        let sorted = verses.sorted { ($0.chapter, $0.verse) < ($1.chapter, $1.verse) }
        guard let first = sorted.first else { return "" }
        let body = sorted.count == 1
            ? plain(first.text)
            : sorted.map { "\($0.verse) " + plain($0.text) }.joined(separator: " ")
        return "\u{201C}\(body)\u{201D}\n\(reference(for: sorted)) (\(first.translation.code))"
    }

    /// The first day of a plan the reader has not completed, or nil once the plan is finished.
    static func nextDay(of plan: ReadingPlan, progress: ReadingPlanProgress) -> ReadingPlan.Day? {
        let done = Set(progress.completedDays)
        return plan.days.first { !done.contains($0.day) }
    }
}
