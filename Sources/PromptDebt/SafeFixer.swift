/// Deletes only lines the catalog marks as pure scaffolding; never adds or rewrites text.
///
/// It deletes a line when every finding on that line is `.delete`, which the auditor only
/// assigns to standalone lines holding nothing but an outdated phrase and filler words
/// ("Think step by step before answering."), and never to a line a keep comment points at.
/// It never rewrites a line and never adds text: those change behaviour, so a person makes
/// them in a reviewed pull request.
///
/// If the report was made from different text (a line's content no longer matches the
/// finding), that line is left alone rather than deleting the wrong line.
public enum SafeFixer {
    /// Audits `text` and applies the safe deletions in one step. Prefer this form.
    public static func apply(to text: String, auditor: PromptDebtAuditor = PromptDebtAuditor()) -> String {
        apply(auditor.audit(text), to: text)
    }

    /// Applies a report you already have. The report must come from this exact `text`: the
    /// line-text check catches edits to a flagged line, but not a line that has since moved
    /// into a code fence, been wrapped, or gained a keep comment above it.
    public static func apply(_ report: AuditReport, to text: String) -> String {
        var allDelete: [Int: Bool] = [:]  // 1-based line → every finding on it is a delete
        var expected: [Int: String] = [:]
        for finding in report.findings {
            guard let line = finding.line else { continue }
            allDelete[line] = (allDelete[line] ?? true) && finding.fix == .delete
            expected[line] = finding.text
        }

        let lines = Text.splitLines(text)
        let doomed = Set(allDelete.compactMap { line, deletable -> Int? in
            guard deletable, line >= 1, line <= lines.count else { return nil }
            return lines[line - 1].content == expected[line] ? line : nil
        })
        guard !doomed.isEmpty else { return text }

        return lines.enumerated()
            .filter { !doomed.contains($0.offset + 1) }
            .map { $0.element.content + $0.element.terminator }
            .joined()
    }
}
