import Foundation
import LYRAKit
import Observation
import SwiftUI

// The private Intelligence workspace (You → Intelligence). Opens only after Face ID. Research only: LYRA never
// places trades, moves money or activates paid services. Every source is named; nothing is estimated.
//
// Cost: the sources used today are free (Stooq delayed quotes, no key). Target budget for paid APIs added later:
// about US$5/month, only after the owner approves each one.

struct Watch: Codable, Identifiable, Equatable { var id: String { symbol }; var symbol: String; var note = "" }
struct Quote: Equatable { var symbol: String; var date: String; var close: Double; var open: Double
    var change: Double { open == 0 ? 0 : (close - open) / open * 100 }
}
struct JobSearch: Codable, Identifiable, Equatable { var id = UUID(); var title: String; var location: String }

@MainActor @Observable
final class IntelligenceStore {
    static let shared = IntelligenceStore()
    private(set) var watchlist: [Watch] = []
    private(set) var searches: [JobSearch] = []
    private(set) var quotes: [String: Quote] = [:]
    private(set) var quoteError: String?
    private struct File: Codable { var watchlist: [Watch]; var searches: [JobSearch] }
    private var url: URL { URL.applicationSupportDirectory.appending(path: "LYRA/intelligence.json") }

    private init() {
        if let d = try? Data(contentsOf: url), let f = try? JSONDecoder().decode(File.self, from: d) { watchlist = f.watchlist; searches = f.searches }
    }
    func add(symbol: String) {
        let s = symbol.uppercased().filter { $0.isLetter || $0.isNumber || $0 == "." }
        guard !s.isEmpty, !watchlist.contains(where: { $0.symbol == s }) else { return }
        watchlist.append(Watch(symbol: s)); save()
    }
    func remove(_ w: Watch) { watchlist.removeAll { $0 == w }; quotes[w.symbol] = nil; save() }
    func add(_ j: JobSearch) { searches.append(j); save() }
    func remove(_ j: JobSearch) { searches.removeAll { $0.id == j.id }; save() }

    /// Delayed end-of-day/intraday quotes from Stooq (free, no account). Only the ticker symbols are sent.
    func refreshQuotes() async {
        quoteError = nil
        for w in watchlist {
            let sym = w.symbol.contains(".") ? w.symbol.lowercased() : w.symbol.lowercased() + ".us"
            guard let u = URL(string: "https://stooq.com/q/l/?s=\(sym)&f=sd2t2ohlcv&h&e=csv") else { continue }
            do {
                var r = URLRequest(url: u); r.timeoutInterval = 12
                let (d, _) = try await URLSession(configuration: .ephemeral).data(for: r)
                let lines = String(decoding: d, as: UTF8.self).split(whereSeparator: \.isNewline)
                guard lines.count > 1 else { continue }
                let f = lines[1].split(separator: ",").map(String.init)
                guard f.count >= 7, let open = Double(f[3]), let close = Double(f[6]) else { quoteError = "No quote for \(w.symbol)."; continue }
                quotes[w.symbol] = Quote(symbol: w.symbol, date: f[1], close: close, open: open)
            } catch { quoteError = "Quotes couldn't be loaded. Check the connection." }
        }
    }
    private func save() {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let d = try? JSONEncoder().encode(File(watchlist: watchlist, searches: searches)) else { return }
        #if os(iOS)
        try? d.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try? d.write(to: url, options: .atomic)
        #endif
    }
}

struct IntelligenceView: View {
    @State private var unlocked = false
    @State private var failure: String?
    @State private var store = IntelligenceStore.shared
    @State private var newSymbol = ""
    @State private var newJob = JobSearch(title: "", location: "Toronto")
    @Environment(\.openURL) private var openURL

