/// A phrase that marks a line as outdated for one model family.
public struct PhraseRule: Sendable {
    public let id: RuleID
    /// Phrases matched on word boundaries. Normalised (lowercased, quotes and hyphens mapped) on init.
    public let phrases: [String]
    /// Advice when the line is nothing but this phrase plus filler words.
    public let suggestion: String
    /// Advice when the line also carries a real rule. `nil` means `suggestion` is shown for every
    /// match. Whether a pure line may be deleted is controlled by `deletableWhenPure`, not by this field.
    public let mixedLineSuggestion: String?
    /// Whether a line that is pure scaffolding may be deleted by `SafeFixer`.
    public let deletableWhenPure: Bool
    public let source: String

    public init(
        id: RuleID,
        phrases: [String],
        suggestion: String,
        mixedLineSuggestion: String?,
        deletableWhenPure: Bool,
        source: String
    ) {
        self.id = id
        self.phrases = Text.cleanPhrases(phrases)
        self.suggestion = suggestion
        self.mixedLineSuggestion = mixedLineSuggestion
        self.deletableWhenPure = deletableWhenPure
        self.source = source
    }
}

/// A versioned set of checks for one model family.
///
/// A catalog is not a quality metric. It encodes one vendor's published advice for one
/// model, so it goes stale when the model changes, the same way the prompts it checks do.
public struct Catalog: Sendable {
    public let name: String
    /// The model family this advice was written for.
    public let appliesTo: String
    public let phraseRules: [PhraseRule]
    /// Phrases that show the file says when to stop and ask.
    public let stopRuleMarkers: [String]
    /// Phrases that, on a stop-rule line, show the rule covers destructive actions.
    public let destructiveMarkers: [String]
    /// Text suggested when the stop rule is missing.
    public let stopRuleTemplate: String
    /// Single words ignored when deciding whether a matched line is pure scaffolding.
    /// Multi-word or blank entries are dropped, because lines are compared word by word.
    public let fillerWords: Set<String>
    public let source: String

    public init(
        name: String,
        appliesTo: String,
        phraseRules: [PhraseRule],
        stopRuleMarkers: [String],
        destructiveMarkers: [String],
        stopRuleTemplate: String,
        fillerWords: Set<String>,
        source: String
    ) {
        self.name = name
        self.appliesTo = appliesTo
        self.phraseRules = phraseRules
        self.stopRuleMarkers = Text.cleanPhrases(stopRuleMarkers)
        self.destructiveMarkers = Text.cleanPhrases(destructiveMarkers)
        self.stopRuleTemplate = stopRuleTemplate
        self.fillerWords = Set(fillerWords.map { Text.normalize($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.contains(" ") })
        self.source = source
    }
}

extension Catalog {
    /// Anthropic's guide "Getting the most out of Opus 5.5 in Claude and Claude Code".
    public static let opus55Guide = "https://claude.dev/blog/getting-the-most-out-of-opus-5-5/"

    /// Checks taken from Anthropic's published Opus 5.5 guidance.
    public static let opus55 = Catalog(
        name: "Opus 5.5 guide",
        appliesTo: "Claude Opus 5.5",
        phraseRules: [
            PhraseRule(
                id: .thinkHarder,
                phrases: [
                    "think hard", "think harder", "think carefully", "think step by step", "think step-by-step",
                    "think deeply", "think it through", "think through", "ultrathink",
                ],
                suggestion: "Delete it. Opus 5.5 already thinks before every reply. For a quick answer, say \"Answer directly\"; to change depth, change effort.",
                mixedLineSuggestion: "Keep the real rule on this line and drop the \"think\" wording, or replace it with the concrete check you actually want.",
                deletableWhenPure: true,
                source: opus55Guide
            ),
            PhraseRule(
                id: .reasoningInReply,
                phrases: ["show your reasoning", "show your thinking", "reasoning in the reply", "reasoning in your reply"],
                suggestion: "Ask for what you need instead, for example: \"Explain why you chose this approach in three sentences.\"",
                mixedLineSuggestion: nil,
                deletableWhenPure: false,
                source: opus55Guide
            ),
            PhraseRule(
                id: .vagueDesignBan,
                phrases: ["avoid a generic look", "avoid generic design", "avoid a generic design", "don't make it look generic"],
                suggestion: "Name the specific patterns you don't want (for example: no off-white background, no pill-shaped buttons). A general ban mostly swaps one default for another.",
                mixedLineSuggestion: nil,
                deletableWhenPure: false,
                source: opus55Guide
            ),
        ],
        stopRuleMarkers: ["stop and ask", "ask me", "ask first", "ask before", "ask the user", "check with me"],
        destructiveMarkers: [
            "destructive", "force-push", "force push", "force-pushing", "force pushing", "deleting data", "delete data",
            "deleting files", "delete files",
            "outside this repository", "outside this repo",
        ],
        stopRuleTemplate: "When a step doesn't need my input, keep going. Stop and ask only when you can't continue without me, or before anything destructive: deleting data, force-pushing, or changing anything outside this repository.",
        fillerWords: [
            "always", "please", "really", "very", "and", "before", "answering", "responding",
            "replying", "you", "make", "sure", "to", "every", "time", "each", "answer", "do",
        ],
        source: opus55Guide
    )
}
