import AppIntents
import Foundation
import Observation
import SwiftUI

// Payment tracking from Apple Pay taps. iOS gives third-party apps no access to Apple Pay transactions
// (FinanceKit needs Apple's approval and the paid Developer Program), so LYRA uses the official route: the
// Shortcuts "Transaction" automation runs "Log Payment in LYRA" each time a Wallet card is tapped, passing the
// merchant, amount and card name that Wallet reports. LYRA records only that: no card numbers, never anything it
// guessed. History is encrypted on this iPhone (WalletVault) and never sent to the account server or the AI model.

struct Payment: Codable, Identifiable, Equatable, Hashable {
    var id = UUID()
    var date: Date
    var amount: Decimal
    var currency: String
    var merchant: String
    var card: String?
}

@MainActor @Observable
final class PaymentStore {
    static let shared = PaymentStore()
    private(set) var payments: [Payment] = []

    nonisolated private static var folder: URL { URL.applicationSupportDirectory.appending(path: "LYRA/payments") }
    nonisolated private static var file: URL { folder.appending(path: "history.sealed") }
    /// Payments that arrived while the iPhone was locked: written with "complete unless open" protection, which
    /// allows creating a file while locked but not reading it until the next unlock.
    nonisolated static var inbox: URL { folder.appending(path: "inbox") }

    private init() { load() }

    /// Records one payment from the automation. Works while locked; merged into the history on the next open.
    nonisolated static func receive(_ p: Payment) throws {
        try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(p)
        #if os(iOS)
        try data.write(to: inbox.appending(path: "\(p.id.uuidString).json"), options: [.atomic, .completeFileProtectionUnlessOpen])
        #else
        try data.write(to: inbox.appending(path: "\(p.id.uuidString).json"), options: .atomic)
        #endif
    }

    /// Reads the history and moves anything in the inbox into it (needs the iPhone unlocked).
    func load() {
        if let d = try? Data(contentsOf: Self.file), let open = WalletVault.open(d),
           let list = try? JSONDecoder().decode([Payment].self, from: open) { payments = list }
        let fm = FileManager.default
        let pending = (try? fm.contentsOfDirectory(at: Self.inbox, includingPropertiesForKeys: nil)) ?? []
        var moved: [URL] = []
        for u in pending where u.pathExtension == "json" {
            guard let d = try? Data(contentsOf: u), let p = try? JSONDecoder().decode(Payment.self, from: d) else { continue }
            if !payments.contains(where: { $0.id == p.id }) { payments.append(p) }
            moved.append(u)
        }
        payments.sort { $0.date > $1.date }
        if !moved.isEmpty, save() { moved.forEach { try? fm.removeItem(at: $0) } }
    }

    func delete(_ p: Payment) { payments.removeAll { $0.id == p.id }; save() }
    func deleteAll() { payments.removeAll(); save() }

    @discardableResult private func save() -> Bool {
        do {
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            let sealed = try WalletVault.seal(try JSONEncoder().encode(payments))
            #if os(iOS)
            try sealed.write(to: Self.file, options: [.atomic, .completeFileProtection])
            #else
            try sealed.write(to: Self.file, options: .atomic)
            #endif
            return true
        } catch { return false }
    }

    var cards: [String] { Array(Set(payments.compactMap(\.card))).sorted() }

    /// Totals per currency for the payments in `list` (amounts in different currencies are never added together).
    static func totals(_ list: [Payment]) -> [(String, Decimal)] {
        Dictionary(grouping: list, by: \.currency).map { ($0.key, $0.value.reduce(0) { $0 + $1.amount }) }.sorted { $0.0 < $1.0 }
    }
    func thisMonth(card: String? = nil) -> [Payment] {
        payments.filter { Calendar.current.isDate($0.date, equalTo: Date(), toGranularity: .month) && (card == nil || $0.card == card) }
    }
}

func money(_ amount: Decimal, _ currency: String) -> String { amount.formatted(.currency(code: currency)) }

