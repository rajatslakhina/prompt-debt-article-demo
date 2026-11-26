import Foundation

enum Text {
    /// A line's content plus the terminator that ended it ("\n", "\r\n", or "" for the last line).
    struct Line {
        let content: String
        let terminator: String
    }

    /// Splits on LF and CRLF. Swift treats "\r\n" as one Character, so both are checked.
    static func splitLines(_ text: String) -> [Line] {
        var result: [Line] = []
        var current = ""
        for ch in text {
            if ch == "\n" || ch == "\r\n" {
                result.append(Line(content: current, terminator: String(ch)))
                current = ""
            } else {
                current.append(ch)
            }
        }
        result.append(Line(content: current, terminator: ""))
        return result
    }

    /// Line contents without terminators, so CRLF files keep correct line numbers.
    static func lines(of text: String) -> [String] {
        splitLines(text).map(\.content)
    }

    /// Lowercases, straightens curly quotes, maps U+2010-U+2012, U+FE63, the en dash and the minus sign to "-", and collapses whitespace.
    static func normalize(_ line: String) -> String {
        var out = ""
        var lastWasSpace = false
        for ch in line.lowercased() {
            let mapped: Character
            switch ch {
            case "\u{2018}", "\u{2019}": mapped = "'"
            case "\u{201C}", "\u{201D}": mapped = "\""
            case "\u{2010}", "\u{2011}", "\u{2012}", "\u{2013}", "\u{2212}", "\u{FE63}": mapped = "-"
            default: mapped = ch
            }
            if mapped.isWhitespace {
                if !lastWasSpace { out.append(" ") }
                lastWasSpace = true
            } else {
                out.append(mapped)
                lastWasSpace = false
            }
        }
        return out
    }

    /// Ranges of `phrase` in `text` that start and end on a word boundary.
    static func boundedRanges(of phrase: String, in text: String) -> [Range<String.Index>] {
        guard !phrase.isEmpty else { return [] }
        var result: [Range<String.Index>] = []
        var searchStart = text.startIndex
        while searchStart < text.endIndex,
              let found = text.range(of: phrase, range: searchStart..<text.endIndex) {
            let beforeOK = found.lowerBound == text.startIndex
                || !isWordCharacter(text[text.index(before: found.lowerBound)])
            let afterOK = found.upperBound == text.endIndex
                || !isWordCharacter(text[found.upperBound])
            if beforeOK && afterOK { result.append(found) }
            searchStart = text.index(after: found.lowerBound)
        }
        return result
    }

