import Foundation
import SwiftData
import Testing
@testable import MemoryMutt

@Suite("Watch deck payload")
@MainActor
struct WatchPayloadTests {

    /// A fresh in-memory store per test; Swift Testing makes a new suite instance each time.
    let store: TestStore

    init() throws {
        store = try TestStore()
    }

    private func decks(in payload: [String: Any]) -> [[String: Any]] {
        payload["decks"] as? [[String: Any]] ?? []
    }

    @Test func capsCardsButReportsTrueDueCount() throws {
        let deck = store.makeDeck(cards: (1...60).map { ("q\($0)", "a\($0)") })
        let sent = try #require(decks(in: WatchConnectivityService.deckPayload(for: [deck])).first)
        #expect((sent["cards"] as? [Any])?.count == WatchConnectivityService.maxCardsPerDeck)
        #expect(sent["dueCount"] as? Int == 60)
    }

    @Test func cardsInRotationComeBeforeNewOnes() throws {
        let deck = store.makeDeck(cards: (1...30).map { ("q\($0)", "a\($0)") })
        let reviewing = deck.cards.prefix(3)
        for (offset, card) in reviewing.enumerated() {
            card.status = .review
            card.nextReviewDate = .noon(daysFromToday: -10 + offset)
        }
        let sent = try #require(decks(in: WatchConnectivityService.deckPayload(for: [deck])).first)
        let ids = (sent["cards"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
        #expect(Array(ids.prefix(3)) == reviewing.map(\.id.uuidString))
    }

    @Test func decksWithNothingDueAreLeftOut() throws {
        let deck = store.makeDeck(cards: [("q", "a")])
        deck.cards[0].nextReviewDate = .noon(daysFromToday: 5)
        #expect(decks(in: WatchConnectivityService.deckPayload(for: [deck])).isEmpty)
    }

    /// WCSession messages are capped at ~64 KB. With every starter deck installed and
    /// untouched, the old payload was ~125 KB and the watch never got a reply.
    @Test func allStarterDecksFitInOneMessage() throws {
        for info in StarterDeckService.availableDecks {
            try StarterDeckService.installDeck(info, modelContext: store.context)
        }
        let decks = try store.context.fetch(FetchDescriptor<Deck>())
        let payload = WatchConnectivityService.deckPayload(for: decks)
        let size = try PropertyListSerialization.data(fromPropertyList: payload, format: .binary, options: 0).count
        #expect(size < 64 * 1024, "payload is \(size) bytes")
    }
}
