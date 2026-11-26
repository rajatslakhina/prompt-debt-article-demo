@_spi(Demo) import PromptDebt
import SwiftUI

@main
struct DemoApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

/// Launch with `-tab audit`, `-tab after` or `-tab reviewed` to open a specific tab.
struct RootView: View {
    enum Tab: String, CaseIterable {
        case audit, after, reviewed
    }

    @State private var tab: Tab = Tab(rawValue: UserDefaults.standard.string(forKey: "tab") ?? "") ?? .audit

    private let auditor = PromptDebtAuditor()

    var body: some View {
        let before = Samples.iosTeamBefore
        let fixed = SafeFixer.apply(to: before, auditor: auditor)
        TabView(selection: $tab) {
            AuditScreen(
                title: "Audit",
                caption: "The sample CLAUDE.md as written",
                text: before,
                report: auditor.audit(before)
            )
            .tabItem { Label("Audit", systemImage: "doc.text.magnifyingglass") }
            .tag(Tab.audit)

            AuditScreen(
                title: "After safe fix",
                caption: "SafeFixer deleted pure scaffolding only. The rest needs a person.",
                text: fixed,
                report: auditor.audit(fixed)
            )
            .tabItem { Label("Safe fix", systemImage: "scissors") }
            .tag(Tab.after)

            AuditScreen(
                title: "Reviewed",
                caption: "After a person made the rewrite and add fixes",
                text: Samples.iosTeamReviewed,
                report: auditor.audit(Samples.iosTeamReviewed)
            )
            .tabItem { Label("Reviewed", systemImage: "checkmark.seal") }
            .tag(Tab.reviewed)
        }
    }
}

struct AuditScreen: View {
    let title: String
    let caption: String
    let text: String
    let report: AuditReport

    var body: some View {
        NavigationStack {
            List {
                Section {
                    SummaryRow(report: report)
                }
                Section("Findings") {
                    if report.findings.isEmpty {
                        Label("Nothing to fix", systemImage: "checkmark.circle")
                            .foregroundStyle(.green)
                    }
                    ForEach(Array(report.findings.enumerated()), id: \.offset) { _, finding in
                        FindingRow(finding: finding)
                    }
                }
                Section(caption) {
                    DocumentView(text: text, report: report)
                }
            }
            .navigationTitle(title)
        }
    }
}

struct SummaryRow: View {
    let report: AuditReport

    var body: some View {
        HStack(spacing: 10) {
            ForEach(FixKind.allCases, id: \.self) { kind in
                VStack(spacing: 2) {
                    Text("\(report.count(kind))")
                        .font(.title2.weight(.semibold).monospacedDigit())
                    Text(kind.rawValue)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(kind.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(report.summary)
    }
}

struct FindingRow: View {
    let finding: Finding

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(finding.fix.rawValue.uppercased())
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(finding.fix.color.opacity(0.18), in: Capsule())
                    .foregroundStyle(finding.fix.color)
                Text(finding.line.map { "Line \($0)" } ?? "Whole file")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                Text(finding.rule.rawValue)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
            if !finding.text.isEmpty {
                Text(finding.text)
                    .font(.footnote.monospaced())
            }
            Text(finding.suggestion)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

struct DocumentView: View {
    let text: String
    let report: AuditReport

    var body: some View {
        let flagged = Dictionary(
            report.findings.compactMap { f in f.line.map { ($0, f.fix) } },
            uniquingKeysWith: { first, _ in first }
        )
        let lines = text.components(separatedBy: "\n")
        VStack(alignment: .leading, spacing: 1) {
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(index + 1)")
                        .frame(width: 22, alignment: .trailing)
                        .foregroundStyle(.tertiary)
                    Text(line.isEmpty ? " " : line)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.caption2.monospaced())
                .padding(.vertical, 1)
                .background(flagged[index + 1].map { $0.color.opacity(0.15) } ?? Color.clear)
            }
        }
    }
}

extension FixKind {
    var color: Color {
        switch self {
        case .delete: .red
        case .rewrite: .orange
        case .add: .blue
        }
    }
}