    var body: some View {
        StonePage(back: true) {
            StoneTitle(text: "Intelligence", subtitle: "Private workspace")
            if !unlocked {
                Text("Research, automations and job search, kept on this iPhone. Opens with \(DeviceAuth.biometryName).").font(.callout).foregroundStyle(Theme.muted)
                StonePrimaryButton(title: "Unlock", symbol: "faceid") { Task { await unlock() } }
                if let failure { Text(failure).font(.callout).foregroundStyle(Theme.urgent) }
            } else {
                StoneSection(text: "Investment research")
                Text("Research only. LYRA never places trades or moves money. Quotes are delayed (Stooq).").font(.caption).foregroundStyle(Theme.muted)
                StoneCard {
                    ForEach(store.watchlist) { w in
                        HStack {
                            Text(w.symbol).font(.system(size: 16, weight: .medium))
                            Spacer()
                            if let q = store.quotes[w.symbol] {
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(q.close.formatted(.number.precision(.fractionLength(2)))).font(.system(size: 16))
                                    Text("\(q.change >= 0 ? "+" : "")\(q.change.formatted(.number.precision(.fractionLength(2))))% · \(q.date)")
                                        .font(.system(size: 12)).foregroundStyle(q.change >= 0 ? Theme.accent : Theme.urgent)
                                }
                            }
                            Button { store.remove(w) } label: { Image(systemName: "minus.circle") }.foregroundStyle(Theme.ink.opacity(0.5)).padding(.leading, 8)
                                .accessibilityLabel("Remove \(w.symbol)")
                        }
                        .foregroundStyle(Theme.ink).padding(.horizontal, 14).padding(.vertical, 10)
                        StoneDivider()
                    }
                    HStack {
                        TextField("Add a US ticker, e.g. AAPL", text: $newSymbol).onSubmit(addSymbol)
                        Button("Add", action: addSymbol).disabled(newSymbol.isEmpty)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12)
                }
                if let e = store.quoteError { Text(e).font(.caption).foregroundStyle(Theme.urgent) }
                StoneSection(text: "Job search")
                StoneCard {
                    NavigationLink { SentinelView() } label: { StoneRow(symbol: "envelope.badge", title: "Career updates from Mail") }.buttonStyle(.plain)
                    ForEach(store.searches) { j in
                        StoneDivider()
                        HStack {
                            Button { open(j) } label: { StoneRow(symbol: "magnifyingglass", title: j.title, subtitle: j.location) }.buttonStyle(.plain)
                            Button { store.remove(j) } label: { Image(systemName: "minus.circle") }.foregroundStyle(Theme.ink.opacity(0.5)).padding(.trailing, 14)
                        }
                    }
                    StoneDivider()
                    HStack {
                        TextField("Role (e.g. software co-op)", text: $newJob.title)
                        TextField("City", text: $newJob.location).frame(width: 100)
                        Button("Save") { store.add(newJob); newJob = JobSearch(title: "", location: newJob.location) }.disabled(newJob.title.isEmpty)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12)
                }
                Text("Saved searches open Job Bank (Government of Canada) with your terms. Automatic job alerts need a paid or keyed API and aren't on yet.")
                    .font(.caption).foregroundStyle(Theme.muted)
                StoneSection(text: "Web automation")
                StoneCard {
                    NavigationLink { AutomationsPage() } label: { StoneRow(symbol: "square.3.layers.3d", title: "Automations", subtitle: "Shortcuts and scheduled routines") }.buttonStyle(.plain)
                }
                Text("Cost this month: $0. Paid sources are added only with your approval (target about US$5/month).").font(.caption).foregroundStyle(Theme.muted)
            }
        }
        .task(id: unlocked) { if unlocked { await store.refreshQuotes() } }
    }

    private func unlock() async {
        switch await DeviceAuth.confirm("Open your Intelligence workspace") {
        case .allowed: unlocked = true
        case .cancelled: failure = nil
        case .unavailable(let m): failure = m
        }
    }
    private func addSymbol() { store.add(symbol: newSymbol); newSymbol = ""; Task { await store.refreshQuotes() } }
    private func open(_ j: JobSearch) {
        var c = URLComponents(string: "https://www.jobbank.gc.ca/jobsearch/jobsearch")!
        c.queryItems = [URLQueryItem(name: "searchstring", value: j.title), URLQueryItem(name: "locationstring", value: j.location)]
        if let u = c.url { openURL(u) }
    }
}

/// Automations inside the workspace (the existing page, which needs the call model from the environment).
private struct AutomationsPage: View {
    @Environment(CallModel.self) private var call
    var body: some View { AutomationsView(call: call) }
}
