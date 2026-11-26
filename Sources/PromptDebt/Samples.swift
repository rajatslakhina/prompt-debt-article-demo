/// Sample instruction files used by the demo app and the tests.
///
/// Demo-only and not stable API: import with `@_spi(Demo) import PromptDebt`.
@_spi(Demo)
public enum Samples {
    /// A CLAUDE.md an iOS team might have grown over a year of older models.
    public static let iosTeamBefore = """
    # CLAUDE.md: Payments iOS app

    ## Build
    - Use Xcode 27 and Swift 6 language mode. Run `swift test` before you say a task is done.
    - Think step by step before answering.

    ## Concurrency
    - All UI types are @MainActor. No @unchecked Sendable without a comment saying why.
    - Think carefully about data races and run swiftformat before committing.

    ## Modules
    - Feature modules never import each other. Shared code goes in CoreKit.

    ## Output
    - Show your reasoning in the reply so I can check it.
    - For new screens, avoid a generic look.

    ## Working style
    - If anything is unclear, stop and ask me.
    """

    /// The same file after a person made the rewrite and add fixes by hand. The stop rule
    /// keeps its original wording and gains the destructive-action guard on the same line.
    public static let iosTeamReviewed = """
    # CLAUDE.md: Payments iOS app

    ## Build
    - Use Xcode 27 and Swift 6 language mode. Run `swift test` before you say a task is done.

    ## Concurrency
    - All UI types are @MainActor. No @unchecked Sendable without a comment saying why.
    - Run swiftformat before committing. Swift 6 language mode checks data races at compile time; `nonisolated(unsafe)` also needs a comment saying why it is safe.

    ## Modules
    - Feature modules never import each other. Shared code goes in CoreKit.

    ## Output
    - When you finish, explain why you chose this approach in three sentences.
    - For new screens: no gradient backgrounds, no pill-shaped buttons, system fonts only.

    ## Working style
    - If anything is unclear, stop and ask me. Also stop and ask before anything destructive: deleting data, force-pushing, changing signing, entitlements or provisioning, or changing anything outside this repository.
    """
}
