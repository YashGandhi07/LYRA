import Foundation
import Testing
@testable import LYRAKit

@Suite struct CardholderGeometryTests {
    @Test func referenceStacksThreeCardsSeventyPixelsApart() {
        let g = HolderGeometry.reference
        let tops = (0..<3).map { g.cardTop(index: $0, of: 3) * 818 }
        #expect(abs(tops[0] - 44) < 0.5)
        #expect(abs(tops[1] - 113.7) < 1)                 // measured 113
        #expect(abs(tops[2] - 183.3) < 1)                 // measured 183
        #expect(abs((g.pocketLine * 818 - tops[2]) - (tops[1] - tops[0])) < 0.01)   // the front card shows one step
    }

    @Test func cardsKeepIDOneProportions() {
        let g = HolderGeometry.reference
        let widthPx = g.cardWidth * 900, heightPx = g.cardHeight * 818
        #expect(abs(widthPx / heightPx - HolderGeometry.cardAspect) < 0.001)
    }

    @Test func pulledCardClearsThePocket() {
        let g = HolderGeometry.reference
        #expect(g.clearTop(index: 2, of: 3) + g.cardHeight < g.pocketLine)
        #expect(g.clearTop(index: 0, of: 3) + g.cardHeight < g.lip(index: 0, of: 3))
    }

    @Test func singlePocketLipsAreTheNextCardsTop() {
        let g = HolderGeometry.reference
        #expect(g.lip(index: 0, of: 3) == g.cardTop(index: 1, of: 3))
        #expect(g.lip(index: 2, of: 3) == g.pocketLine)
    }

    @Test func slottedHolderPutsEachCardInItsOwnSlot() {
        var g = HolderGeometry.reference
        g.slotLips = [0.40, 0.31, 0.35]                     // unsorted on purpose
        g.cardRise = 0.06
        #expect(g.lip(index: 0, of: 3) == 0.31)
        #expect(g.lip(index: 2, of: 3) == 0.40)
        #expect(abs(g.cardTop(index: 1, of: 3) - (0.29 - HolderGeometry.slotFan)) < 1e-9)
        #expect(abs(g.cardTop(index: 2, of: 3) - 0.34) < 1e-9)          // the front card: lip - rise
        // a fourth card shares the last slot, standing a little higher
        #expect(g.lip(index: 3, of: 4) == 0.40)
        #expect(g.cardTop(index: 3, of: 4) < g.cardTop(index: 2, of: 4))
    }

    @Test func clampingKeepsSlotsInsideTheHolder() {
        var g = HolderGeometry.reference
        g.slotLips = [0.01, 2.0]; g.cardRise = 5
        let c = g.clamped()
        #expect(c.slotLips == [g.backTop, 0.95])
        #expect(c.cardRise == 0.4)
    }

    @Test func moreCardsShareTheSameSpace() {
        let g = HolderGeometry.reference
        #expect(abs(g.cardTop(index: 0, of: 3) - g.cardTop) < 1e-12)          // three cards: exactly the reference
        let six = (0..<6).map { g.cardTop(index: $0, of: 6) }
        #expect(abs((six[1] - six[0]) - 0.1 * g.cardHeight) < 1e-9)            // readable bands with more cards
        #expect(g.cardTop(index: 0, of: 12) >= -0.12 - 1e-9)                    // never far above the picture
        #expect(g.cardTop(index: 7, of: 8) < g.pocketLine)
        #expect(g.cardTop(index: 12, of: 8) == g.cardTop(index: 7, of: 8))  // out of range clamps
    }

    @Test func clampingRepairsBadGuides() {
        let bad = HolderGeometry(aspect: 9, cardLeft: 0.7, cardRight: 0.5, cardTop: 0.8, backTop: 0.95, pocketLine: 0.05).clamped()
        #expect(bad.aspect == 3)
        #expect(bad.cardRight - bad.cardLeft >= 0.3 - 1e-9)
        #expect(bad.cardTop < bad.pocketLine)
        #expect(bad.backTop >= bad.cardTop && bad.backTop <= bad.pocketLine)
    }
}

@Suite struct CardholderStateTests {
    @Test func defaultsMatchTheReference() {
        let s = CardholderState()
        #expect(s.cards.map(\.kind) == [.membership, .account, .security])
        #expect(s.cards.map(\.colour) == [.noir, .olive, .taupe])
        #expect(s.design.id == "weave")
    }