    /// Normalises catalog phrases and drops empty or whitespace-only ones, which would never
    /// match meaningfully and could make phrase removal loop.
    static func cleanPhrases(_ phrases: [String]) -> [String] {
        phrases.map { normalize($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Each line with the text inside HTML comments (`<!-- ... -->`, possibly spanning lines)
    /// removed. Lines inside code fences are returned unchanged. An unclosed `<!--` hides
    /// everything after it, as it would in rendered Markdown.
    static func strippingHTMLComments(_ lines: [String]) -> [String] {
        let fenced = fencedLines(lines)
        var open = false
        return lines.enumerated().map { index, line in
            if fenced.contains(index) { return line }
            var out = ""
            var rest = Substring(line)
            while !rest.isEmpty {
                if open {
                    guard let close = rest.range(of: "-->") else { break }
                    open = false
                    rest = rest[close.upperBound...]
                } else {
                    guard let start = rest.range(of: "<!--") else { out += rest; break }
                    out += rest[..<start.lowerBound]
                    open = true
                    rest = rest[start.upperBound...]
                }
            }
            return out
        }
    }

    /// 0-based indices of lines inside ``` or ~~~ code fences (the fence lines included).
    static func fencedLines(_ lines: [String]) -> Set<Int> {
        var result: Set<Int> = []
        var opener: (char: Character, count: Int, indent: Int)?
        var inListItem = false  // an unindented list item is open; its content may be indented
        for (index, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if opener == nil, !trimmed.isEmpty, !(line.first?.isWhitespace ?? false) {
                inListItem = isListMarker(trimmed)
            }
            guard let first = trimmed.first, first == "`" || first == "~" else {
                if opener != nil { result.insert(index) }
                continue
            }
            let run = trimmed.prefix { $0 == first }.count
            let leading = line.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
            if let open = opener {
                result.insert(index)
                // Close only on the same fence character, repeated at least as many times, with
                // nothing after it ("```swift" inside an open fence is content, not a close).
                let rest = trimmed.dropFirst(run).trimmingCharacters(in: .whitespaces)
                // ...and indented at most 3 columns more than the opener (CommonMark).
                if first == open.char && run >= open.count && rest.isEmpty && leading <= open.indent + 3 { opener = nil }
            } else if run >= 3
                        && !(first == "`" && trimmed.dropFirst(run).contains("`"))  // ```inline``` code span
                        // 4+ spaces is an indented code block, unless it's content under a list item
                        && (!(line.hasPrefix("    ") || line.hasPrefix("\t")) || inListItem) {
                result.insert(index)
                opener = (first, run, leading)
            }
        }
        return result
    }

    /// Whether the line is a complete statement on its own, so deleting it cannot cut a
    /// sentence in half: it starts a statement (after a blank line, a heading, a finished
    /// sentence, or as a list item), ends with a sentence terminator (or is a list item followed
    /// by a blank line, heading, another item or the end of the file), is not continued by an indented line, does not
    /// end with a lead-in colon (see `endsWithColon`), and is not a table row, a heading (ATX `#` or a line underlined with `===`/`---`), an indented code line, a nested list item,
    /// a line in a section (back to its heading, or under an enclosing higher-level heading that
    /// marks a ban list) containing a lead-in line (see `endsWithColon`) or a line that marks a ban list ("never", "avoid",
    /// ...), a blockquote or its lazy continuation line, a line starting with inline code, or a
    /// quoted list item.
    static func isStandalone(_ index: Int, in lines: [String]) -> Bool {
        guard lines.indices.contains(index) else { return false }
        let line = lines[index].trimmingCharacters(in: .whitespaces)
        if line.hasPrefix("|") || line.hasPrefix("#") { return false }
        let visible = strippingHTMLComments(lines)
        if endsWithColon(visible[index].trimmingCharacters(in: .whitespaces)) { return false }  // a lead-in owns the lines after it
        if line.hasPrefix(">") { return false }  // a blockquote is a quoted example

        let previous = index > 0 ? lines[index - 1].trimmingCharacters(in: .whitespaces) : ""
        if previous.hasPrefix(">") { return false }  // lazy continuation of a blockquote
        let isListItem = isListMarker(line)
        let starts = previous.isEmpty || previous.hasPrefix("#") || isListItem || endsSentence(previous)

        // An indented (4-space or tab) line that isn't a list item is an indented code block.
        if !isListItem && (lines[index].hasPrefix("    ") || lines[index].hasPrefix("\t")) { return false }

        // A nested item belongs to its parent item.
        let indent = lines[index].prefix { $0 == " " || $0 == "\t" }.count
        if isListItem && indent > 0 { return false }

        // An item in a list introduced by "...:" belongs to that sentence ("Never write these:"),
        // whether the lead-in is a plain line or itself a list item.
        // Walk back through this section, up to and including its heading. If any line there
        // is a lead-in (see `endsWithColon`) or marks a ban list ("## Phrases we never use", "- Never use these"),
        // this line may be an item or example under it, so it is not deleted. This errs toward
        // keeping lines: an unrelated "Do not ..." earlier in the section also blocks a delete.
        let isBanLead: (String) -> Bool = { t in banListWords.contains { containsBounded($0, in: normalize(t)) } }
        // Fenced lines still count for ":" and ban words (conservative), but only a real, unfenced
        // heading ends the section.
        let fenced = fencedLines(lines)
        var ceiling = Int.max  // after the nearest heading, only higher-level headings still enclose the line
        for i in stride(from: index - 1, through: 0, by: -1) {
            let t = lines[i].trimmingCharacters(in: .whitespaces)
            if t.isEmpty { continue }
            let level: Int? = fenced.contains(i) ? nil
                : (t.range(of: #"^#{1,6}(\s|$)"#, options: .regularExpression) != nil ? t.prefix { $0 == "#" }.count : nil)
            if ceiling == Int.max {
                if endsWithColon(visible[i].trimmingCharacters(in: .whitespaces)) || isBanLead(t) { return false }
                if let level { ceiling = level }
            } else if let level, level < ceiling {
                if isBanLead(t) { return false }  // an enclosing ban-list heading
                ceiling = level
            }
            if ceiling == 1 { break }
        }

        // A line that starts with inline code is an example.
        if line.hasPrefix("`") { return false }

        // A list item whose text is quoted ("- \"Think step by step.\"") is an example.
        if isListItem, let marker = line.firstIndex(of: " ") {
            let content = line[line.index(after: marker)...].trimmingCharacters(in: .whitespaces)
            if let first = content.first, "\"'\u{201C}\u{2018}`".contains(first) { return false }
        }

        let next = index + 1 < lines.count ? lines[index + 1] : ""
        let nextTrimmed = next.trimmingCharacters(in: .whitespaces)
        let continued = !nextTrimmed.isEmpty && (next.first?.isWhitespace ?? false)
        // Many CLAUDE.md bullets have no full stop. A list item still ends cleanly when the
        // next line is blank, a heading, another list item, or the end of the file.
        let nextIsBoundary = nextTrimmed.isEmpty || nextTrimmed.hasPrefix("#")
            || isListMarker(nextTrimmed)
        let ends = endsSentence(line) || (isListItem && nextIsBoundary)

        // A line underlined with === or --- is a Setext heading.
        let nextIsSetextUnderline = !nextTrimmed.isEmpty
            && (nextTrimmed.allSatisfy { $0 == "=" } || nextTrimmed.allSatisfy { $0 == "-" })
        if nextIsSetextUnderline { return false }

        return starts && ends && !continued
    }

    /// Words in a list's lead-in that mark the list as phrases to avoid, not instructions.
    static let banListWords = [
        "never", "don't", "do not", "avoid", "banned", "not", "forbidden", "prohibited", "stop using",
        "drop", "remove", "outdated", "legacy", "phrase", "phrases", "example", "examples", "wording",
    ]

    private static func isListMarker(_ trimmed: String) -> Bool {
        ["- ", "* ", "+ "].contains { trimmed.hasPrefix($0) }
            || trimmed.range(of: #"^\d+[.)] "#, options: .regularExpression) != nil
    }

    /// Whether the line's last ":" is followed only by non-letters and non-digits, so it reads as a
    /// lead-in: "**Old habits:**", "~~Old habits:~~", "Old habits: 👇", "Before answering:".
    /// Trailing footnote references ("Old habits:[^1]") are ignored; callers pass text with HTML
    /// comments already removed.
    private static func endsWithColon(_ text: String) -> Bool {
        let text = text.replacingOccurrences(of: #"(\[\^[^\]]*\]\s*)+$"#, with: "", options: .regularExpression)
        guard let colon = text.lastIndex(of: ":") else { return false }
        return text[text.index(after: colon)...].allSatisfy { !$0.isLetter && !$0.isNumber }
    }

    /// Ends with . ! or ? once trailing markdown emphasis (* _ `) is ignored.
    private static func endsSentence(_ text: String) -> Bool {
        var trimmed = Substring(text)
        while let last = trimmed.last, "*_`".contains(last) { trimmed = trimmed.dropLast() }
        guard let last = trimmed.last else { return false }
        return ".!?".contains(last)
    }

    /// Words that, within the four words before a phrase and in the same clause, negate it ("don't need to check with me").
    static let negations: Set<String> = ["don't", "dont", "do not", "never", "no need to", "without", "needn't", "not"]

    /// Whether `phrase` appears on word boundaries with no negation in the four words before it.
    static func containsUnnegated(_ phrase: String, in text: String) -> Bool {
        boundedRanges(of: phrase, in: text).contains { range in
            // Look back at most four words, and never past the start of the current clause,
            // so "If you're not sure, stop and ask" still counts as a stop rule.
            let prefix = text[text.startIndex..<range.lowerBound]
            let clauseStart = prefix.lastIndex(where: { ".;:!?,\u{2014}".contains($0) }).map { prefix.index(after: $0) } ?? prefix.startIndex
            let before = prefix[clauseStart...].split(separator: " ").suffix(4).joined(separator: " ")
            return !negations.contains { containsBounded($0, in: before) }
        }
    }

    static func containsBounded(_ phrase: String, in text: String) -> Bool {
        !boundedRanges(of: phrase, in: text).isEmpty
    }

    /// Words left on the line after removing the matched phrases, filler words and bare numbers.
    static func remainingWords(in text: String, removing phrases: [String], filler: Set<String>) -> [String] {
        var stripped = text
        for phrase in phrases {
            // One match at a time: overlapping matches ("ab ab" in "ab ab ab") would leave stale indices.
            while let range = boundedRanges(of: phrase, in: stripped).first {
                stripped.replaceSubrange(range, with: " ")
            }
        }
        return stripped
            .split(whereSeparator: { !isWordCharacter($0) })
            .map(String.init)
            .filter { !filler.contains($0) && !$0.allSatisfy(\.isNumber) }  // "1." list markers
    }

    private static func isWordCharacter(_ ch: Character) -> Bool {
        ch.isLetter || ch.isNumber
    }
}
