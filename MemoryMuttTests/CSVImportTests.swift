import Foundation
import Testing
@testable import MemoryMutt

@Suite("CSV import and export")
@MainActor
struct CSVImportTests {

    /// A fresh in-memory store per test; Swift Testing makes a new suite instance each time.
    let store: TestStore

    init() throws {
        store = try TestStore()
    }

    private func importing(_ content: String, hasHeader: Bool = true) throws -> CSVImportService.ImportResult {
        try CSVImportService(modelContext: store.context)
            .importCSV(content: content, deckName: "Imported", hasHeader: hasHeader)
    }

    private func cards(of result: CSVImportService.ImportResult) -> [Card] {
        (result.deck?.cards ?? []).sorted { $0.front < $1.front }
    }

    @Test(arguments: [",", ";", "\t", "|"])
    func detectsDelimiter(_ delimiter: String) throws {
        let csv = ["front\(delimiter)back", "uno\(delimiter)one", "dos\(delimiter)two"].joined(separator: "\n")
        let result = try importing(csv)
        #expect(result.cardsImported == 2)
        #expect(cards(of: result).map(\.back) == ["two", "one"])
    }

    @Test func handlesQuotedCommasEscapedQuotesAndNewlines() throws {
        let csv = #"""
        front,back
        "Washington, D.C.",capital
        say,"he said ""hi"""
        "two
        lines",multi
        """#
        let result = try importing(csv)
        let byFront = Dictionary(uniqueKeysWithValues: cards(of: result).map { ($0.front, $0.back) })
        #expect(byFront["Washington, D.C."] == "capital")
        #expect(byFront["say"] == "he said \"hi\"")
        #expect(byFront["two\nlines"] == "multi")
    }

    @Test func readsOptionalHintColumn() throws {
        let csv = "front,back,hint\nperro,dog,woof\ngato,cat,\n"
        let result = try importing(csv)
        let byFront = Dictionary(uniqueKeysWithValues: cards(of: result).map { ($0.front, $0) })
        #expect(byFront["perro"]?.hint == "woof")
        #expect(byFront["gato"]?.hint == nil)
    }

    @Test func handlesAccentsAndWindowsLineEndings() throws {
        let csv = "front,back\r\nárbol,tree\r\nniño,child\r\n"
        let result = try importing(csv)
        #expect(cards(of: result).map(\.front) == ["niño", "árbol"])
    }

    @Test func skipsRowsMissingAColumnOrValue() throws {
        let csv = "front,back\nonly-front\n,empty-front\nok,fine\n"
        let result = try importing(csv)
        #expect(result.cardsImported == 1)
        #expect(result.cardsSkipped == 2)
    }

    @Test func headerOnlyFileIsRejected() throws {
        #expect(throws: ImportError.self) { try importing("front,back\n") }
    }

    @Test func noHeaderKeepsFirstRow() throws {
        let result = try importing("uno,one\ndos,two", hasHeader: false)
        #expect(result.cardsImported == 2)
    }

    @Test func exportThenImportRoundTrips() throws {
        let deck = store.makeDeck(cards: [("Washington, D.C.", "capital"), ("say", "he said \"hi\""), ("árbol", "tree")])
        deck.cards.first { $0.front == "árbol" }?.hint = "has leaves"

        let service = CSVImportService(modelContext: store.context)
        let exported = service.exportCSV(deck: deck)
        let reimported = try service.importCSV(content: exported, deckName: "Round trip")

        let original = deck.cards.map { [$0.front, $0.back, $0.hint ?? ""] }.sorted { $0[0] < $1[0] }
        let roundTripped = (reimported.deck?.cards ?? []).map { [$0.front, $0.back, $0.hint ?? ""] }.sorted { $0[0] < $1[0] }
        #expect(roundTripped == original)
    }
}
