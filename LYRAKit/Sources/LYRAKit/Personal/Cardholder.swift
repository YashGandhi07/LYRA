import Foundation

// The owner's cardholder on You: a photographed holder (a bundled original design or the owner's own imported
// artwork) with LYRA's cards standing in its pocket. This file holds the data and the arithmetic; the app draws it.
//
// Every design is one image plus where its pocket is. The cards are live views placed by `HolderGeometry`, so any
// photograph of a card holder can be used: the app hides whatever cards the photo shows and stands LYRA's cards in
// the same place.

/// Where things are in a design's image, as fractions of its width (x) and height (y).
public struct HolderGeometry: Codable, Equatable, Sendable {
    /// Image width / height.
    public var aspect: Double
    /// The cards' left and right edges.
    public var cardLeft: Double
    public var cardRight: Double
    /// Top edge of the backmost card when every card is in the pocket.
    public var cardTop: Double
    /// Top edge of the holder's back panel (above it is background).
    public var backTop: Double
    /// The pocket's lip: cards disappear behind everything below this line.
    public var pocketLine: Double
    /// Lips of a holder with separate slots, top (backmost) to bottom; each card goes in its own slot. Nil for a
    /// single pocket, where the cards stand staggered in it as in the reference.
    public var slotLips: [Double]?
    /// How far a card stands above its slot's lip (fraction of height), for slotted holders.
    public var cardRise: Double?

    public init(aspect: Double, cardLeft: Double, cardRight: Double, cardTop: Double, backTop: Double, pocketLine: Double,
                slotLips: [Double]? = nil, cardRise: Double? = nil) {
        self.aspect = aspect; self.cardLeft = cardLeft; self.cardRight = cardRight
        self.cardTop = cardTop; self.backTop = backTop; self.pocketLine = pocketLine
        self.slotLips = slotLips; self.cardRise = cardRise
    }

    private var lips: [Double]? { slotLips.flatMap { $0.isEmpty ? nil : $0.sorted() } }

    /// The lip that covers card `index` of `count`: its own slot's lip, or in a single pocket the line where the
    /// next card stands (the pocket lip for the front card). Cards beyond the last slot share it.
    public func lip(index: Int, of count: Int) -> Double {
        if let lips { return lips[max(0, min(index, lips.count - 1))] }
        return index >= count - 1 ? pocketLine : cardTop(index: index + 1, of: count)
    }

    /// Measured on the approved reference (a 900 x 818 crop): cards 121-779 px wide, backmost card top 44 px,
    /// back panel 113 px, pocket lip 253 px. LYRA's bundled designs are rendered to the same proportions.
    public static let reference = HolderGeometry(aspect: 900.0 / 818.0, cardLeft: 121.0 / 900, cardRight: 779.0 / 900,
                                                 cardTop: 44.0 / 818, backTop: 113.0 / 818, pocketLine: 253.0 / 818)

    /// Extra height per slot that cards further back stand above their lip.
    public static let slotFan = 0.03

    /// ISO/IEC 7810 ID-1 card proportions (85.60 x 53.98 mm).
    public static let cardAspect = 85.60 / 53.98

    /// Card width as a fraction of the image width.
    public var cardWidth: Double { cardRight - cardLeft }
    /// Card height as a fraction of the image height.
    public var cardHeight: Double { cardWidth * aspect / Self.cardAspect }

    /// Top edge (fraction of height) of card `index` of `count`, backmost first. The cards share the space between
    /// `cardTop` and the pocket lip evenly, so the frontmost card shows as much as each step: three cards in the
    /// reference stand 70 px apart and the front one shows 70 px.
    public func cardTop(index: Int, of count: Int) -> Double {
        guard count > 0 else { return cardTop }
        if let lips {
            let rise = cardRise ?? (pocketLine - cardTop) / 3
            let extra = max(0, index - (lips.count - 1))          // cards sharing the last slot fan upward slightly
            // Cards further back stand a little higher, as in a real holder, so each shows its top band.
            let fanned = max(0, min(count, lips.count) - 1 - index)
            return lip(index: index, of: count) - rise - Self.slotFan * Double(fanned) - 0.02 * Double(extra)
        }
        // Each card keeps a readable band (10% of its height); with many cards the back ones stand higher, up to a
        // little above the picture, rather than shrinking into slivers.
        let natural = (pocketLine - cardTop) / Double(count)
        let step = max(natural, min(0.1 * cardHeight, (pocketLine + 0.12) / Double(count)))
        return pocketLine - step * Double(count - max(0, min(index, count - 1)))
    }