// MARK: - Shortcuts action

/// "Log Payment in LYRA": the action for the Shortcuts Transaction automation (When I tap any Wallet card).
struct LogPaymentIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Payment in LYRA"
    static let description = IntentDescription("Records a Wallet card tap in LYRA: the merchant, amount and card. Use it in a Transaction automation in Shortcuts. Kept encrypted on this iPhone.")
    static let openAppWhenRun = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed   // runs right after a tap, even if locked

    @Parameter(title: "Amount") var amount: IntentCurrencyAmount
    @Parameter(title: "Merchant") var merchant: String
    @Parameter(title: "Card") var card: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$amount) at \(\.$merchant)") { \.$card }
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let name = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let p = Payment(date: Date(), amount: amount.amount, currency: amount.currencyCode.uppercased(),
                        merchant: name.isEmpty ? "Unknown merchant" : name,
                        card: card?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty)
        try PaymentStore.receive(p)
        await MainActor.run { PaymentStore.shared.load() }   // no-op for the history while locked; merged on next open
        return .result(dialog: "Logged \(money(p.amount, p.currency)) at \(p.merchant).")
    }
}

private extension String { var nilIfEmpty: String? { isEmpty ? nil : self } }

// MARK: - Screens

/// Wallet → Payments: this month's total, payments by day, a card filter and the one-time setup.
struct PaymentsScreen: View {
    @State private var store = PaymentStore.shared
    @State private var unlocked = false
    @State private var failure: String?
    @State private var card: String?
    @State private var confirmClear = false
    @State private var setupOpen = false
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase

    private var shown: [Payment] { store.payments.filter { card == nil || $0.card == card } }
    private var days: [(Date, [Payment])] {
        Dictionary(grouping: shown) { Calendar.current.startOfDay(for: $0.date) }.sorted { $0.key > $1.key }.map { ($0.key, $0.value) }
    }

