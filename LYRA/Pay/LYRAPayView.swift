import SwiftUI
import LYRAKit

/// LYRA Pay: the prepared frontend. It shows the approved cardholder, the honest status and what activation needs.
/// It has no button that pays, and never shows a payment as successful.
struct LYRAPayView: View {
    @State private var selected: DeckCard?
    @State private var requirements = PayRequirement.current()
    private let platform: any ContactlessPaymentPlatform = InactivePaymentPlatform()
    @State private var reason: PaymentUnavailable?

    var body: some View {
        List {
            Section {
                CardholderView(selected: $selected)
                    .frame(height: 300)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Not active").font(.system(.title3, design: .serif)).foregroundStyle(Theme.ink)
                    Text("LYRA can't make payments yet. When it can, you'll double-click the side button, look at your iPhone and hold it near the reader, with cards your bank adds directly.")
                        .font(.subheadline).foregroundStyle(Theme.muted)
                }
                .padding(.vertical, 6)
            }
            Section {
                ForEach(requirements) { r in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: icon(r.status)).foregroundStyle(r.status == .met ? Theme.positive : Theme.muted).frame(width: 20)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(r.title).foregroundStyle(Theme.ink)
                            Text(r.detail).font(.caption).foregroundStyle(Theme.muted)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(r.status == .met ? "Met" : "Not met")
                }
            } header: { Text("Before LYRA Pay can be turned on") } footer: {
                Text("Apple allows a default contactless app other than Wallet only for approved developers with a licensed payment partner. LYRA won't simulate payments in the meantime; use Apple Wallet for contactless payments today.")
            }
            Section {
                Label("Card numbers, CVVs and PINs never reach LYRA. Your bank adds a token to the iPhone's Secure Element.", systemImage: "lock.shield")
                Label("Payments need \(DeviceAuth.biometryName) every time.", systemImage: "faceid")
                Label("Cards in your LYRA cardholder are for display and stay on this iPhone. They can't pay.", systemImage: "rectangle.stack")
            } header: { Text("How it protects you") }
            .font(.subheadline)
        }
        .navigationTitle("LYRA Pay")
        .task {
            requirements = PayRequirement.current()
            if case .failure(let why) = await platform.availability() { reason = why }
        }
    }

    private func icon(_ s: PayRequirement.Status) -> String {
        switch s { case .met: "checkmark.circle.fill"; case .missing: "circle"; case .notApplicableYet: "circle.dashed" }
    }
}
