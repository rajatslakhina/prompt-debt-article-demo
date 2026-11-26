/// Every check the auditor runs.
public enum RuleID: String, Sendable, CaseIterable, Codable {
    /// "Think hard", "think step by step" and friends.
    case thinkHarder
    /// Asking the model to reproduce its internal reasoning in the reply.
    case reasoningInReply
    /// A vague design ban such as "avoid a generic look".
    case vagueDesignBan
    /// The file never says when to stop and ask.
    case missingStopRule
    /// There is a stop rule, but no stop-rule line names a destructive action without negating it.
    case stopRuleWithoutDestructiveGuard
    /// A keep comment with no reason, an unknown rule, a verb other than `keep`, no line after it, or that suppresses nothing.
    case invalidSuppression
}

/// What should happen to a finding.
public enum FixKind: String, Sendable, Codable, CaseIterable {
    /// The line is pure scaffolding. Deleting it loses no project rule, so the safe fixer may remove it.
    case delete
    /// A person has to change this line: it mixes a real rule with outdated wording, isn't safe
    /// to delete on its own, or matches a rule that is never auto-deleted.
    case rewrite
    /// Something the file should say is missing. A person has to write it.
    case add
}

/// One problem in an agent instruction file.
public struct Finding: Sendable, Equatable, Codable {
    public let rule: RuleID
    /// 1-based line number, or `nil` for a whole-file finding.
    public let line: Int?
    /// The offending line as written (empty for a whole-file finding).
    public let text: String
    public let fix: FixKind
    public let suggestion: String
    /// Where the advice behind this rule comes from.
    public let source: String

    public init(rule: RuleID, line: Int?, text: String, fix: FixKind, suggestion: String, source: String) {
        self.rule = rule
        self.line = line
        self.text = text
        self.fix = fix
        self.suggestion = suggestion
        self.source = source
    }
}
