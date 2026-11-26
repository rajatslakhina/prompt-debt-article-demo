import Foundation
import Testing
import PromptDebt

/// Re-runs the per-rule count from docs/public-sample-study.md on any folder of instruction
/// files. Skipped unless PROMPT_DEBT_STUDY_DIR points at one, for example:
/// PROMPT_DEBT_STUDY_DIR=/tmp/study swift test --filter Study
@Suite("Study")
struct StudyTests {
    static let directory = ProcessInfo.processInfo.environment["PROMPT_DEBT_STUDY_DIR"]

    @Test("Print per-rule counts for every file in PROMPT_DEBT_STUDY_DIR", .enabled(if: directory != nil))
    func countDirectory() throws {
        let dir = try #require(Self.directory)
        let names = try FileManager.default.contentsOfDirectory(atPath: dir).filter { name in
            var isDirectory: ObjCBool = false
            let path = (dir as NSString).appendingPathComponent(name)
            return !name.hasPrefix(".") && FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && !isDirectory.boolValue
        }.sorted()
        var filesWith: [RuleID: Int] = [:]
        var clean = 0
        for name in names {
            let text = try String(contentsOfFile: (dir as NSString).appendingPathComponent(name), encoding: .utf8)
            let report = PromptDebtAuditor().audit(text)
            if report.isClean { clean += 1 }
            for rule in Set(report.findings.map(\.rule)) { filesWith[rule, default: 0] += 1 }
            print("STUDY", name, report.summary)
        }
        let byRule = RuleID.allCases.map { "\($0.rawValue)=\(filesWith[$0] ?? 0)" }.joined(separator: " ")
        print("STUDY TOTAL files=\(names.count) clean=\(clean) \(byRule)")
    }
}
