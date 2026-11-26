# CLAUDE.md: prompt-debt-article-demo

This file is audited by the test suite (`DogfoodTests`), so it has to pass its own linter.

## Build
- Library code lives in `Sources/PromptDebt`. Keep it free of UIKit and SwiftUI so it builds without an iOS SDK.
- Done means: `swift build -Xswiftc -warnings-as-errors` and `swift test` both pass, and `Demo.xcodeproj` builds for the iOS Simulator.

## Rules for the catalog
- Every phrase rule cites the published guidance it comes from. No rule without a source.
- New rules are a rewrite or add by default. Only a rule whose matched line can be deleted with no loss may be `deletableWhenPure`.

## Working style
- When a step doesn't need my input, keep going. Put status notes in the same message as your next action.
- Stop and ask only when you can't continue without me, or before anything destructive: deleting data, force-pushing, or changing anything outside this repository.
- End every run with three headings: Blocked on me, Changed, Found.
