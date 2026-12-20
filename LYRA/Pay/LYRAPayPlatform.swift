import Foundation
#if canImport(CoreNFC)
import CoreNFC
#endif
import LocalAuthentication

// LYRA Pay: the integration boundary for contactless payments through Apple's NFC & Secure Element Platform.
//
// Nothing here can make, approve or display a successful payment. Card numbers, CVVs, PINs and banking passwords
// never pass through LYRA: in the real flow the card issuer provisions a network token straight into the Secure
// Element through Apple's platform, and the terminal talks to the Secure Element applet, not to this app.
// Activation needs Apple's entitlement and agreement, a licensed payment partner, network tokenisation and a
// lab-reviewed applet: see docs/LYRA_PAY.md. Until then the only implementation is `InactivePaymentPlatform`.

/// Why payments aren't available. Every case is a real-world prerequisite, never a simulated state.
enum PaymentUnavailable: Error, Equatable {
    case noNFCHardware
    case notEntitled                 // Apple's NFC & SE Platform entitlement and commercial agreement
    case noPaymentPartner            // a financial institution or licensed payment service provider
    case noTokenService              // issuer/network tokenisation (e.g. Visa Token Service, Mastercard MDES)
    case appletNotApproved           // Secure Element applet reviewed by an accredited lab and approved by Apple
}

/// A credential as LYRA would see it after provisioning: a reference and display data only. There is deliberately
/// no field for a card number, expiry, CVV or PIN.
struct ProvisionedCredential: Identifiable, Equatable, Codable {
    let id: UUID
    let issuerName: String
    let network: String
    let lastFour: String             // of the token's display PAN, supplied by the issuer
    let secureElementReference: String
}

/// What an activated platform must provide. Implementations must never fabricate a result.
protocol ContactlessPaymentPlatform: Sendable {
    /// Device and entitlement state, checked live where the device can tell.
    func availability() async -> Result<Void, PaymentUnavailable>
    /// Starts issuer provisioning (the issuer's app or service authenticates the cardholder; LYRA sees no card data).
    func beginProvisioning(issuerID: String) async throws -> ProvisionedCredential
    /// Presents a credential to a terminal after Face ID, through the Secure Element.
    func presentForPayment(_ credential: ProvisionedCredential) async throws
    func provisionedCredentials() async -> [ProvisionedCredential]
}

/// The only implementation until every prerequisite in docs/LYRA_PAY.md is met: it reports why, and refuses.
struct InactivePaymentPlatform: ContactlessPaymentPlatform {
    func availability() async -> Result<Void, PaymentUnavailable> {
        guard DeviceCapabilities.hasNFC else { return .failure(.noNFCHardware) }
        return .failure(.notEntitled)
    }
    func beginProvisioning(issuerID: String) async throws -> ProvisionedCredential { throw PaymentUnavailable.notEntitled }
    func presentForPayment(_ credential: ProvisionedCredential) async throws { throw PaymentUnavailable.notEntitled }
    func provisionedCredentials() async -> [ProvisionedCredential] { [] }
}

enum DeviceCapabilities {
    static var hasNFC: Bool {
        #if canImport(CoreNFC) && os(iOS)
        NFCReaderSession.readingAvailable
        #else
        false
        #endif
    }
    static var hasBiometrics: Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
    }
}

/// The activation checklist shown in the app. Statuses are facts about the project, updated by hand when one changes.
struct PayRequirement: Identifiable {
    enum Status { case met, missing, notApplicableYet }
    let id: String
    let title: String
    let detail: String
    let status: Status

    static func current() -> [PayRequirement] {
        [
            .init(id: "nfc", title: "iPhone with NFC and Secure Element", detail: "Checked on this device.",
                  status: DeviceCapabilities.hasNFC ? .met : .missing),
            .init(id: "faceid", title: DeviceAuth.biometryName, detail: "Every payment would need it. Checked on this device.",
                  status: DeviceCapabilities.hasBiometrics ? .met : .missing),
            .init(id: "program", title: "Apple Developer Program", detail: "Paid membership; App Store distribution. Not enrolled.", status: .missing),
            .init(id: "entitlement", title: "Apple NFC & SE Platform entitlement", detail: "Commercial agreement with Apple and fees. Not requested.", status: .missing),
            .init(id: "partner", title: "Licensed payment partner", detail: "A Canadian financial institution, or a licensed payment service provider under a binding agreement.", status: .missing),
            .init(id: "tokens", title: "Card network tokenisation", detail: "Issuer participation and network token services (Visa, Mastercard; Interac by agreement).", status: .missing),
            .init(id: "applet", title: "Secure Element applet", detail: "Built to Apple's specification, reviewed by an accredited lab, approved by Apple.", status: .missing),
            .init(id: "pci", title: "PCI DSS and EMVCo", detail: "Compliance for any card-data environment; terminal and kernel certification through the partner.", status: .missing),
            .init(id: "rpaa", title: "Bank of Canada registration (RPAA)", detail: "Needed if LYRA itself performs retail payment functions; depends on the partner model.", status: .notApplicableYet),
        ]
    }
}
