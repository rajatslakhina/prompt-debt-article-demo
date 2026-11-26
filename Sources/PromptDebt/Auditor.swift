import Foundation

/// Audits an agent instruction file (CLAUDE.md, AGENTS.md, a saved project prompt) against a catalog.
///
/// The audit is deterministic text matching. It finds known outdated phrasing and checks that
/// the stop rule names destructive actions. It does not run a model, does not measure whether a
/// prompt makes output better, and does not read agent permission settings.
public struct PromptDebtAuditor: Sendable {
    public let catalog: Catalog

    public init(catalog: Catalog = .opus55) {
        self.catalog = catalog
    }

    public func audit(_ text: String) -> AuditReport {
        let lines = Text.lines(of: text)
        var keeps = Suppressions.parse(lines)
        var findings = keeps.invalid
        let fenced = Text.fencedLines(lines)

        for (index, line) in lines.enumerated() where !keeps.commentLines.contains(index) {
            let normalized = Text.normalize(line)
            for rule in catalog.phraseRules {
                let matched = rule.phrases.contains { Text.containsBounded($0, in: normalized) }
                guard matched, !keeps.consume(rule.id, line: index) else { continue }
                // A line some keep comment points at is never auto-deleted: deleting it would
                // silently move that keep onto the next line.
                let isKeepTarget = keeps.keeps.contains { $0.target == index }
                let standalone = !fenced.contains(index) && !isKeepTarget && Text.isStandalone(index, in: lines)
                findings.append(phraseFinding(rule: rule, index: index, line: line, normalized: normalized, standalone: standalone))
            }
        }

        findings.append(contentsOf: stopRuleFindings(lines: lines, keeps: &keeps))
        findings.append(contentsOf: keeps.unusedFindings())
        findings.sort(by: Self.order)
        return AuditReport(catalogName: catalog.name, appliesTo: catalog.appliesTo, findings: findings)
    }

    private func phraseFinding(rule: PhraseRule, index: Int, line: String, normalized: String, standalone: Bool) -> Finding {
        let leftover = Text.remainingWords(in: normalized, removing: rule.phrases, filler: catalog.fillerWords)
        let pure = leftover.isEmpty
        // Delete only a line that is a complete statement on its own and holds nothing but the
        // phrase and filler words. A wrapped sentence, table row or code-fence line is a rewrite.
        let fix: FixKind = (rule.deletableWhenPure && pure && standalone) ? .delete : .rewrite
        let suggestion = (pure ? nil : rule.mixedLineSuggestion) ?? rule.suggestion
        return Finding(rule: rule.id, line: index + 1, text: line, fix: fix, suggestion: suggestion, source: rule.source)
    }

    private func stopRuleFindings(lines: [String], keeps: inout Suppressions) -> [Finding] {
        // Fenced lines are examples, not rules: a quoted stop-rule template doesn't count.
        // Text inside HTML comments is a disabled rule (and some harnesses strip comments entirely),
        // so stop rules are matched against each line with its comments removed.
        let fenced = Text.fencedLines(lines)
        let uncommented = Text.strippingHTMLComments(lines)
        let stopLines = uncommented.enumerated()
            .filter { !keeps.commentLines.contains($0.offset) && !fenced.contains($0.offset) }
            .map { (offset: $0.offset, text: Text.normalize($0.element)) }
            .filter { entry in catalog.stopRuleMarkers.contains { Text.containsUnnegated($0, in: entry.text) } }

        guard let first = stopLines.first else {
            if keeps.consume(.missingStopRule, line: nil) { return [] }
            return [Finding(
                rule: .missingStopRule, line: nil, text: "", fix: .add,
                suggestion: "Add a rule for when to stop and ask, for example: \"\(catalog.stopRuleTemplate)\"",
                source: catalog.source
            )]
        }

        // The guard has to be part of a stop rule. "Feel free to force-push feature branches"
        // elsewhere in the file mentions a destructive action but does not guard against it.
        // Any one destructive marker on a stop line counts; this is a phrase check, not a proof.
        let hasGuard = stopLines.contains { entry in
            let text = entry.text.replacingOccurrences(of: "non-destructive", with: " ")
            return catalog.destructiveMarkers.contains { Text.containsUnnegated($0, in: text) }
        }
        if hasGuard || keeps.consume(.stopRuleWithoutDestructiveGuard, line: first.offset) {
            return []
        }
        let original = lines.indices.contains(first.offset) ? lines[first.offset] : ""
        return [Finding(
            rule: .stopRuleWithoutDestructiveGuard, line: first.offset + 1, text: original, fix: .add,
            suggestion: "Make the stop rule also cover anything destructive: deleting data, force-pushing, or changing anything outside this repository. Keep permission prompts on for destructive commands too.",
            source: catalog.source
        )]
    }

    /// Line findings first, in line order; whole-file findings last.
    private static func order(_ a: Finding, _ b: Finding) -> Bool {
        switch (a.line, b.line) {
        case let (x?, y?): return x != y ? x < y : a.rule.rawValue < b.rule.rawValue
        case (.some, .none): return true
        case (.none, .some): return false
        case (.none, .none): return a.rule.rawValue < b.rule.rawValue
        }
    }
}

/// The result of one audit.
public struct AuditReport: Sendable, Equatable, Codable {
    public let catalogName: String
    public let appliesTo: String
    public let findings: [Finding]

    public var isClean: Bool { findings.isEmpty }

    public func count(_ fix: FixKind) -> Int {
        findings.filter { $0.fix == fix }.count
    }

    /// One line suitable for a test failure message or a CI log.
    public var summary: String {
        if isClean { return "Clean against the \(catalogName) catalog (\(appliesTo))." }
        let noun = findings.count == 1 ? "finding" : "findings"
        let parts = FixKind.allCases.compactMap { kind -> String? in
            let n = count(kind)
            return n == 0 ? nil : "\(n) \(kind.rawValue)"
        }
        return "\(findings.count) \(noun) (\(parts.joined(separator: ", "))) against the \(catalogName) catalog (\(appliesTo))."
    }
}
