#if DEBUG
import Foundation
import SwiftData

/// Launch-argument hooks for the UI smoke tests in `MemoryMuttUITests/SmokeTests.swift`.
///
/// `-UITestEmptyStore` swaps in an empty in-memory store and clears saved settings, so
/// every test starts from a first launch and never touches real data. Two extras add
/// known content on top of that:
/// - `-UITestSeedDeck` adds "Smoke Deck", whose answers the tests know in advance.
/// - `-UITestTroubleCard` also marks one of its cards as a trouble card.
///
/// The whole file is `#if DEBUG`, so none of it ships in a Release build.
enum UITestData {

    static var isActive: Bool { arguments.contains("-UITestEmptyStore") }

    static let deckName = "Smoke Deck"

    /// Kept in sync with `SmokeTests.answers`.
    static let pairs = [
        ("uno", "one"), ("dos", "two"), ("tres", "three"),
        ("cuatro", "four"), ("cinco", "five"), ("seis", "six"),
    ]

    private static var arguments: [String] { ProcessInfo.processInfo.arguments }

    static func prepare(_ context: ModelContext) {
        if let bundleID = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: bundleID)
        }
        // Lapse backfill has nothing to do in an empty store; mark it done.
        UserDefaults.standard.set(true, forKey: TroubleCardService.backfillKey)

        guard arguments.contains("-UITestSeedDeck") || arguments.contains("-UITestTroubleCard") else { return }

        let deck = Deck(name: deckName, icon: "testtube.2")
        context.insert(deck)
        for (front, back) in pairs {
            let card = Card(front: front, back: back)
            card.deck = deck
            context.insert(card)
        }

        if arguments.contains("-UITestTroubleCard"), let card = deck.cards.first(where: { $0.front == "uno" }) {
            card.lapseCount = TroubleThresholds.lapses
            card.status = .learning
            let review = Review(rating: .correct, reviewedAt: Date().addingTimeInterval(-86_400))
            review.card = card
            context.insert(review)
        }

        try? context.save()
    }
}
#endif