    /// Where a card stands when pulled clear of its slot: its bottom edge just above the lip.
    public func clearTop(index: Int, of count: Int) -> Double { lip(index: index, of: count) - cardHeight - 0.004 }

    /// Puts every value in a usable range and order (used for imported artwork, whose guides the owner sets):
    /// cards at least 30% wide, the lip below the top card by at least 6%, background above the back panel.
    public func clamped() -> HolderGeometry {
        var g = self
        g.aspect = min(max(aspect, 0.5), 3)
        g.cardLeft = min(max(cardLeft, 0), 0.6)
        g.cardRight = min(max(cardRight, g.cardLeft + 0.3), 1)
        g.pocketLine = min(max(pocketLine, 0.12), 0.9)
        g.cardTop = min(max(cardTop, 0), g.pocketLine - 0.06)
        g.backTop = min(max(backTop, g.cardTop), g.pocketLine)
        if let lips = slotLips {
            let fixed = lips.map { min(max($0, g.backTop), 0.95) }.sorted()
            g.slotLips = fixed.isEmpty ? nil : Array(fixed.prefix(8))
        }
        if let r = cardRise { g.cardRise = min(max(r, 0.02), 0.4) }
        return g
    }
}

/// A cardholder design: bundled original artwork, or the owner's imported image (kept on the device only).
public struct HolderDesign: Codable, Equatable, Identifiable, Sendable {
    public enum Source: Codable, Equatable, Sendable {
        case bundled(asset: String)
        case imported(file: String)
    }
    public var id: String
    public var name: String
    public var source: Source
    public var geometry: HolderGeometry
    /// Imported photographs usually show cards of their own: when true the app paints over them (background above
    /// the back panel, the photo's own leather below it) so only LYRA's live cards show.
    public var hidesPhotographedCards: Bool
    /// Imported photographs: lift the holder out of its photo (on-device subject mask) so it sits directly on
    /// LYRA's background. Nil means yes.
    public var removesBackground: Bool?

    public init(id: String, name: String, source: Source, geometry: HolderGeometry, hidesPhotographedCards: Bool, removesBackground: Bool? = nil) {
        self.id = id; self.name = name; self.source = source; self.geometry = geometry
        self.hidesPhotographedCards = hidesPhotographedCards; self.removesBackground = removesBackground
    }

    public var liftsSubject: Bool { isImported && removesBackground != false }

    /// Identifies one processed version of an imported picture (it changes whenever the fit or options change).
    public var processingKey: String {
        let g = geometry
        let parts = [g.aspect, g.cardLeft, g.cardRight, g.cardTop, g.backTop, g.pocketLine, g.cardRise ?? -1] + (g.slotLips ?? [])
        var h: UInt64 = 1469598103934665603
        for v in parts.map({ Int(($0 * 10000).rounded()) }) + [hidesPhotographedCards ? 1 : 0, liftsSubject ? 1 : 0] {
            h = (h ^ UInt64(bitPattern: Int64(v))) &* 1099511628211
        }
        return "\(id)-\(String(h, radix: 36))"
    }

    public var isImported: Bool { if case .imported = source { true } else { false } }

    /// LYRA's own designs, rendered by scripts/make-cardholder.swift: original artwork, no lettering or monogram.
    public static let bundled: [HolderDesign] = [
        HolderDesign(id: "weave", name: "Noir weave", source: .bundled(asset: "CardholderWeave"), geometry: .reference(aspect: 1320.0 / 1200), hidesPhotographedCards: false),
        HolderDesign(id: "leather", name: "Noir leather", source: .bundled(asset: "CardholderLeather"),
                     geometry: HolderGeometry(aspect: 1320.0 / 1200, cardLeft: 121.0 / 900, cardRight: 779.0 / 900, cardTop: 44.0 / 818,
                                              backTop: 113.0 / 818, pocketLine: 371.0 / 1200,
                                              slotLips: [258.0 / 1200, 314.0 / 1200, 371.0 / 1200], cardRise: 0.075),
                     hidesPhotographedCards: false),
    ]
}

extension HolderGeometry {
    /// The reference proportions for an image of a slightly different aspect.
    public static func reference(aspect: Double) -> HolderGeometry { var g = reference; g.aspect = aspect; return g }
}

