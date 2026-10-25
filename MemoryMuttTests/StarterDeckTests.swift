import Foundation
import SwiftData
import Testing
@testable import MemoryMutt

@Suite("Starter decks")
@MainActor
struct StarterDeckTests {

    /// A fresh in-memory store per test; Swift Testing makes a new suite instance each time.
    let store: TestStore

    init() throws {
        store = try TestStore()
    }

    @Test(arguments: StarterDeckService.availableDecks.map(\.id))
    func installsAdvertisedCardCount(_ id: String) throws {
        let info = try #require(StarterDeckService.availableDecks.first { $0.id == id })
        try StarterDeckService.installDeck(info, modelContext: store.context)

        let deck = try #require(try store.context.fetch(FetchDescriptor<Deck>()).first)
        // The Starter Decks list shows `cardCount` before install; it must match reality.
        #expect(deck.cards.count == info.cardCount, "\(info.name) advertises \(info.cardCount) cards")
        #expect(deck.cards.allSatisfy { !$0.front.isEmpty && !$0.back.isEmpty })
        #expect(deck.cards.allSatisfy { $0.status == .new && $0.isDue })
    }

    /// The installer splits rows on bare commas, so bundled data must not need quoting.
    @Test(arguments: StarterDeckService.availableDecks.map(\.csvFileName))
    func bundledCSVNeedsNoQuoting(_ fileName: String) throws {
        let url = try #require(Bundle.main.url(forResource: fileName, withExtension: "csv"))
        let lines = try String(contentsOf: url, encoding: .utf8)
            .split(whereSeparator: \.isNewline)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        for line in lines {
            #expect(!line.contains("\""), "\(fileName): \(line)")
            #expect(line.filter { $0 == "," }.count == 1, "\(fileName): \(line)")
        }
    }

    @Test func installedDeckIsRecognisedAsInstalled() throws {
        let info = StarterDeckService.availableDecks[0]
        #expect(!StarterDeckService.isInstalled(info, existingDecks: []))
        try StarterDeckService.installDeck(info, modelContext: store.context)
        let decks = try store.context.fetch(FetchDescriptor<Deck>())
        #expect(StarterDeckService.isInstalled(info, existingDecks: decks))
    }
}
