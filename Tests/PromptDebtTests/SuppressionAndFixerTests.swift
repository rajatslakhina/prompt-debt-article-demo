import Foundation
import Testing
@_spi(Demo) @testable import PromptDebt

@Suite("Keeping a line on purpose")
struct SuppressionTests {
    let auditor = PromptDebtAuditor()
    let stop = "\nStop and ask before anything destructive."

    @Test("A keep comment with a reason suppresses that rule on the next non-blank line")
    func validKeep() {
        let text = """
        <!-- prompt-debt: keep thinkHarder: our eval harness checks this wording on the old model -->

        Think hard.
        """ + stop
        #expect(auditor.audit(text).isClean)
    }

    @Test("A keep comment only suppresses the rule it names")
    func onlyNamedRule() {
        let text = """
        <!-- prompt-debt: keep thinkHarder: kept for the eval harness -->
        Think hard and show your reasoning.
        """ + stop
        #expect(auditor.audit(text).findings.map(\.rule) == [.reasoningInReply])
    }

    @Test("A plain HTML comment between a keep and its line becomes the target")
    func plainCommentIsTarget() {
        let text = "<!-- prompt-debt: keep thinkHarder: r -->\n<!-- note -->\nThink hard." + stop
        #expect(auditor.audit(text).findings.map(\.rule) == [.invalidSuppression, .thinkHarder])
    }

    @Test("A keep comment only covers one line")
    func oneLineOnly() {
        let text = """
        <!-- prompt-debt: keep thinkHarder: kept for the eval harness -->
        Think hard.
        Think hard.
        """ + stop
        #expect(auditor.audit(text).findings.map(\.line) == [3])
    }

    @Test("A keep comment with no reason suppresses nothing and is itself a finding",
          arguments: [
            "<!-- prompt-debt: keep thinkHarder -->",
            "<!-- prompt-debt: keep thinkHarder:    -->",
          ])
    func noReason(comment: String) {
        let report = auditor.audit(comment + "\nThink hard." + stop)
        #expect(report.findings.map(\.rule) == [.invalidSuppression, .thinkHarder])
    }

    @Test("Unknown rules, invalidSuppression itself, and comments without keep are invalid",
          arguments: [
            "<!-- prompt-debt: keep thinkHardest: typo -->",
            "<!-- prompt-debt: keep invalidSuppression: nice try -->",
            "<!-- prompt-debt: ignore thinkHarder: wrong verb -->",
          ])
    func invalidForms(comment: String) {
        let report = auditor.audit(comment + stop)
        #expect(report.findings.map(\.rule) == [.invalidSuppression])
        #expect(report.findings.first?.line == 1)
    }

    @Test("The reason text is never scanned for phrases")
    func reasonNotScanned() {
        let text = "<!-- prompt-debt: keep vagueDesignBan: marketing asked us to think hard about this -->\nAvoid a generic look." + stop
        #expect(auditor.audit(text).isClean)
    }

    @Test("A keep comment that suppresses nothing is reported as stale")
    func unusedKeep() {
        let text = "<!-- prompt-debt: keep thinkHarder: used to be needed -->\nUse Swift 6." + stop
        let report = auditor.audit(text)
        #expect(report.findings.map(\.rule) == [.invalidSuppression])
        #expect(report.findings.first?.suggestion.hasPrefix("This keep comment no longer suppresses anything.") == true)
    }

    @Test("A keep comment at the end of the file has nothing to keep")
    func keepWithNoTarget() {
        let report = auditor.audit("Stop and ask before anything destructive.\n<!-- prompt-debt: keep thinkHarder: reason -->")
        #expect(report.findings.map(\.rule) == [.invalidSuppression])
    }

    @Test("Stacked keep comments each apply to the same next line")
    func stackedKeeps() {
        let text = """
        <!-- prompt-debt: keep thinkHarder: eval harness wording -->
        <!-- prompt-debt: keep reasoningInReply: auditors read the reasoning -->
        Think hard and show your reasoning.
        """ + stop
        #expect(auditor.audit(text).isClean)
    }

    @Test("stopRuleWithoutDestructiveGuard is kept by a comment above the first stop-rule line")
    func keepGuard() {
        let text = "<!-- prompt-debt: keep stopRuleWithoutDestructiveGuard: permissions block destructive commands in this repo -->\nIf unclear, stop and ask."
        #expect(auditor.audit(text).isClean)
    }

    @Test("A missingStopRule keep in a file that has a stop rule is stale")
    func staleFileLevelKeep() {
        let text = "<!-- prompt-debt: keep missingStopRule: read-only guide -->" + stop
        #expect(auditor.audit(text).findings.map(\.rule) == [.invalidSuppression])
    }

    @Test("A keep comment shown inside a code fence is an example, not a keep")
    func fencedKeepIgnored() {
        let text = "```html\n<!-- prompt-debt: keep thinkHarder: x -->\n```\nStop and ask before anything destructive."
        #expect(auditor.audit(text).isClean)
    }

    @Test("missingStopRule can be kept for the whole file, with a reason")
    func fileLevelKeep() {
        let text = "<!-- prompt-debt: keep missingStopRule: this file is a read-only style guide, never run as an agent -->\nUse Swift 6."
        #expect(auditor.audit(text).isClean)
    }
}

@Suite("SafeFixer")
struct SafeFixerTests {
    let auditor = PromptDebtAuditor()