/// Leather colours for cards: the three from the reference, and a few more.
public enum CardColour: String, Codable, CaseIterable, Sendable {
    case noir, olive, taupe, cognac, navy, bordeaux, forest, stone
    public var name: String {
        switch self {
        case .noir: "Noir"; case .olive: "Olive"; case .taupe: "Taupe"; case .cognac: "Cognac"
        case .navy: "Navy"; case .bordeaux: "Bordeaux"; case .forest: "Forest"; case .stone: "Stone"
        }
    }
    /// sRGB, 0-1.
    public var rgb: (Double, Double, Double) {
        switch self {
        case .noir: (0.098, 0.110, 0.122)
        case .olive: (0.290, 0.275, 0.235)
        case .taupe: (0.424, 0.361, 0.325)
        case .cognac: (0.478, 0.302, 0.188)
        case .navy: (0.122, 0.157, 0.231)
        case .bordeaux: (0.341, 0.129, 0.153)
        case .forest: (0.165, 0.243, 0.196)
        case .stone: (0.588, 0.561, 0.522)
        }
    }
}

/// Finishes for a card's surface.
public enum CardTexture: String, Codable, CaseIterable, Sendable {
    case matte, leather, brushed, linen
    public var name: String { switch self { case .matte: "Matte"; case .leather: "Leather"; case .brushed: "Brushed metal"; case .linen: "Linen" } }
}

/// Payment networks, for the label on a payment card profile (plain text, no logos).
public enum CardNetwork: String, Codable, CaseIterable, Sendable {
    case visa, mastercard, amex, interac, discover, unionPay, other
    public var name: String {
        switch self {
        case .visa: "Visa"; case .mastercard: "Mastercard"; case .amex: "American Express"; case .interac: "Interac"
        case .discover: "Discover"; case .unionPay: "UnionPay"; case .other: "Other"
        }
    }
}

public enum CardFunding: String, Codable, CaseIterable, Sendable {
    case credit, debit, prepaid
    public var name: String { rawValue.capitalized }
}

/// One card in the holder. Membership, account and security are LYRA's own and open real pages. The rest are the
/// owner's card profiles: a record of a card, kept encrypted on this device only. A payment card profile holds the
/// bank, network, type, nickname and last four digits, never the full number, CVV, PIN or banking credentials, and
/// it can't pay: paying is Apple Wallet's job.
public struct DeckCard: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case membership, account, security
        case payment, student, club, loyalty, gift
        case personal                                       // a custom card

        public var name: String {
            switch self {
            case .membership: "LYRA membership"; case .account: "Account"; case .security: "Security"
            case .payment: "Credit or debit card"; case .student: "Student ID"; case .club: "Membership card"
            case .loyalty: "Loyalty card"; case .gift: "Gift card"; case .personal: "Custom card"
            }
        }
        /// The kinds an owner can add.
        public static let addable: [Kind] = [.payment, .student, .club, .loyalty, .gift, .personal]
        public var isBuiltIn: Bool { self == .membership || self == .account || self == .security }
    }

    public var id: String
    public var kind: Kind
    /// Nickname shown on the card.
    public var title: String
    public var subtitle: String
    public var colour: CardColour
    /// File name of an imported picture used as the card's face (redacted on import).
    public var faceImage: String?
    /// Private note on the back; shown only after Face ID.
    public var note: String
    public var hidden: Bool
    /// Bank, school, club or store.
    public var issuer: String?
    public var network: CardNetwork?
    public var funding: CardFunding?
    /// Payment cards: the last four digits only.
    public var last4: String?
    /// Student, membership, loyalty or gift card number; shown only after Face ID. Never on payment cards.
    public var identifier: String?
    public var texture: CardTexture?

    public init(id: String = UUID().uuidString, kind: Kind, title: String, subtitle: String = "", colour: CardColour,
                faceImage: String? = nil, note: String = "", hidden: Bool = false, issuer: String? = nil,
                network: CardNetwork? = nil, funding: CardFunding? = nil, last4: String? = nil, identifier: String? = nil,
                texture: CardTexture? = nil) {
        self.id = id; self.kind = kind; self.title = title; self.subtitle = subtitle; self.colour = colour
        self.faceImage = faceImage; self.note = note; self.hidden = hidden; self.issuer = issuer; self.network = network
        self.funding = funding; self.last4 = last4; self.identifier = identifier; self.texture = texture
    }

    public var isBuiltIn: Bool { kind.isBuiltIn }
    public var isPayment: Bool { kind == .payment }
    /// Whether the card holds anything that needs Face ID to show.
    public var hasPrivateDetails: Bool { !(last4 ?? "").isEmpty || !(identifier ?? "").isEmpty || !note.isEmpty }

    /// The label in the band that shows above the slot.
    public var bandLabel: String {
        switch kind {
        case .payment:
            return [network?.name, funding?.name].compactMap { $0 }.joined(separator: " · ").uppercased().nonEmpty ?? "PAYMENT CARD"
        case .student: return "STUDENT ID"
        case .club: return "MEMBERSHIP"
        case .loyalty: return "LOYALTY"
        case .gift: return "GIFT CARD"
        case .personal: return subtitle.isEmpty ? "PERSONAL" : subtitle.uppercased()
        case .membership: return "LYRA"
        case .account: return "ACCOUNT"
        case .security: return "SECURITY"
        }
    }
}