    @Test func addsPersonalCardsUpToTheLimit() {
        var s = CardholderState()
        for i in 0..<9 { #expect(s.add(DeckCard(kind: .personal, title: "Card \(i)", colour: .cognac)) == nil) }
        #expect(s.cards.count == CardholderState.maxCards)
        #expect(s.add(DeckCard(kind: .personal, title: "One more", colour: .navy)) == .full)
    }

    @Test func addingCannotForgeABuiltInCard() {
        var s = CardholderState()
        #expect(s.add(DeckCard(kind: .membership, title: "Gym", colour: .forest)) == nil)
        #expect(s.cards.last?.kind == .personal)
    }

    @Test func refusesCardNumbersAndBadText() {
        var s = CardholderState()
        #expect(s.add(DeckCard(kind: .personal, title: "  ", colour: .noir)) == .emptyTitle)
        #expect(s.add(DeckCard(kind: .personal, title: "Visa", subtitle: "4111 1111 1111 1111", colour: .noir)) == .looksLikeCardNumber)
        #expect(s.add(DeckCard(kind: .personal, title: "Gym", colour: .noir, note: "4111-1111-1111")) == .looksLikeCardNumber)
        #expect(s.add(DeckCard(kind: .personal, title: String(repeating: "a", count: 25), colour: .noir)) == .tooLong(field: "name", limit: 24))
        #expect(s.add(DeckCard(kind: .personal, title: "Library", subtitle: "Member 2024 · Locker 12", colour: .noir)) == nil)
    }

    @Test func paymentProfilesKeepOnlyTheLastFour() {
        var s = CardholderState()
        let ok = DeckCard(kind: .payment, title: "Everyday", colour: .navy, issuer: "RBC", network: .visa, funding: .debit, last4: "4821")
        #expect(s.add(ok) == nil)
        #expect(s.cards.last?.last4 == "4821")
        #expect(s.add(DeckCard(kind: .payment, title: "Card", colour: .navy, last4: "482")) == .badLastFour)
        #expect(s.add(DeckCard(kind: .payment, title: "Card", colour: .navy, last4: "4111111111111111")) == .badLastFour)
        #expect(s.add(DeckCard(kind: .payment, title: "Card", colour: .navy, identifier: "123")) == .numberNotAllowed)
        #expect(s.add(DeckCard(kind: .payment, title: "Card", colour: .navy, note: "PIN 1234")) == .secretCode)
        #expect(s.add(DeckCard(kind: .payment, title: "Card", colour: .navy, note: "cvv: 123")) == .secretCode)
    }

    @Test func otherCardsKeepNumbersButNoPaymentFields() {
        var s = CardholderState()
        #expect(s.add(DeckCard(kind: .loyalty, title: "Optimum", colour: .bordeaux, network: .visa, last4: "1234", identifier: "6037 1234 5678 9012")) == nil)
        let c = s.cards.last!
        #expect(c.identifier == "6037 1234 5678 9012" && c.last4 == nil && c.network == nil)
        #expect(s.add(DeckCard(kind: .student, title: "UofT", colour: .navy, identifier: "<script>")) == .badIdentifier)
        #expect(c.bandLabel == "LOYALTY" && c.hasPrivateDetails)
    }

    @Test func redactionCoversNumbersAndDates() {
        #expect(CardRedaction.isSensitive("4111 1111"))
        #expect(CardRedaction.isSensitive("VALID THRU 04/29"))
        #expect(CardRedaction.isSensitive("CVV 123"))
        #expect(!CardRedaction.isSensitive("YASH GANDHI"))
        #expect(!CardRedaction.isSensitive("Member 24"))
    }

    @Test func builtInCardsHideButDoNotDelete() {
        var s = CardholderState()
        #expect(s.delete(id: "membership") == .builtInCannotBeDeleted)
        var m = s.cards[0]; m.hidden = true; m.title = "Renamed"
        #expect(s.update(m) == nil)
        #expect(s.cards[0].title == "Membership")      // name kept
        #expect(s.visibleCards.count == 2)
    }

    @Test func movesCardsLikeAList() {
        var s = CardholderState()
        s.move(from: IndexSet(integer: 2), to: 0)
        #expect(s.cards.map(\.id) == ["security", "membership", "account"])
        s.move(from: IndexSet(integer: 0), to: 3)
        #expect(s.cards.map(\.id) == ["membership", "account", "security"])
    }

    @Test func importedDesignsSelectAndRemove() {
        var s = CardholderState()
        s.addDesign(HolderDesign(id: "mine", name: "Mine", source: .imported(file: "mine.jpg"),
                                 geometry: HolderGeometry(aspect: 1, cardLeft: 0.9, cardRight: 0.1, cardTop: 0.5, backTop: 0.2, pocketLine: 0.3),
                                 hidesPhotographedCards: true))
        #expect(s.design.id == "mine")
        #expect(s.design.geometry.cardRight > s.design.geometry.cardLeft)   // clamped on the way in
        #expect(s.removeDesign(id: "mine") == "mine.jpg")
        #expect(s.design.id == "weave")
        #expect(s.removeDesign(id: "weave") == nil)                        // bundled designs stay
    }

    @Test func processingKeyChangesWithTheFit() {
        var d = HolderDesign(id: "x", name: "X", source: .imported(file: "x.jpg"), geometry: .reference, hidesPhotographedCards: true)
        let k1 = d.processingKey
        #expect(d.liftsSubject)
        d.geometry.pocketLine += 0.01
        #expect(d.processingKey != k1)
        d.geometry.pocketLine -= 0.01
        #expect(d.processingKey == k1)
        d.removesBackground = false
        #expect(!d.liftsSubject && d.processingKey != k1)
        #expect(!HolderDesign.bundled[0].liftsSubject)
    }

    @Test func olderSavedStateWithoutNewFieldsStillLoads() throws {
        let json = #"{"designID":"weave","importedDesigns":[{"id":"a","name":"A","source":{"imported":{"file":"a.jpg"}},"geometry":{"aspect":1,"cardLeft":0.1,"cardRight":0.9,"cardTop":0.05,"backTop":0.1,"pocketLine":0.3},"hidesPhotographedCards":true}],"cards":[]}"#
        let s = try JSONDecoder().decode(CardholderState.self, from: Data(json.utf8))
        #expect(s.importedDesigns[0].removesBackground == nil)
        #expect(s.importedDesigns[0].geometry.slotLips == nil)
    }

    @Test func stateRoundTripsThroughJSON() throws {
        var s = CardholderState()
        _ = s.add(DeckCard(kind: .personal, title: "Library", colour: .bordeaux, note: "Locker 12"))
        let back = try JSONDecoder().decode(CardholderState.self, from: JSONEncoder().encode(s))
        #expect(back == s)
    }
}
