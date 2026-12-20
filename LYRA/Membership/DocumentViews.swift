import SwiftUI

/// Renders LYRA's bundled Markdown documents (legal drafts, help articles): headings, paragraphs, lists, tables and
/// inline emphasis. The same files are linked from the GitHub repository, so there is one copy of each text.
struct MarkdownDocView: View {
    let name: String

    private enum Block: Hashable { case h1(String), h2(String), para(String), bullet(String), number(Int, String), quote(String), table([[String]]) }

    private var blocks: [Block] {
        guard let url = Bundle.main.url(forResource: name, withExtension: "md"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [.para("This document isn't available.")] }
        var out: [Block] = [], table: [[String]] = [], n = 0
        func flushTable() { if !table.isEmpty { out.append(.table(table)); table = [] } }
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("|") {
                let cells = line.split(separator: "|", omittingEmptySubsequences: false).dropFirst().dropLast().map { $0.trimmingCharacters(in: .whitespaces) }
                if !cells.allSatisfy({ $0.allSatisfy { $0 == "-" || $0 == ":" } }) { table.append(cells) }
                continue
            }
            flushTable()
            if line.isEmpty { continue }
            if line.hasPrefix("# ") { out.append(.h1(String(line.dropFirst(2)))) }
            else if line.hasPrefix("## ") { out.append(.h2(String(line.dropFirst(3)))) }
            else if line.hasPrefix("- ") { out.append(.bullet(String(line.dropFirst(2)))) }
            else if line.hasPrefix("> ") { out.append(.quote(String(line.dropFirst(2)))) }
            else if let dot = line.firstIndex(of: "."), let k = Int(line[..<dot]), line[line.index(after: dot)...].hasPrefix(" ") {
                n = k; out.append(.number(n, String(line[line.index(dot, offsetBy: 2)...])))
            } else { out.append(.para(line)) }
        }
        flushTable()
        return out
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, b in view(b) }
            }
            .padding(20)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .textSelection(.enabled)
    }

    private func md(_ s: String) -> Text {
        Text((try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s))
    }

    @ViewBuilder private func view(_ b: Block) -> some View {
        switch b {
        case .h1(let s): Text(s).font(.system(.title, design: .serif).weight(.light)).padding(.bottom, 2)
        case .h2(let s): Text(s).font(.headline).padding(.top, 8)
        case .para(let s): md(s).font(.callout)
        case .quote(let s): md(s).font(.footnote).padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.amber.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
        case .bullet(let s): HStack(alignment: .firstTextBaseline, spacing: 8) { Text("•").foregroundStyle(CardPalette.bronze); md(s).font(.callout) }
        case .number(let k, let s): HStack(alignment: .firstTextBaseline, spacing: 8) { Text("\(k).").monospacedDigit().foregroundStyle(CardPalette.bronze); md(s).font(.callout) }
        case .table(let rows):
            // Small screens: each row becomes a card, with the header labels beside the values.
            let header = rows.first ?? []
            VStack(spacing: 8) {
                ForEach(Array(rows.dropFirst().enumerated()), id: \.offset) { _, row in
                    VStack(alignment: .leading, spacing: 4) {
                        md(row.first ?? "").font(.callout.weight(.semibold))
                        ForEach(Array(row.dropFirst().enumerated()), id: \.offset) { i, cell in
                            HStack(alignment: .firstTextBaseline) {
                                Text(header.indices.contains(i + 1) ? header[i + 1] : "").font(.caption).foregroundStyle(.secondary).frame(width: 90, alignment: .leading)
                                md(cell).font(.footnote)
                            }
                        }
                    }
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading).surface()
                }
            }
        }
    }
}

private struct DocLink: Identifiable { let id: String; let title: String; let symbol: String }

struct LegalCentreView: View {
    private let docs = [
        DocLink(id: "legal-privacy", title: "Privacy Policy", symbol: "hand.raised"),
        DocLink(id: "legal-terms", title: "Terms of Service", symbol: "doc.text"),
        DocLink(id: "legal-acceptable-use", title: "Acceptable Use", symbol: "checkmark.shield"),
        DocLink(id: "legal-ai", title: "AI Disclosure", symbol: "sparkles"),
        DocLink(id: "legal-telephone", title: "Telephone Calls and Consent", symbol: "phone"),
        DocLink(id: "legal-health", title: "Health and Nutrition Data", symbol: "heart.text.square"),
        DocLink(id: "legal-retention", title: "Data Retention and Deletion", symbol: "trash"),
        DocLink(id: "legal-third-party", title: "Third-party Services", symbol: "network"),
        DocLink(id: "legal-open-source", title: "Open-source Acknowledgements", symbol: "chevron.left.forwardslash.chevron.right"),
        DocLink(id: "legal-security", title: "Security and Vulnerability Reporting", symbol: "lock.shield"),
    ]
    var body: some View {
        List {
            Section { ForEach(docs) { d in row(d) } } footer: {
                Text("Drafts written to match how LYRA works. They have not been reviewed by a lawyer.")
            }
        }
        .scrollContentBackground(.hidden)
    }
    private func row(_ d: DocLink) -> some View {
        NavigationLink { MarkdownDocView(name: d.id).screenBackground().navigationTitle(d.title) } label: { Label(d.title, systemImage: d.symbol) }
    }
}

struct SupportCentreView: View {
    var start: String? = nil
    private let articles = [
        DocLink(id: "support-getting-started", title: "Getting Started", symbol: "flag"),
        DocLink(id: "support-faq", title: "Frequently Asked Questions", symbol: "questionmark.bubble"),
        DocLink(id: "support-calling", title: "Calling LYRA", symbol: "phone"),
        DocLink(id: "support-voice", title: "Voice Settings", symbol: "waveform"),
        DocLink(id: "support-membership", title: "Membership and Apple Wallet", symbol: "wallet.pass"),
        DocLink(id: "support-recovery", title: "Account Recovery", symbol: "arrow.counterclockwise"),
        DocLink(id: "support-privacy", title: "Privacy Controls", symbol: "hand.raised"),
        DocLink(id: "support-health", title: "System Health", symbol: "stethoscope"),
        DocLink(id: "support-troubleshooting", title: "Troubleshooting", symbol: "wrench.and.screwdriver"),
        DocLink(id: "support-release-notes", title: "Release Notes", symbol: "sparkle"),
    ]
    var body: some View {
        if let start { MarkdownDocView(name: start) } else {
            List {
                Section("Help") { ForEach(articles) { a in row(a) } }
                Section("Contact") {
                    row(DocLink(id: "support-report", title: "Report a Problem", symbol: "exclamationmark.bubble"))
                    Link(destination: URL(string: "https://github.com/YashGandhi07/LYRA/issues")!) { Label("Open GitHub Issues", systemImage: "arrow.up.right.square") }
                }
            }
            .scrollContentBackground(.hidden)
        }
    }
    private func row(_ d: DocLink) -> some View {
        NavigationLink { MarkdownDocView(name: d.id).screenBackground().navigationTitle(d.title) } label: { Label(d.title, systemImage: d.symbol) }
    }
}