extension String { var nonEmpty: String? { isEmpty ? nil : self } }

/// Which recognised text in an imported card photo to cover: anything with digits that could be a number, date,
/// code or account (three or more digits, or a date like 04/29). Names and words stay.
public enum CardRedaction {
    public static func isSensitive(_ text: String) -> Bool {
        let digits = text.filter { $0.isASCII && $0.isNumber }.count
        if digits >= 3 { return true }
        let t = text.replacingOccurrences(of: " ", with: "")
        return t.range(of: #"\d{1,2}/\d{2,4}"#, options: .regularExpression) != nil
    }
}

public enum CardholderProblem: Error, Equatable, Sendable {
    case full, emptyTitle, tooLong(field: String, limit: Int), looksLikeCardNumber, builtInCannotBeDeleted, notFound
    case badLastFour, secretCode, numberNotAllowed, badIdentifier

    public var message: String {
        switch self {
        case .full: "The holder takes up to \(CardholderState.maxCards) cards."
        case .emptyTitle: "Give the card a name."
        case .tooLong(let field, let limit): "Keep the \(field) to \(limit) characters."
        case .looksLikeCardNumber: "That looks like a card number. LYRA's cards aren't payment cards, so card numbers aren't stored here."
        case .builtInCannotBeDeleted: "LYRA's own cards can be hidden but not deleted."
        case .notFound: "That card is no longer in the holder."
        case .badLastFour: "Enter exactly the last four digits."
        case .secretCode: "PINs, CVVs and security codes are never stored in LYRA."
        case .numberNotAllowed: "Payment cards keep only the last four digits."
        case .badIdentifier: "Card numbers can use letters, digits, spaces and dashes, up to 32 characters."
        }
    }
}

/// Everything the owner has chosen: the design, imported designs, and the cards in order (backmost first).
public struct CardholderState: Codable, Equatable, Sendable {
    public static let maxCards = 12
    public static let titleLimit = 24, subtitleLimit = 40, noteLimit = 280

    public var designID: String
    public var importedDesigns: [HolderDesign]
    public var cards: [DeckCard]

    public init(designID: String = "weave", importedDesigns: [HolderDesign] = [], cards: [DeckCard] = CardholderState.defaultCards) {
        self.designID = designID; self.importedDesigns = importedDesigns; self.cards = cards
    }

    /// As in the reference: black membership card at the back, olive account card, taupe security card in front.
    public static let defaultCards: [DeckCard] = [
        DeckCard(id: "membership", kind: .membership, title: "Membership", colour: .noir),
        DeckCard(id: "account", kind: .account, title: "Account", colour: .olive),
        DeckCard(id: "security", kind: .security, title: "Security", colour: .taupe),
    ]

    public var designs: [HolderDesign] { HolderDesign.bundled + importedDesigns }
    public var design: HolderDesign { designs.first { $0.id == designID } ?? HolderDesign.bundled[0] }
    public var visibleCards: [DeckCard] { cards.filter { !$0.hidden } }