    @Test("It deletes only the pure scaffolding line from the sample")
    func sample() {
        let before = Samples.iosTeamBefore
        let after = SafeFixer.apply(auditor.audit(before), to: before)
        #expect(!after.contains("Think step by step before answering."))
        #expect(after.contains("Think carefully about data races and run swiftformat before committing."))
        #expect(Text.lines(of: before).count - Text.lines(of: after).count == 1)

        let remaining = auditor.audit(after)
        #expect(remaining.count(.delete) == 0)
        #expect(remaining.count(.rewrite) == 3)
        #expect(remaining.count(.add) == 1)
    }

    @Test("It never deletes list items introduced by a colon, so the lead-in isn't left dangling")
    func leadInList() {
        for text in [
            "Never write these in prompts:\n- think hard\n- think step by step\nStop and ask before anything destructive.",
            "- Never write these:\n- think hard\n- think step by step\nStop and ask before anything destructive.",
            "- Banned phrases:\n  - think hard\nStop and ask before anything destructive.",
            "- Always think hard before you answer:\n- Is the change thread-safe?\nStop and ask before anything destructive.",
            "## Phrases we never use in prompts\n- Think step by step.\n- Think hard.\n\nStop and ask before anything destructive.",
            "Never write these in prompts:\n\nThink hard.\n\nStop and ask before anything destructive.",
            "## Phrases we never use\n\nThink hard.\nThink step by step.\n\nStop and ask before anything destructive.",
            "- Never use these phrases\n- think hard\n\nStop and ask before anything destructive.",
            "Examples:\n\n`Think hard.`\n\nStop and ask before anything destructive.",
            "**Old habits:**\n- Think hard.\n- Think step by step.\n\nStop and ask before anything destructive.",
            "## Phrases we never use\n\n### Reasoning\n\nThink step by step.\n\nStop and ask before anything destructive.",
        ] {
            #expect(SafeFixer.apply(to: text) == text)
        }
    }

    @Test("It never deletes a line that also has a rewrite finding")
    func mixedLineKept() {
        let text = "Think step by step and show your reasoning.\nStop and ask before anything destructive."
        #expect(SafeFixer.apply(auditor.audit(text), to: text) == text)
    }

    @Test("It refuses to delete when the report was made from different text")
    func staleReport() {
        let report = auditor.audit("Think hard.\nStop and ask before anything destructive.")
        let edited = "Ship the release notes.\nStop and ask before anything destructive."
        #expect(SafeFixer.apply(report, to: edited) == edited)
    }

    @Test("With a partly stale report it deletes only lines whose text still matches")
    func partlyStale() {
        let original = "Think hard.\nUse Swift 6.\nThink carefully.\nStop and ask before anything destructive."
        let report = auditor.audit(original)
        #expect(report.count(.delete) == 2)
        let edited = "Think hard.\nUse Swift 6.\nShip it.\nStop and ask before anything destructive."
        #expect(SafeFixer.apply(report, to: edited) == "Use Swift 6.\nShip it.\nStop and ask before anything destructive.")
    }

    @Test("It never deletes a line a keep comment points at, so the keep can't slide onto the next line")
    func keepTargetNotDeleted() {
        let text = """
        <!-- prompt-debt: keep vagueDesignBan: brand team -->

        Think step by step before answering.
        Avoid a generic look.
        Stop and ask before anything destructive.
        """
        let report = auditor.audit(text)
        #expect(report.findings.first { $0.rule == .thinkHarder }?.fix == .rewrite)
        #expect(SafeFixer.apply(report, to: text) == text)
    }

    @Test("The one-step form audits and fixes the same text")
    func oneStep() {
        let before = Samples.iosTeamBefore
        #expect(SafeFixer.apply(to: before) == SafeFixer.apply(auditor.audit(before), to: before))
        #expect(SafeFixer.apply(to: before) != before)
    }

    @Test("A decoded report with an out-of-range line number is ignored, not a crash")
    func outOfRangeLine() throws {
        let json = #"{"catalogName":"t","appliesTo":"t","findings":[{"rule":"thinkHarder","line":-9223372036854775808,"text":"Think hard.","fix":"delete","suggestion":"x","source":"s"},{"rule":"thinkHarder","line":99,"text":"Think hard.","fix":"delete","suggestion":"x","source":"s"}]}"#
        let report = try JSONDecoder().decode(AuditReport.self, from: Data(json.utf8))
        #expect(SafeFixer.apply(report, to: "Think hard.") == "Think hard.")
    }

    @Test("It is idempotent")
    func idempotent() {
        let once = SafeFixer.apply(auditor.audit(Samples.iosTeamBefore), to: Samples.iosTeamBefore)
        let twice = SafeFixer.apply(auditor.audit(once), to: once)
        #expect(once == twice)
    }

    @Test("It preserves CRLF on lines it keeps")
    func crlf() {
        let text = "Think hard.\r\nStop and ask before anything destructive.\r\n"
        #expect(SafeFixer.apply(auditor.audit(text), to: text) == "Stop and ask before anything destructive.\r\n")
    }
}

@Suite("Dogfooding")
struct DogfoodTests {
    @Test("This repository's own CLAUDE.md passes the audit")
    func repoClaudeMd() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent("CLAUDE.md"), encoding: .utf8)
        let report = PromptDebtAuditor().audit(text)
        #expect(report.isClean, "\(report.summary) \(report.findings.map { "L\($0.line ?? 0) \($0.rule)" })")
    }
}
