import Foundation
import Testing
@testable import MemoryMutt

@Suite("Trouble cards")
@MainActor
struct TroubleCardTests {

    /// A fresh in-memory store per test; Swift Testing makes a new suite instance each time.
    let store: TestStore

    init() throws {
        store = try TestStore()
    }

    @Test func missOnNeverLearnedCardIsNotALapse() throws {
        let card = store.makeDeck(cards: [("perro", "dog")]).cards[0]
        TroubleCardService.registerReview(.incorrect, for: card)
        #expect(card.lapseCount == 0)
    }

    @Test func missAfterLearningIsALapse() throws {
        let card = store.makeDeck(cards: [("perro", "dog")]).cards[0]
        store.addReview(.correct, to: card)
        TroubleCardService.registerReview(.incorrect, for: card)
        TroubleCardService.registerReview(.correct, for: card)
        #expect(card.lapseCount == 1)
    }

    @Test func threeLapsesMakeATroubleCard() throws {
        let card = store.makeDeck(cards: [("perro", "dog")]).cards[0]
        card.lapseCount = TroubleThresholds.lapses - 1
        #expect(!card.isTroubleCard)
        card.lapseCount = TroubleThresholds.lapses
        #expect(card.isTroubleCard)
    }

    @Test func oneLapseWithPoorAccuracyIsTrouble() throws {
        let card = store.makeDeck(cards: [("perro", "dog")]).cards[0]
        card.lapseCount = 1
        // 1 of 4 correct = 25%, over the minimum review count.
        store.addReview(.correct, to: card)
        for _ in 0..<3 { store.addReview(.incorrect, to: card) }
        #expect(card.isTroubleCard)
    }

    @Test func oneLapseWithTooFewReviewsIsNotTrouble() throws {
        let card = store.makeDeck(cards: [("perro", "dog")]).cards[0]
        card.lapseCount = 1
        store.addReview(.correct, to: card)
        store.addReview(.incorrect, to: card)
        #expect(!card.isTroubleCard)
    }

    @Test func completeRescueResetsScheduling() throws {
        let card = store.makeDeck(cards: [("perro", "dog")]).cards[0]
        card.lapseCount = 4
        card.easeFactor = SM2Algorithm.minimumEaseFactor
        card.status = .review
        card.interval = 0

        TroubleCardService.completeRescue(for: card)

        #expect(card.lapseCount == 0)
        #expect(card.easeFactor == SM2Algorithm.defaultEaseFactor)
        #expect(card.interval == 1)
        #expect(card.status == .learning)
        #expect(card.rescuedAt != nil)
        #expect(Calendar.current.isDateInTomorrow(card.nextReviewDate))
        #expect(!card.isTroubleCard)
    }

    @Test func troubleCardsQueryListsWorstFirst() throws {
        let deck = store.makeDeck(cards: [("a", "1"), ("b", "2"), ("c", "3")])
        let byFront = Dictionary(uniqueKeysWithValues: deck.cards.map { ($0.front, $0) })
        byFront["a"]!.lapseCount = 3
        byFront["b"]!.lapseCount = 5
        try store.context.save()

        let trouble = TroubleCardService.troubleCards(in: store.context)
        #expect(trouble.map(\.front) == ["b", "a"])
    }

    @Test func backfillRebuildsLapsesFromHistoryOnce() throws {
        UserDefaults.standard.removeObject(forKey: TroubleCardService.backfillKey)
        defer { UserDefaults.standard.set(true, forKey: TroubleCardService.backfillKey) }

        let card = store.makeDeck(cards: [("perro", "dog")]).cards[0]
        // miss (not a lapse), right, miss (lapse), right, miss (lapse)
        let ratings: [ReviewRating] = [.incorrect, .correct, .incorrect, .correct, .incorrect]
        for (i, rating) in ratings.enumerated() {
            store.addReview(rating, to: card, at: .noon(daysFromToday: -10 + i))
        }
        try store.context.save()

        TroubleCardService.backfillLapseCountsIfNeeded(in: store.context)
        #expect(card.lapseCount == 2)

        // A second run is a no-op even if the count has since changed.
        card.lapseCount = 9
        TroubleCardService.backfillLapseCountsIfNeeded(in: store.context)
        #expect(card.lapseCount == 9)
    }
}
