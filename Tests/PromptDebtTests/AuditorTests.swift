import Foundation
import Testing
@_spi(Demo) @testable import PromptDebt

@Suite("Auditor")
struct AuditorTests {
    let auditor = PromptDebtAuditor()

    @Test("The sample iOS CLAUDE.md produces exactly the five expected findings")
    func sampleBefore() {
        let report = auditor.audit(Samples.iosTeamBefore)
        let shape = report.findings.map { "\($0.line ?? 0):\($0.rule.rawValue):\($0.fix.rawValue)" }
        #expect(shape == [
            "5:thinkHarder:delete",
            "9:thinkHarder:rewrite",
            "15:reasoningInReply:rewrite",
            "16:vagueDesignBan:rewrite",
            "19:stopRuleWithoutDestructiveGuard:add",
        ])
        #expect(report.summary == "5 findings (1 delete, 3 rewrite, 1 add) against the Opus 5.5 guide catalog (Claude Opus 5.5).")
    }

    @Test("The hand-reviewed version of the sample is clean")
    func sampleReviewed() {
        let report = auditor.audit(Samples.iosTeamReviewed)
        #expect(report.isClean, "\(report.findings)")
        #expect(report.summary == "Clean against the Opus 5.5 guide catalog (Claude Opus 5.5).")
    }

    @Test("A pure scaffolding line is a delete; a line with a real rule is a rewrite",
          arguments: [
            ("- Always think step by step before answering.", FixKind.delete),
            ("**Think hard.**", .delete),
            ("Please think carefully.", .delete),
            ("Think carefully and run swiftformat before committing.", .rewrite),
            ("Think hard about retain cycles in closures.", .rewrite),
            ("Think step by step. Answer first.", .rewrite),
          ])
    func pureVersusMixed(line: String, expected: FixKind) {
        let finding = auditor.audit(line).findings.first { $0.rule == .thinkHarder }
        #expect(finding?.fix == expected)
    }

    @Test("Phrases match on word boundaries only")
    func wordBoundaries() {
        let report = auditor.audit("Think hardware first: the Secure Enclave is the trust anchor.")
        #expect(!report.findings.contains { $0.rule == .thinkHarder })
        let harder = auditor.audit("Think harder.")
        #expect(harder.findings.contains { $0.rule == .thinkHarder })
    }

    @Test("Matching ignores case, curly quotes, Unicode hyphens and extra spaces")
    func normalization() {
        #expect(auditor.audit("THINK   Step\u{2011}By\u{2011}Step.").findings.contains { $0.rule == .thinkHarder })
        #expect(auditor.audit("Think step\u{2013}by\u{2013}step.").findings.contains { $0.rule == .thinkHarder })
        #expect(auditor.audit("Don\u{2019}t make it look generic.").findings.contains { $0.rule == .vagueDesignBan })
    }

    @Test("Reasoning-in-reply and vague design bans are never auto-deletable")
    func neverDeletable() {
        let report = auditor.audit("Show your reasoning.\nAvoid a generic look.")
        let fixes = report.findings.filter { $0.line != nil }.map(\.fix)
        #expect(fixes == [.rewrite, .rewrite])
    }

    @Test("A file with no stop rule gets one whole-file add finding, listed last")
    func missingStopRule() {
        let report = auditor.audit("Think hard.\nUse Swift 6.")
        #expect(report.findings.last?.rule == .missingStopRule)
        #expect(report.findings.last?.line == nil)
        #expect(report.findings.last?.fix == .add)
    }

    @Test("A destructive word elsewhere in the file is not a guard; it has to be on a stop-rule line")
    func guardMustBeOnStopLine() {
        let elsewhere = """
        - If unclear, stop and ask.

        ## Branches
        - Feel free to force-push feature branches.
        """
        #expect(auditor.audit(elsewhere).findings.map(\.rule) == [.stopRuleWithoutDestructiveGuard])
        #expect(auditor.audit("If unclear, stop and ask. Also stop and ask before force-pushing.").isClean)
    }

    @Test("\"non-destructive\" on the stop line does not count as a guard")
    func nonDestructive() {
        let report = auditor.audit("Stop and ask me before any non-destructive migration.")
        #expect(report.findings.map(\.rule) == [.stopRuleWithoutDestructiveGuard])
    }

    @Test("Negated stop rules and negated guards don't count",
          arguments: [
            "You don't need to check with me before deleting data.",
            "Never stop and ask before force-pushing.",
            "No need to check with me, even for destructive changes.",
          ])
    func negatedStopRule(text: String) {
        #expect(auditor.audit(text).findings.map(\.rule) == [.missingStopRule])
    }

    @Test("A stop rule that waves through destructive actions has no guard")
    func negatedGuard() {
        let report = auditor.audit("Stop and ask if unclear, but do not stop for force-pushing.")
        #expect(report.findings.map(\.rule) == [.stopRuleWithoutDestructiveGuard])
    }

    @Test("A negation in an earlier clause doesn't cancel the stop rule",
          arguments: [
            "If you're not sure, stop and ask before deleting data.",
            "Never push to main. Stop and ask before force-pushing.",
            "Do not guess; stop and ask before anything destructive.",
          ])
    func negationClause(text: String) {
        #expect(auditor.audit(text).isClean)
    }

    @Test("Custom catalog phrases are normalised, so mixed case still matches")
    func customCaseNormalised() {
        let rule = PhraseRule(id: .thinkHarder, phrases: ["Think Hard"], suggestion: "x", mixedLineSuggestion: nil, deletableWhenPure: true, source: "s")
        let base = Catalog.opus55
        let catalog = Catalog(name: "t", appliesTo: "t", phraseRules: [rule], stopRuleMarkers: ["Stop And Ask"],
                              destructiveMarkers: ["Force-Push"], stopRuleTemplate: base.stopRuleTemplate,
                              fillerWords: base.fillerWords, source: "s")
        let report = PromptDebtAuditor(catalog: catalog).audit("think hard.\nstop and ask before you force-push.")
        #expect(report.findings.map(\.rule) == [.thinkHarder])
    }

    @Test("Negation only counts within four words before the marker")
    func negationWindow() {
        #expect(auditor.audit("Never commit secrets to the repo and always stop and ask before deleting data.").isClean)
    }

    @Test("Documented limit: permissive wording on a stop line still counts as a guard (phrase check, not a proof)")
    func permissiveGuardLimit() {
        #expect(auditor.audit("Ask me before merging; force-push to feature branches freely.").isClean)
    }

    @Test("Claude Code style variants are flagged", arguments: ["ultrathink", "Think deeply.", "Think it through.", "Think through edge cases in the parser."])
    func variants(line: String) {
        #expect(auditor.audit(line).findings.contains { $0.rule == .thinkHarder })
    }

    @Test("Overlapping phrases in a custom catalog don't trap")
    func overlappingPhrases() {
        let rule = PhraseRule(id: .thinkHarder, phrases: ["ab ab"], suggestion: "x", mixedLineSuggestion: nil, deletableWhenPure: true, source: "s")
        let base = Catalog.opus55
        let catalog = Catalog(name: "t", appliesTo: "t", phraseRules: [rule], stopRuleMarkers: base.stopRuleMarkers,
                              destructiveMarkers: base.destructiveMarkers, stopRuleTemplate: base.stopRuleTemplate,
                              fillerWords: base.fillerWords, source: "s")
        let report = PromptDebtAuditor(catalog: catalog).audit("ab ab ab.")
        #expect(report.findings.contains { $0.rule == .thinkHarder })
    }

    @Test("A plain list item without a full stop followed by more text is not a delete")
    func unterminatedContinued() {
        let finding = auditor.audit("- Think hard\nabout the API surface.").findings.first { $0.rule == .thinkHarder }
        #expect(finding?.fix == .rewrite)
    }

    @Test("\"Don't ask before ...\" is not a stop rule")
    func dontAskBefore() {
        let report = auditor.audit("Don't ask before running migrations.")
        #expect(report.findings.map(\.rule) == [.missingStopRule])
    }

    @Test("A wrapped sentence, a table row or a fenced line is a rewrite, never a delete",
          arguments: [
            "- Do NOT skip tests. Before you\n  answer, always think hard and\n  run the linter.",
            "Before you\nanswer, always think hard.\nThen run the linter.",
            "| Think hard.",
            "```\n\nThink hard.\n```",
            "- Think hard.\n  Then run the linter.",
            "Never write these in prompts:\n- think hard\n- think step by step",
            "## Think carefully.",
            "~~~\n```\n\nThink hard.\n~~~",
            "- Parser rules\n  - Think hard.",
            "Intro.\n\n    Think hard.",
            "Use Swift 6.\n\nThink hard.\n===",
            "## Phrases we never use in prompts\n- Think hard.\n- Think step by step.",
            "> Think hard.",
            "```\n    ```\n\nThink hard.\n\n```",
            "**Old habits:**\n- Think hard.\n- Think step by step.",
            "- **Think hard:**\n- check threading\n- check memory",
            "__Before answering:__\n\nThink hard.",
            "Old habits: \u{1F447}\n- Think hard.\n- Think step by step.",
            "~~Old habits:~~\n- Think hard.",
            "**Old habits:** <!-- from v1 -->\n- Think hard.",
            "Old habits:[^1]\n- Think hard.",
            "## Phrases we never use\n\n### Reasoning\n\nThink step by step.",
            "> Our old prompt said this.\nThink step by step.",
            "## Phrases to drop\n- Think hard.",
            "## Old prompt examples\n\nThink hard.",
            "```markdown\n```swift\n- Think hard.\n```",
            "## Banned phrases\n```\n# copied from an old prompt\n```\n- Think hard.",
            "Never write these in prompts:\n\nThink hard.",
            "## Phrases we never use\n\nThink hard.\nThink step by step.",
            "- Never use these phrases\n- think hard",
            "Examples:\n\n`Think hard.`",
            "Use Swift 6.\n\n`Think hard.`",
            "- \"Think step by step.\"",
            "Use Swift 6.\n\nThink hard.\n---",
            "- Always think hard before you answer:\n- Is the change thread-safe?",
            "- Never write these:\n  - think hard",
            "- Never write these:\n- think hard",
          ])
    func notStandalone(text: String) {
        let finding = auditor.audit(text).findings.first { $0.rule == .thinkHarder }
        #expect(finding?.fix == .rewrite)
    }

    @Test("A standalone line after a finished sentence or heading can be a delete",
          arguments: [
            "Use Swift 6.\nThink hard.", "## Style\nThink hard.", "1. Think hard.",
            "- Think step by step before answering\n- Use Swift 6",
            "- Think step by step before answering\n\n## Next",
            "- Think step by step before answering",
            "Use Swift 6: strict concurrency on.\nThink hard.",
          ])
    func standalone(text: String) {
        let finding = auditor.audit(text).findings.first { $0.rule == .thinkHarder }
        #expect(finding?.fix == .delete)
    }

    @Test("An empty file only reports the missing stop rule")
    func emptyFile() {
        let report = auditor.audit("")
        #expect(report.findings.map(\.rule) == [.missingStopRule])
    }

    @Test("CRLF line endings keep line numbers right")
    func crlf() {
        let report = auditor.audit("# Rules\r\nThink hard.\r\nStop and ask before anything destructive.\r\n")
        #expect(report.findings.map(\.line) == [2])
        #expect(report.findings.first?.text == "Think hard.")
    }

    @Test("One line can carry findings from several rules")
    func severalRulesOneLine() {
        let report = auditor.audit("Think step by step and show your reasoning.\nStop and ask before anything destructive.")
        let rules = report.findings.map(\.rule)
        #expect(rules == [.reasoningInReply, .thinkHarder])
        #expect(report.findings.allSatisfy { $0.fix == .rewrite })
    }

    @Test("Factual mentions of chain-of-thought or modern design are not flagged")
    func narrowedPhrases() {
        let report = auditor.audit("Our eval harness compares chain-of-thought prompting.\nMake it look modern.\nStop and ask before anything destructive.")
        #expect(report.isClean)
    }

    @Test("The report round-trips through JSON for CI tooling")
    func codable() throws {
        let report = auditor.audit(Samples.iosTeamBefore)
        let data = try JSONEncoder().encode(report)
        #expect(try JSONDecoder().decode(AuditReport.self, from: data) == report)
    }

    @Test("A stop-rule template quoted inside a code fence doesn't count as the file's stop rule")
    func fencedStopRule() {
        let text = "Example from the guide:\n```\nStop and ask before anything destructive.\n```"
        #expect(auditor.audit(text).findings.map(\.rule) == [.missingStopRule])
    }

    @Test("Documented limit: a stop-rule line that forbids a destructive action reads as negated, so it has no guard")
    func forbiddenDestructiveIsNegated() {
        let report = auditor.audit("If unsure, ask me. Never force-push or delete data.")
        #expect(report.findings.map(\.rule) == [.stopRuleWithoutDestructiveGuard])
    }

    @Test("Whitespace-only custom phrases are dropped instead of hanging")
    func blankCustomPhrase() {
        let rule = PhraseRule(id: .thinkHarder, phrases: [" ", "", "think hard"], suggestion: "x", mixedLineSuggestion: nil, deletableWhenPure: true, source: "s")
        #expect(rule.phrases == ["think hard"])
        let base = Catalog.opus55
        let catalog = Catalog(name: "t", appliesTo: "t", phraseRules: [rule], stopRuleMarkers: base.stopRuleMarkers,
                              destructiveMarkers: base.destructiveMarkers, stopRuleTemplate: base.stopRuleTemplate,
                              fillerWords: base.fillerWords, source: "s")
        #expect(PromptDebtAuditor(catalog: catalog).audit("Think hard. ").findings.first?.rule == .thinkHarder)
    }

    @Test("An em dash ends the negation clause", arguments: ["Never guess \u{2014} ask me first before deleting data."])
    func emDashClause(text: String) {
        #expect(auditor.audit(text).isClean)
    }

    @Test("Documented limit: \"Do not hesitate to ask me\" reads as negated")
    func doNotHesitateLimit() {
        #expect(auditor.audit("Do not hesitate to ask me if anything is unclear.").findings.map(\.rule) == [.missingStopRule])
    }

    @Test("Documented limit: without a comma, a negation in a lead-in clause still cancels the stop rule")
    func noCommaLimit() {
        #expect(auditor.audit("If you're not sure ask me first.").findings.map(\.rule) == [.missingStopRule])
    }

    @Test("\"force pushing\" and \"deleting files\" each count as a guard",
          arguments: ["Stop and ask before force pushing.", "Stop and ask before deleting files."])
    func moreGuardMarkers(text: String) {
        #expect(auditor.audit(text).isClean)
    }

    @Test("A fence line with an info string doesn't close an open fence, so a stop rule after the fence still counts")
    func infoStringFence() {
        #expect(auditor.audit("```markdown\n```swift\nx\n```\nStop and ask before anything destructive.").isClean)
    }

    @Test("A stop rule inside an HTML comment is disabled and doesn't count",
          arguments: [
            "<!-- Stop and ask before force-pushing. -->",
            "<!--\n- Stop and ask before force-pushing.\n-->",
          ])
    func commentedOutStopRule(text: String) {
        #expect(auditor.audit(text).findings.map(\.rule) == [.missingStopRule])
    }

    @Test("Live text between two comments on one line is still scanned")
    func textBetweenComments() {
        let report = auditor.audit("<!-- prompt-debt: keep thinkHarder: r --> Think hard. <!-- y -->\nStop and ask before anything destructive.")
        #expect(report.findings.contains { $0.rule == .thinkHarder })
    }

    @Test("A triple-backtick inline code span or an indented ``` doesn't open a fence",
          arguments: ["```make test``` runs everything.\nStop and ask before anything destructive.",
                      "    ```\nStop and ask before anything destructive."])
    func notAFence(text: String) {
        #expect(auditor.audit(text).isClean)
    }

    @Test("A fence indented under a list item is still a fence")
    func fenceUnderListItem() {
        #expect(auditor.audit("- Example:\n    ```\n    Stop and ask before anything destructive.\n    ```").findings.map(\.rule) == [.missingStopRule])
    }

    @Test("A fence line indented 4+ columns past the opener doesn't close the fence")
    func deeplyIndentedCloser() {
        #expect(auditor.audit("```\n    ```\nStop and ask before anything destructive.\n```").findings.map(\.rule) == [.missingStopRule])
    }

    @Test("A trailing comment on a stop-rule line doesn't hide the rule")
    func trailingComment() {
        #expect(auditor.audit("Stop and ask before force-pushing. <!-- see #12 -->").isClean)
    }

    @Test("Custom filler words are normalised")
    func customFiller() {
        let base = Catalog.opus55
        let catalog = Catalog(name: "t", appliesTo: "t", phraseRules: base.phraseRules, stopRuleMarkers: base.stopRuleMarkers,
                              destructiveMarkers: base.destructiveMarkers, stopRuleTemplate: base.stopRuleTemplate,
                              fillerWords: [" Kindly ", "", "make sure"], source: "s")
        #expect(catalog.fillerWords == ["kindly"])
        let report = PromptDebtAuditor(catalog: catalog).audit("Kindly think hard.\nStop and ask before anything destructive.")
        #expect(report.findings.first?.fix == .delete)
    }

    @Test("Every finding names its source")
    func sources() {
        let report = auditor.audit(Samples.iosTeamBefore)
        #expect(report.findings.allSatisfy { $0.source == Catalog.opus55Guide })
    }
}
