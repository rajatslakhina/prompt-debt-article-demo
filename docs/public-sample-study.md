# PromptDebt on 20 public CLAUDE.md files

Run on 2026-11-26 with this repo's `PromptDebtAuditor` (default `Catalog.opus55`).

## Method

1. `gh search code "swift" --filename CLAUDE.md --limit 30` (GitHub code search; results are whatever GitHub ranked first that day).
2. Kept the first file per repository whose path ends in `CLAUDE.md`, up to 20 files (2,924 lines in total), fetched with `gh api` as raw text.
3. Audited each file with `PromptDebtAuditor().audit(_:)` and counted files per rule. To re-run the same count on any folder of UTF-8 text files (subfolders are skipped): `PROMPT_DEBT_STUDY_DIR=/path/to/files swift test --filter Study` (see `Tests/PromptDebtTests/StudyTests.swift`). GitHub search ranking changes, so the same query on another day may return different files.

Repository names are left out on purpose: the point is the pattern, not any one project.

## Result

| | Files |
|---|---|
| Any `thinkHarder` (including ultrathink and the other variants), `reasoningInReply` or `vagueDesignBan` finding | 0 |
| `missingStopRule` (no stop rule the tool recognises) | 17 |
| `stopRuleWithoutDestructiveGuard` | 3 |
| Clean | 0 |

## Caveats

- 20 files from one search query is a small, biased sample, not a survey.
- I read all 17 `missingStopRule` files by hand. 3 ask for approval in wording outside the marker list ("WAIT for explicit approval", "always ask: ..."). 4 instead forbid specific risky git actions outright (pushing, rewriting history, removing a submodule; for example "never push, force-push, amend, or rewrite history automatically"), which is arguably stronger than a stop rule for those actions and which the tool doesn't count. By the tool's own definition those 4 are reported correctly (a prohibition is not a stop rule); the 3 approval-wording files are genuine over-reports. 10 say nothing about when the agent should stop.
- I read the 3 `stopRuleWithoutDestructiveGuard` files by hand too. Their stop rules cover design decisions, missing specs and breaking changes; none mentions deleting data, force-pushing or changes outside the repo, so none is a forbidden-but-negated case. The marker list doesn't include phrases like "rm -rf", "git reset --hard" or "breaking change".
- Some files express check-ins in wording outside the marker list. A first pass with the narrower v0 list ("stop and ask", "ask me before", "check with me") reported 18 missing stop rules; widening it to include "ask me", "ask first", "ask before" and "ask the user" brought that to 17, with negated uses ignored.
