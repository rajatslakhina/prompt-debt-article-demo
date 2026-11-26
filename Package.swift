// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PromptDebt",
    platforms: [.iOS(.v15), .macOS(.v12)],
    products: [
        .library(name: "PromptDebt", targets: ["PromptDebt"])
    ],
    targets: [
        .target(name: "PromptDebt"),
        .testTarget(name: "PromptDebtTests", dependencies: ["PromptDebt"])
    ]
)
