# PromptDebt

A small Swift package that audits an agent instruction file (CLAUDE.md, AGENTS.md, a saved project prompt) for **prompt debt**: lines written for an older model that still load into every agent session, and rules the current model's guidance says the file should have but doesn't. The checks are based on Anthropic's guide [Getting the most out of Opus 5.5](https://claude.dev/blog/getting-the-most-out-of-opus-5-5/); the exact phrase lists are mine.

Article: [Your CLAUDE.md Is Legacy Code: How to Audit Prompt Debt After Opus 5.5](https://medium.com/@er.rajatlakhina/your-claude-md-is-legacy-code-how-to-audit-prompt-debt-after-opus-5-5-93fea078f1bd) (Medium)

<img src="Demo/Screenshots/audit-cropped.png" alt="PromptDebt demo app on the iOS Simulator, Audit tab: counters show 1 delete, 3 rewrite and 1 add, followed by findings for lines 5, 9, 15 and 16 of a sample iOS team CLAUDE.md, each with a suggested fix." width="320">

## What it checks

| Rule | Example it flags | Fix |
|---|---|---|
| `thinkHarder` | "Think step by step before answering." (also "think hard/harder/carefully/deeply", "think it through", "think through", "ultrathink") | **delete** if the line stands alone and is only the phrase plus filler words, otherwise **rewrite** |
| `reasoningInReply` | "Show your reasoning in the reply so I can check it." | rewrite: ask for what you need, e.g. "Explain why you chose this approach in three sentences." |
| `vagueDesignBan` | "For new screens, avoid a generic look." | rewrite: name the specific patterns you don't want |
| `missingStopRule` | (no "stop and ask", "ask me", "ask first", "ask before", "ask the user" or "check with me" anywhere, ignoring negated uses) | add |
| `stopRuleWithoutDestructiveGuard` | "If anything is unclear, stop and ask me." where no stop-rule line names a destructive action | add: make the stop rule cover deleting data, force-pushing, or changing anything outside the repo |
| `invalidSuppression` | a keep comment with no reason, an unknown rule, a verb other than `keep`, no line after it, or nothing left to suppress | rewrite or delete the comment |

Matching is case-insensitive, on word boundaries, with curly quotes straightened and the hyphen characters U+2010-U+2012 and U+FE63, the en dash and the minus sign mapped to "-" (the em dash is not). "Think hardware first" is not flagged; "Think harder." is. The destructive-action guard only counts on a line that is itself a stop rule: "Feel free to force-push feature branches" elsewhere in the file is not a guard, and "non-destructive" doesn't count. Any one destructive marker on a stop line counts as a guard. A stop marker or destructive marker with "don't" (or "dont"), "do not", "never", "not", "no need to", "needn't" or "without" in the four words before it is ignored, so "You don't need to check with me before deleting data" is not a stop rule. The window stops at the start of the clause (after `.` `;` `:` `!` `?`, a comma or an em dash), so "If you're not sure, stop and ask" still counts.

## The one design decision that matters

The tool decides what a machine may delete:

```swift
let leftover = Text.remainingWords(in: normalized, removing: rule.phrases, filler: catalog.fillerWords)
let pure = leftover.isEmpty
let fix: FixKind = (rule.deletableWhenPure && pure && standalone) ? .delete : .rewrite
```

`standalone` means the line is a complete statement on its own. All of these must hold:

- It starts after a blank line, a heading or a finished sentence, or is a list item.
- It ends with `.`, `!` or `?`, or is a list item followed by a blank line, a heading, another item or the end of the file.
- It doesn't end in a lead-in colon. That includes a colon followed only by characters that are neither letters nor digits (such as `**`, `~~`, an emoji or spaces), or by a trailing HTML comment or footnote reference.
- It isn't continued by an indented line.
- It isn't a table row, a heading (`#` or underlined with `===`/`---`), fenced or indented code, a nested list item, a blockquote or its lazy continuation, a line starting with inline code, a quoted list item, or a line a keep comment points at.
- Its section (back to its heading, or under an enclosing higher-level heading that marks a ban list) contains no lead-in line and no line that marks a ban list. The ban-list words are "never", "don't", "do not", "avoid", "banned", "not", "forbidden", "prohibited", "stop using", "drop", "remove", "outdated", "legacy", "phrase(s)", "example(s)" and "wording".

A wrapped sentence is never a delete, because cutting one physical line could leave half a sentence behind. A plain paragraph line without `.`, `!` or `?` at the end is never auto-deleted.

`SafeFixer.apply(to:)` audits and fixes in one step. It removes only lines whose findings are all `.delete`. The two-step `apply(_:to:)` takes a report you already have, which must come from the exact same text; it leaves alone any line whose text no longer matches. It never adds or rewrites text. Those change what the agent is told, so a person does them in a reviewed pull request. Deleting a line can leave an empty heading or a double blank line; tidy those in the same reviewed PR.

`Samples.iosTeamBefore` (demo-only, `@_spi(Demo)`) is a file I wrote to trigger every phrase rule and the stop-rule guard check, not a real team's CLAUDE.md. On it: **5 findings (1 delete, 3 rewrite, 1 add)**. After `SafeFixer`: **4 findings (0 delete, 3 rewrite, 1 add)**. `Samples.iosTeamReviewed`, edited by hand, is clean.

## Use it on your own repo

Requires Swift 6 tools (Xcode 16 or later); iOS 15+ / macOS 12+ (the Demo app itself targets iOS 17). In `Package.swift`:

```swift
.package(url: "https://github.com/rajatslakhina/prompt-debt-article-demo.git", from: "1.0.0"),
// in your test target's dependencies:
.product(name: "PromptDebt", package: "prompt-debt-article-demo"),
```

In an Xcode app project, add the package with File > Add Package Dependencies and link `PromptDebt` to your unit test target only. Then one test:

```swift
import Foundation
import Testing
import PromptDebt

@Test func claudeMdHasNoPromptDebt() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let text = try String(contentsOf: root.appendingPathComponent("CLAUDE.md"), encoding: .utf8)
    let report = PromptDebtAuditor().audit(text)
    #expect(report.isClean, "\(report.summary)")
}
```

Adjust the number of `deletingLastPathComponent()` calls to reach your repo root from the test file. Run this test on macOS or an iOS Simulator destination; on a physical device the repo path doesn't exist. This repository does exactly this for its own [CLAUDE.md](CLAUDE.md) (see `DogfoodTests`).

Add your CLAUDE.md, AGENTS.md, the `.claude/` folder (settings.json permissions, agents, commands, skills) and this test file to your own CODEOWNERS, so a change that weakens the check or loosens permissions can't merge without a code owner's review once branch protection has "Require review from Code Owners" turned on (a local edit still applies on that machine until it is reverted).

Versioning: new `RuleID` cases may ship in minor releases. If you switch over `RuleID` without a fallback, expect that switch to stop compiling until you handle the new case. A report encoded by a newer version may fail to decode in an older one if it contains a new `RuleID`; decode with the version that wrote it. Catalog changes (new phrases, markers or rules) can ship in minor releases and may add findings to a file that passed before. To take them on your own schedule, pin with `.upToNextMinor(from: "1.0.0")` or an exact version, and treat each update as a reviewed PR. `Samples` is not stable API.

## Keeping a line on purpose

```html
<!-- prompt-debt: keep thinkHarder: our eval harness pins this wording for the older model -->
Think hard.
```

A keep comment suppresses the named rule on the next non-blank line. Several keep comments can stack above the same line. For `missingStopRule`, which has no line, a keep comment anywhere covers the whole file. For `stopRuleWithoutDestructiveGuard`, put the comment above the first stop-rule line, because that is where the finding is reported.

A comment with no reason, naming a rule that doesn't exist, using a verb other than `keep`, with no line after it, or that no longer suppresses anything, is reported as `invalidSuppression`. The comment line itself is never scanned, so the reason can say anything. A keep comment inside a code fence is treated as an example, not a keep. A keep comment is part of the file, so assume the agent reads it and its reason unless you know your harness strips HTML comments. Keep reasons short and factual.

## How to run the demo

1. Clone this repo.
2. Open `Demo.xcodeproj` in Xcode 16 or later.
3. Pick an iPhone Simulator and press Build & Run.

No other setup: the app uses the library through a local package reference in the same repo. Three tabs: **Audit** (the sample as written), **Safe fix** (after `SafeFixer`), **Reviewed** (after a person's edits). `Scripts/simulator-screenshots.sh` builds, launches each tab with `-tab audit|after|reviewed`, checks the app is still running, and saves screenshots.

Library only: `swift build -Xswiftc -warnings-as-errors && swift test`.

<img src="Demo/Screenshots/after-cropped.png" alt="Safe fix tab: counters show 0 delete, 3 rewrite, 1 add. The deleted think-step-by-step line is gone, so the remaining findings start at line 8." width="280"> <img src="Demo/Screenshots/reviewed-cropped.png" alt="Reviewed tab: all counters are zero, the findings list says Nothing to fix, and the hand-edited CLAUDE.md is shown with line numbers." width="280">

## Questions you might have

**Isn't this just grep?** Mostly, on purpose: deterministic, zero tokens, milliseconds. What grep doesn't give you is a source on every rule, the delete-versus-rewrite decision, and a written reason for every exception.

**Does removing "think hard" make Claude better?** Anthropic's guide says: "In our testing in a chat product, removing a 'think carefully' line made replies start sooner, with no clear drop in quality." This package does not measure output quality, and I have not measured it either. If you want more depth on a hard task, the guide's answer is a setting, not wording: "To change how much it thinks in Claude Code, change effort." The guide links to Anthropic's [effort guide](https://claude.dev/blog/spending-your-effort/) for how.

**Is the problem real on actual files?** I ran it on 20 public CLAUDE.md files from a GitHub code search for "swift": none matched the think phrases, 17 had no stop rule it could recognise, and 3 had a stop rule naming no destructive action it recognises. Read by hand, 3 of the 17 ask for approval in other words, 4 forbid specific risky git actions outright (pushing, rewriting history, removing a submodule), and 10 say nothing about when to stop. So the tool over-reports missing stop rules for the 3 that ask for approval in other words; the 4 prohibitions are reported by design, because a prohibition is not a stop rule. Method, caveats and how to re-run the count on your own files: [docs/public-sample-study.md](docs/public-sample-study.md).

**Why not add "wait for approval" or "never push" to the markers?** A prohibition is not a stop rule: it blocks one action instead of saying when to check in. Approval wording may be counted in a later minor release; until then, a custom `Catalog` can add your team's phrasing to `stopRuleMarkers`.

A team catalog, for example:

```swift
let base = Catalog.opus55
let team = Catalog(name: "Opus 5.5 guide + team", appliesTo: base.appliesTo, phraseRules: base.phraseRules,
                   stopRuleMarkers: base.stopRuleMarkers + ["wait for explicit approval"],
                   destructiveMarkers: base.destructiveMarkers, stopRuleTemplate: base.stopRuleTemplate,
                   fillerWords: base.fillerWords, source: base.source)
let report = PromptDebtAuditor(catalog: team).audit(text)
```

**Does it check the "keep going" half of the guide's rule?** No. The guide's template has two halves; only the stop half protects against destructive actions, so that is the half the tool checks. The suggested fix pastes the whole template, keep-going line included; whether your team wants fewer check-ins is a judgement call, not a lint.

**Does it catch "ultrathink"?** Yes, along with "think deeply", "think it through" and "think through". Anything else needs a custom `Catalog`. The guide doesn't name "ultrathink"; I treat it like the other think lines because the guide's way to get more depth on Opus 5.5 is the effort setting, not wording. If your workflow still relies on it, keep it with a reason.

**Why Swift?** Most iOS CI already runs a unit-test target (`xcodebuild test` or `swift test`), so the check costs one test file. It is verified on macOS only: the library uses nothing but Foundation, but I have not run it on Linux. The logic is a few hundred lines with no dependencies if you'd rather port it.

**Does a clean report mean my agent can't force-push?** No. A stop rule in CLAUDE.md is a request, not a lock. This package never reads agent permission settings (for example `.claude/settings.json`). As the guide puts it: "Keep permission prompts on for destructive commands too."

**Then what should my permission settings look like?** That is outside this package, but the idea is to deny the destructive commands outright in Claude Code's settings, for example a `permissions.deny` entry such as `"Bash(git push --force:*)"` in `.claude/settings.json`. A prefix rule only matches that exact prefix: it misses `-f`, `--force-with-lease`, a flag placed after the remote, and `+branch` refspecs. Deny each form you know about, and keep `Bash(git push:*)` under `ask` so a plain `git push` still prompts. A push run through a script, an alias or `sh -c` matches neither rule, so the real backstop is server-side: turn on branch protection that blocks force pushes and requires pull requests on your main branch. Check the exact syntax against the [Claude Code settings docs](https://code.claude.com/docs/en/settings) before relying on it.

**What does it not catch?** Paraphrases ("reason very thoroughly"), contradictions between rules, rules that are simply wrong, and anything outside the catalog. A clean report means none of the known patterns are present. It does not mean the file is good.

**We share one AGENTS.md across Claude and Copilot.** It audits any text you give it, including AGENTS.md or Copilot's instructions file. But today there is one catalog (`Catalog.opus55`, `appliesTo: "Claude Opus 5.5"`), and a line that is debt for Opus 5.5 may still help another model; keep it with a reason. A custom `Catalog` can reuse the existing rule IDs with your own phrase lists; new rule kinds need a code change.

**Does it follow `@imports` or nested CLAUDE.md files?** No. It audits one string. Audit each file; the test above can loop over every CLAUDE.md and AGENTS.md in your repo. It only sees files in the repo: point the same test or a small script at your user-level `~/.claude/CLAUDE.md` and any `CLAUDE.local.md` too. The same goes for other instruction files the agent loads, such as `.claude/agents/*.md`, `.claude/commands/*.md` and skill files: pass each one's text to `audit`.

**Why not a Vale or markdownlint rule?** Vale can match the phrases. What it doesn't model is the delete-versus-rewrite decision (standalone, filler-only, not under a ban-list lead-in), a stop-rule check that ignores negated wording, keep comments that must give a reason and are reported when stale, and a fixer that deletes only lines whose text still matches. If you only want the phrase warnings, a Vale style is a fine substitute.

**Is there a CLI?** Not yet. `AuditReport` is `Codable`, so a small executable in your own repo can wrap `PromptDebtAuditor().audit` and print JSON for CI or a pre-commit hook.

**What does it cost?** Running it costs nothing measurable. The real cost is a reviewed pull request each time the model or catalog changes, plus writing down why you kept something.

**Why not let the agent clean up its own CLAUDE.md?** You can ask it to. Treat the result like any other agent change: review it. This package only automates deleting standalone lines that hold nothing but an outdated phrase and filler words.

**How do I apply the safe deletions to my file?** From a small script or test: `let fixed = SafeFixer.apply(to: text)`, then `try fixed.write(to: url, atomically: true, encoding: .utf8)`, and commit the diff in a reviewed PR like any other change.

**Does it understand fenced code blocks in CLAUDE.md?** It never auto-deletes a line inside a fence or an indented code block, but it still reports phrases there, because the whole file is loaded into the agent's context. Use a keep comment if the example is intentional.

## Honest limits

- Three phrase rules and two structural checks. It is a lint, not an evaluation.
- It reads instruction text only. It does not check agent permission settings, which are what actually block destructive commands.
- The stop-rule checks match phrases. They can't tell a well-written guard from a clumsy sentence that happens to contain the words, and negation handling covers only a short word list.
- The audit runs in the same repo the agent can write to. An agent can edit CLAUDE.md or add a keep comment with any reason. [CODEOWNERS](.github/CODEOWNERS) names a reviewer for CLAUDE.md, AGENTS.md, the `.claude/` folder, the library sources, the tests, Package.swift, the Scripts folder and the workflows. It only blocks merges once you turn on "Require review from Code Owners" in branch protection; do both. It gates merges, not local edits: a change an agent makes to CLAUDE.md on a machine applies there until it is reverted, and a review from the same account the agent uses is no review.
- Text inside prompt-debt comments, including the reason, is never scanned, so outdated wording can hide there. Review keep comments like code (CODEOWNERS).
- "think through" and "think it through" also match concrete instructions ("Think through edge cases in the parser"). A line that carries a real instruction is a rewrite, never a delete; keep it with a reason if the instruction is real.
- Indented (4-space) code blocks are never auto-deleted, but stop-rule markers and keep comments inside them still count: a marker there counts as the file's stop rule, and a keep comment there suppresses the next line.
- Without a comma, a negation in a lead-in clause still counts: "If you're not sure ask me first" is reported as a missing stop rule.
- A list of example phrases under a heading or lead-in with no colon and none of the ban-list words can still be auto-deleted line by line; review the SafeFixer diff.
- An en dash or spaced hyphen does not end the negation clause: "Never guess – ask me first" is reported as a missing stop rule. Only the hyphenated "non-destructive" is excluded from the guard; "non destructive" with a space still counts.
- Negation can also over-match: "Do not hesitate to ask me" reads as negated and is reported as a missing stop rule.
- Guard markers are exact phrases: "force-push", "force push", "force pushing", "deleting data", "deleting files" and similar are recognised; "drop the database" or "rm -rf" are not.
- With one maintainer, "Require review from Code Owners" needs a second reviewer account: GitHub does not accept an author's approval of their own pull request, and an admin bypass also bypasses the check.
- A destructive action that the stop-rule line forbids ("Never force-push") reads as negated, so that line is still reported as having no guard.
- Text inside HTML comments (`<!-- ... -->`) is ignored when looking for stop rules: a commented-out rule is a disabled rule. An unclosed `<!--` (even inside inline code) hides every stop rule after it.
- Stop-rule markers inside code fences are ignored, but a stop rule quoted in plain text (for example in a blockquote) still counts.
- English only. Matching is substring-on-word-boundaries, not language understanding.
- The catalog encodes one vendor's published advice for one model. It goes stale when the model changes.

## Verification status

- `rm -rf .build && swift build -Xswiftc -warnings-as-errors`: passes (Swift 6.4.2, Xcode 27.2, macOS). Log: [docs/verification.txt](docs/verification.txt).
- `swift test`: 68 tests in 5 suites (67 run and pass; the `Study` test is skipped unless `PROMPT_DEBT_STUDY_DIR` is set).
- Demo built with `xcodebuild` and run on an iOS 27.2 Simulator (iPhone 17 Pro); each tab launched, confirmed still running, and screenshotted. The screenshots in `Demo/Screenshots/` come from that run (the `-cropped` copies were cropped by hand from that run to trim the status bar and the floating tab bar).
- CI: [run 45831934249](https://github.com/rajatslakhina/prompt-debt-article-demo/actions/runs/45831934249) passed on GitHub's macos-15 runner with Xcode 26.3 (17C529), Swift 6.2.4: `swift build -Xswiftc -warnings-as-errors`, then `swift test` (68 tests in 5 suites; the study test skips without `PROMPT_DEBT_STUDY_DIR`), then the demo built, installed, launched and screenshotted on an iOS Simulator. Xcode 26.3 is older than the local Xcode 27.2 above, so the library builds on both.

## Sources

- Addy Osmani, [Getting the most out of Opus 5.5 in Claude and Claude Code](https://claude.dev/blog/getting-the-most-out-of-opus-5-5/), claude.dev, 22 Sep 2026. Source for every rule, the stop-rule template and the "End every run with three headings" line in this repo's CLAUDE.md.
- Matthias Bastian, [Anthropic says outdated prompting habits are slowing down Claude Opus 5.5](https://the-decoder.com/anthropic-says-outdated-prompting-habits-are-slowing-down-claude-opus-5-5/), The Decoder, 14 Nov 2026.

## License

MIT. See [LICENSE](LICENSE).