    var body: some View {
        StonePage(back: true) {
            StoneTitle(text: "Payments", subtitle: "From card taps in Apple Wallet")
            if !unlocked {
                Text("Your payment history opens with \(DeviceAuth.biometryName).").font(.callout).foregroundStyle(Theme.muted)
                StonePrimaryButton(title: "Unlock", symbol: "faceid") { Task { await unlock() } }
                if let failure { Text(failure).font(.callout).foregroundStyle(Theme.urgent) }
            } else {
                summary
                if !store.cards.isEmpty {
                    Menu {
                        Button("All cards") { card = nil }
                        ForEach(store.cards, id: \.self) { c in Button(c) { card = c } }
                    } label: {
                        Label(card ?? "All cards", systemImage: "creditcard").font(.system(size: 15)).foregroundStyle(Theme.ink)
                            .padding(.horizontal, 14).frame(height: 36).background(Capsule().fill(Theme.card))
                    }
                }
                if store.payments.isEmpty {
                    Text("No payments yet. Set up the automation below; after that, every Wallet card tap appears here a moment after you pay.")
                        .font(.callout).foregroundStyle(Theme.muted)
                }
                ForEach(days, id: \.0) { day, list in
                    StoneSection(text: day.formatted(.dateTime.weekday(.wide).month().day()))
                    StoneCard {
                        ForEach(Array(list.sorted { $0.date > $1.date }.enumerated()), id: \.element.id) { i, p in
                            if i > 0 { StoneDivider() }
                            row(p)
                        }
                    }
                }
                setupCard
                if !store.payments.isEmpty {
                    Button("Delete payment history", role: .destructive) { confirmClear = true }
                        .font(.footnote).frame(maxWidth: .infinity).padding(.top, 8)
                }
            }
        }
        .onChange(of: phase) { _, p in if p == .active { store.load() } }
        #if DEBUG && targetEnvironment(simulator)
        .task {   // screenshot hooks, Simulator only: -debugUnlock skips Face ID, -debugPaymentSample runs the real action
            let d = UserDefaults.standard
            if d.bool(forKey: "debugPaymentSample") {
                var i = LogPaymentIntent()
                i.amount = IntentCurrencyAmount(amount: 4.75, currencyCode: "CAD"); i.merchant = "Test payment (Simulator)"; i.card = "Test card"
                _ = try? await i.perform()
            }
            if d.bool(forKey: "debugUnlock") { store.load(); unlocked = true }
        }
        #endif
        .confirmationDialog("Delete all payments?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Delete all", role: .destructive) { store.deleteAll() }
        } message: { Text("They're removed from this iPhone. Your bank and Apple Wallet keep their own records.") }
    }

    private var summary: some View {
        let month = store.thisMonth(card: card)
        return VStack(alignment: .leading, spacing: 6) {
            Text("This month").font(.system(size: 15)).foregroundStyle(Theme.muted)
            if month.isEmpty { Text(money(0, Locale.current.currency?.identifier ?? "CAD")).font(.system(size: 34, design: .serif)) }
            ForEach(PaymentStore.totals(month), id: \.0) { c, total in Text(money(total, c)).font(.system(size: 34, design: .serif)) }
            Text("\(month.count) payment\(month.count == 1 ? "" : "s") · as reported by Wallet").font(.system(size: 13)).foregroundStyle(Theme.muted)
        }
        .foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
        .padding(16).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card))
    }

    private func row(_ p: Payment) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "bag").font(.system(size: 17, weight: .light)).frame(width: 34, height: 34).background(Circle().fill(Theme.control))
            VStack(alignment: .leading, spacing: 2) {
                Text(p.merchant).font(.system(size: 16))
                Text([p.date.formatted(date: .omitted, time: .shortened), p.card].compactMap { $0 }.joined(separator: " · ")).font(.system(size: 13)).foregroundStyle(Theme.muted)
            }
            Spacer()
            Text(money(p.amount, p.currency)).font(.system(size: 16, weight: .medium))
        }
        .foregroundStyle(Theme.ink).padding(.horizontal, 14).padding(.vertical, 10)
        .contextMenu { Button(role: .destructive) { store.delete(p) } label: { Label("Delete", systemImage: "trash") } }
        .accessibilityElement(children: .combine)
    }

    private var setupCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation { setupOpen.toggle() } } label: {
                HStack {
                    Label("Track payments automatically", systemImage: "wave.3.right").font(.system(size: 16))
                    Spacer()
                    Image(systemName: setupOpen ? "chevron.up" : "chevron.down").font(.system(size: 13))
                }
                .foregroundStyle(Theme.ink)
            }
            .buttonStyle(.plain)
            if setupOpen {
                VStack(alignment: .leading, spacing: 6) {
                    Text("1. Open Shortcuts → Automation → New Automation.")
                    Text("2. Choose Transaction, pick your cards, and set Run Immediately.")
                    Text("3. Add the action Log Payment in LYRA. Set Amount to the Amount, Merchant to the Merchant and Card to the Card from the Shortcut Input.")
                    Text("4. Done. Tap to pay with that card and the payment appears here.")
                }
                .font(.system(size: 14)).foregroundStyle(Theme.ink)
                Text("Covers Apple Pay taps with cards in Apple Wallet. Taps with a physical card aren't reported to iOS, so they can't appear.")
                    .font(.caption).foregroundStyle(Theme.muted)
                StoneSecondaryButton(title: "Open Shortcuts", symbol: "square.2.layers.3d", outlined: true) {
                    if let u = URL(string: "shortcuts://") { openURL(u) }
                }
            }
        }
        .padding(16).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card))
    }

    private func unlock() async {
        switch await DeviceAuth.confirm("See your payment history") {
        case .allowed: store.load(); unlocked = true
        case .cancelled: failure = nil
        case .unavailable(let m): failure = m
        }
    }
}