    /// Checks an owner's card; returns the cleaned card.
    public static func validated(_ card: DeckCard) -> Result<DeckCard, CardholderProblem> {
        var c = card
        let trim = { (t: String) in t.trimmingCharacters(in: .whitespacesAndNewlines) }
        c.title = trim(card.title); c.subtitle = trim(card.subtitle); c.note = trim(card.note)
        c.issuer = card.issuer.map(trim).flatMap { $0.isEmpty ? nil : $0 }
        c.last4 = card.last4.map(trim).flatMap { $0.isEmpty ? nil : $0 }
        c.identifier = card.identifier.map(trim).flatMap { $0.isEmpty ? nil : $0 }
        if c.title.isEmpty { return .failure(.emptyTitle) }
        if c.title.count > titleLimit { return .failure(.tooLong(field: "name", limit: titleLimit)) }
        if c.subtitle.count > subtitleLimit { return .failure(.tooLong(field: "line under the name", limit: subtitleLimit)) }
        if (c.issuer ?? "").count > 30 { return .failure(.tooLong(field: "issuer", limit: 30)) }
        if c.note.count > noteLimit { return .failure(.tooLong(field: "note", limit: noteLimit)) }
        if [c.title, c.subtitle, c.note, c.issuer ?? ""].contains(where: looksLikeCardNumber) { return .failure(.looksLikeCardNumber) }
        if [c.title, c.subtitle, c.note, c.issuer ?? ""].contains(where: mentionsSecretCode) { return .failure(.secretCode) }
        if c.kind == .payment {
            if c.identifier != nil { return .failure(.numberNotAllowed) }
            if let l = c.last4, !(l.count == 4 && l.allSatisfy({ $0.isASCII && $0.isNumber })) { return .failure(.badLastFour) }
        } else {
            c.last4 = nil; c.network = nil; c.funding = nil
            if let id = c.identifier, id.count > 32 || !id.allSatisfy({ ($0.isASCII && ($0.isLetter || $0.isNumber)) || $0 == " " || $0 == "-" }) {
                return .failure(.badIdentifier)
            }
        }
        return .success(c)
    }

    /// True for text that records a PIN, CVV or security code ("PIN 1234", "cvv: 123").
    public static func mentionsSecretCode(_ text: String) -> Bool {
        text.range(of: #"(?i)\b(pin|cvv2?|cvc2?|csc|security code)\b\W{0,3}\d{3,6}"#, options: .regularExpression) != nil
    }

    /// True for text containing 12 or more digits in a row (spaces and dashes between them allowed), the shape of a
    /// payment card number.
    public static func looksLikeCardNumber(_ text: String) -> Bool {
        var run = 0
        for ch in text {
            if ch.isASCII && ch.isNumber { run += 1; if run >= 12 { return true } }
            else if ch == " " || ch == "-" { continue }
            else { run = 0 }
        }
        return false
    }

    /// Adds an owner's card at the front of the holder (never one of LYRA's own kinds).
    public mutating func add(_ card: DeckCard) -> CardholderProblem? {
        guard cards.count < Self.maxCards else { return .full }
        var c = card; if c.kind.isBuiltIn { c.kind = .personal }
        switch Self.validated(c) {
        case .failure(let p): return p
        case .success(let ok): cards.append(ok); return nil
        }
    }

    public mutating func update(_ card: DeckCard) -> CardholderProblem? {
        guard let i = cards.firstIndex(where: { $0.id == card.id }) else { return .notFound }
        if cards[i].isBuiltIn {
            // LYRA's cards keep their kind and name; only colour and visibility change.
            cards[i].colour = card.colour; cards[i].hidden = card.hidden
            return nil
        }
        switch Self.validated(card) {
        case .failure(let p): return p
        case .success(let ok): cards[i] = ok; if ok.kind.isBuiltIn { cards[i].kind = .personal }; return nil
        }
    }

    public mutating func delete(id: String) -> CardholderProblem? {
        guard let i = cards.firstIndex(where: { $0.id == id }) else { return .notFound }
        if cards[i].isBuiltIn { return .builtInCannotBeDeleted }
        cards.remove(at: i)
        return nil
    }

    public mutating func move(from source: IndexSet, to destination: Int) {
        let moving = source.sorted().map { cards[$0] }
        var rest = cards.enumerated().filter { !source.contains($0.offset) }.map(\.element)
        let before = source.filter { $0 < destination }.count
        rest.insert(contentsOf: moving, at: max(0, min(rest.count, destination - before)))
        cards = rest
    }

    public mutating func addDesign(_ design: HolderDesign) {
        var d = design; d.geometry = d.geometry.clamped()
        importedDesigns.append(d)
        designID = d.id
    }

    /// Removes an imported design; returns its file name so the caller can delete the image.
    public mutating func removeDesign(id: String) -> String? {
        guard let i = importedDesigns.firstIndex(where: { $0.id == id }) else { return nil }
        let d = importedDesigns.remove(at: i)
        if designID == id { designID = HolderDesign.bundled[0].id }
        if case .imported(let file) = d.source { return file }
        return nil
    }
}
