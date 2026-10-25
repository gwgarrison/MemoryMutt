import Foundation
import SwiftData
@testable import MemoryMutt

/// A throwaway in-memory store. Hold on to it for the whole test: the context dies
/// with its container.
@MainActor
struct TestStore {
    let container: ModelContainer
    var context: ModelContext { container.mainContext }

    init() throws {
        let schema = Schema([Deck.self, Card.self, StudySession.self, Review.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        container = try ModelContainer(for: schema, configurations: [configuration])
    }

    /// A deck holding one card per (front, back) pair.
    @discardableResult
    func makeDeck(_ name: String = "Test Deck", cards pairs: [(String, String)]) -> Deck {
        let deck = Deck(name: name)
        context.insert(deck)
        for (front, back) in pairs {
            let card = Card(front: front, back: back)
            card.deck = deck
            context.insert(card)
        }
        try? context.save()
        return deck
    }

    /// Record a review against a card at a given time, as the app would.
    @discardableResult
    func addReview(_ rating: ReviewRating, to card: Card, at date: Date = Date()) -> Review {
        let review = Review(rating: rating, reviewedAt: date)
        review.card = card
        context.insert(review)
        return review
    }
}

extension Date {
    /// Noon on the day `days` from today, so tests never straddle midnight.
    static func noon(daysFromToday days: Int) -> Date {
        let calendar = Calendar.current
        let today = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: Date())!
        return calendar.date(byAdding: .day, value: days, to: today)!
    }
}
