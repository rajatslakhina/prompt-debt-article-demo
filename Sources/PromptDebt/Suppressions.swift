import Foundation

/// Parses `<!-- prompt-debt: keep <rule>: <reason> -->` comments.
///
/// A valid comment suppresses that rule on the next non-blank line that is not itself a
/// prompt-debt comment (so keep comments can stack; any other line, including a plain HTML
/// comment, becomes the target). For
/// `missingStopRule`, which has no line, a valid comment anywhere in the file covers the
/// whole file. For `stopRuleWithoutDestructiveGuard`, put the comment above the first line
/// that contains a stop rule, because that is the line the finding is reported on.
///
/// A comment with no reason, naming an unknown rule, using a verb other than `keep`, with no line
/// after it, or that ends up suppressing nothing, becomes an `invalidSuppression` finding: a kept
/// line should carry a written reason a reviewer can disagree with, and a stale exception should
/// not linger.
struct Suppressions {
    static let marker = "prompt-debt:"

    struct Keep {
        let commentIndex: Int
        let commentText: String
        let rule: RuleID
        /// 0-based target line, or `nil` for a file-level keep.
        let target: Int?
    }

    /// 0-based indices of comment lines, which are never scanned for phrases.
    private(set) var commentLines: Set<Int> = []
    private(set) var keeps: [Keep] = []
    private(set) var invalid: [Finding] = []
    private var used: Set<Int> = []  // indices into `keeps`

    static let source = "https://github.com/rajatslakhina/prompt-debt-article-demo#keeping-a-line-on-purpose"

    /// Returns whether `rule` is kept on `line`, and records that the keep was used.
    mutating func consume(_ rule: RuleID, line index: Int?) -> Bool {
        var hit = false
        for (k, keep) in keeps.enumerated() where keep.rule == rule && keep.target == index {
            used.insert(k)
            hit = true
        }
        return hit
    }

    /// Keep comments that never suppressed anything.
    func unusedFindings() -> [Finding] {
        keeps.enumerated().filter { !used.contains($0.offset) }.map { _, keep in
            Finding(
                rule: .invalidSuppression, line: keep.commentIndex + 1, text: keep.commentText, fix: .rewrite,
                suggestion: "This keep comment no longer suppresses anything. Delete it, or move it above the line it is meant to keep.",
                source: Self.source
            )
        }
    }

    static func parse(_ lines: [String]) -> Suppressions {
        var result = Suppressions()
        // A keep comment shown as an example inside a code fence is not a real keep.
        let fenced = Text.fencedLines(lines)
        for (index, line) in lines.enumerated() where !fenced.contains(index) && commentBody(line) != nil {
            result.commentLines.insert(index)
        }
        for (index, line) in lines.enumerated() where !fenced.contains(index) {
            guard let body = commentBody(line) else { continue }
            switch parseBody(body) {
            case .success(let rule):
                if rule == .missingStopRule {
                    result.keeps.append(Keep(commentIndex: index, commentText: line, rule: rule, target: nil))
                } else if let target = nextContentLine(after: index, in: lines) {
                    result.keeps.append(Keep(commentIndex: index, commentText: line, rule: rule, target: target))
                } else {
                    result.invalid.append(invalidFinding(index, line, "This keep comment has no line after it to keep."))
                }
            case .failure(let problem):
                result.invalid.append(invalidFinding(index, line, problem.message))
            }
        }
        return result
    }

    private static func invalidFinding(_ index: Int, _ line: String, _ message: String) -> Finding {
        Finding(
            rule: .invalidSuppression, line: index + 1, text: line, fix: .rewrite,
            suggestion: "\(message) Write it as <!-- prompt-debt: keep <rule>: <why this line stays> -->.",
            source: source
        )
    }

    struct Problem: Error {
        let message: String
    }

    /// The text between "prompt-debt:" and "-->", if this line is a prompt-debt comment.
    static func commentBody(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("<!--"), trimmed.hasSuffix("-->"),
              let start = trimmed.range(of: marker) else { return nil }
        let end = trimmed.index(trimmed.endIndex, offsetBy: -3)
        guard start.upperBound <= end else { return nil }
        // Two comments with live text between them ("<!-- a --> rule <!-- b -->") are not one keep comment.
        guard !trimmed[trimmed.index(trimmed.startIndex, offsetBy: 4)..<end].contains("-->") else { return nil }
        return String(trimmed[start.upperBound..<end]).trimmingCharacters(in: .whitespaces)
    }

    private static func parseBody(_ body: String) -> Result<RuleID, Problem> {
        guard body.hasPrefix("keep ") else {
            return .failure(Problem(message: "A prompt-debt comment must start with \"keep\"."))
        }
        let rest = body.dropFirst("keep ".count)
        guard let colon = rest.firstIndex(of: ":") else {
            return .failure(Problem(message: "This keep comment has no reason."))
        }
        let name = rest[..<colon].trimmingCharacters(in: .whitespaces)
        let reason = rest[rest.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        guard let rule = RuleID(rawValue: name), rule != .invalidSuppression else {
            return .failure(Problem(message: "\"\(name)\" is not a rule that can be kept."))
        }
        guard !reason.isEmpty else {
            return .failure(Problem(message: "This keep comment has no reason."))
        }
        return .success(rule)
    }

    private static func nextContentLine(after index: Int, in lines: [String]) -> Int? {
        var i = index + 1
        while i < lines.count {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty && commentBody(lines[i]) == nil { return i }
            i += 1
        }
        return nil
    }
}
