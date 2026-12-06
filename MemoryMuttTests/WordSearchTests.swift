import Foundation
import SwiftData
import Testing
@testable import MemoryMutt

/// Deterministic RNG so a failing grid can be reproduced from its seed.
struct SeededRNG: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

@Suite("Word search puzzle")
struct WordSearchPuzzleTests {

    private typealias Position = WordSearchPuzzle.Position

    // MARK: - Searchable form

    @Test(arguments: [
        ("one", "ONE"),
        ("the (masc.)", "THE"),
        ("his / her / your / their", "HIS"),
        ("São Tomé", "SAOTOME"),
        ("Washington", "WASHINGTON"),
        ("Jefferson City", "JEFFERSON"),            // 13 letters: falls back to the longest word
        ("George Washington", "WASHINGTON"),
        ("Sri Jayawardenapura Kotte", ""),          // even the longest word is too long
        ("16", ""),
        ("a", ""),
        ("🐶", ""),
    ])
    func searchableForm(answer: String, expected: String) {
        #expect(WordSearchPuzzle.searchableForm(of: answer) == expected)
    }

    // MARK: - Generation

    private let tenWords = ["MONTGOMERY", "JUNEAU", "PHOENIX", "DENVER", "BOSTON",
                            "AUSTIN", "SALEM", "DOVER", "ALBANY", "RALEIGH"]

    @Test(arguments: 0..<50)
    func hidesEveryWordWhereItClaimsToBe(seed: Int) throws {
        var rng = SeededRNG(seed: UInt64(seed))
        let puzzle = try #require(WordSearchPuzzle.generate(words: tenWords, using: &rng))

        #expect(puzzle.size == 10)   // MONTGOMERY is the longest word
        #expect(puzzle.grid.count == puzzle.size)
        #expect(puzzle.grid.allSatisfy { $0.count == puzzle.size && $0.allSatisfy(\.isLetter) })
        // Ten words in a 10×10 grid should nearly always all fit.
        #expect(puzzle.placements.count >= 9)

        for placement in puzzle.placements {
            #expect(String(placement.cells.map(puzzle.letter(at:))) == placement.word)
            #expect(puzzle.line(from: placement.cells.first!, toward: placement.cells.last!) == placement.cells)
            #expect(puzzle.word(spelledBy: placement.cells) == placement.word)
        }
    }

    @Test func gridIsSizedForTheLongestWordWithinLimits() throws {
        #expect(try #require(WordSearchPuzzle.generate(words: ["OF", "TO"])).size == WordSearchPuzzle.minSize)
        #expect(try #require(WordSearchPuzzle.generate(words: ["WASHINGTON"])).size == 10)
        #expect(WordSearchPuzzle.generate(words: []) == nil)
        #expect(WordSearchPuzzle.generate(words: ["", "JEFFERSONCITY"]) == nil)
    }

    @Test func skipsRepeatedAndOversizedWordsKeepingOrder() throws {
        let puzzle = try #require(WordSearchPuzzle.generate(words: ["PARIS", "PARIS", "ABCDEFGHIJKLMNOP", "ROME"]))
        #expect(puzzle.placements.map(\.word) == ["PARIS", "ROME"])
    }

    @Test func nonLatinWordsFillFromTheirOwnLetters() throws {
        let puzzle = try #require(WordSearchPuzzle.generate(words: ["ПРИВЕТ"]))
        let letters = Set("ПРИВЕТ")
        #expect(puzzle.grid.joined().allSatisfy { letters.contains($0) })
    }

    // MARK: - Selection

    private let fixed = WordSearchPuzzle(
        size: 3,
        grid: [Array("CAT"), Array("XOX"), Array("DOG")],
        placements: [
            .init(word: "CAT", cells: [.init(row: 0, col: 0), .init(row: 0, col: 1), .init(row: 0, col: 2)]),
            .init(word: "DOG", cells: [.init(row: 2, col: 0), .init(row: 2, col: 1), .init(row: 2, col: 2)]),
        ]
    )

    @Test func findsWordsSelectedInEitherDirection() {
        #expect(fixed.word(spelledBy: fixed.line(from: Position(row: 0, col: 0), toward: Position(row: 0, col: 2))) == "CAT")
        #expect(fixed.word(spelledBy: fixed.line(from: Position(row: 0, col: 2), toward: Position(row: 0, col: 0))) == "CAT")
        #expect(fixed.word(spelledBy: fixed.line(from: Position(row: 2, col: 2), toward: Position(row: 2, col: 0))) == "DOG")
    }

    @Test func ignoresSelectionsThatSpellNothing() {
        #expect(fixed.word(spelledBy: [Position(row: 0, col: 0)]) == nil)
        #expect(fixed.word(spelledBy: fixed.line(from: Position(row: 0, col: 0), toward: Position(row: 2, col: 0))) == nil)
    }

    @Test func snapsOffAxisDragsToTheNearestDirection() {
        // A drag to (2, 1) is closer to the diagonal than to straight down.
        let cells = fixed.line(from: Position(row: 0, col: 0), toward: Position(row: 2, col: 1))
        #expect(cells == [Position(row: 0, col: 0), Position(row: 1, col: 1), Position(row: 2, col: 2)])
        // Dragging past the edge is clipped to the grid.
        let clipped = fixed.line(from: Position(row: 1, col: 1), toward: Position(row: 1, col: 4))
        #expect(clipped == [Position(row: 1, col: 1), Position(row: 1, col: 2)])
    }
}

@Suite("Word search sessions")
@MainActor
struct WordSearchSessionTests {

    let store: TestStore

    init() throws {
        store = try TestStore()
    }

    private func manager() -> StudySessionManager {
        let manager = StudySessionManager()
        manager.setModelContext(store.context)
        return manager
    }

    private let spanish = [("uno", "one"), ("dos", "two"), ("tres", "three"), ("cuatro", "four"),
                           ("cinco", "five"), ("seis", "six")]

    @Test func oneGridHoldsEveryQueuedCard() throws {
        let deck = store.makeDeck(cards: spanish)
        let session = manager()
        session.startSession(deck: deck, cardLimit: 10, mode: .wordSearch)

        let game = try #require(session.wordSearchGame)
        #expect(session.cardQueue.count == 6)
        #expect(Set(game.entries.map(\.cardId)) == Set(session.cardQueue.map(\.id)))
        #expect(Set(game.puzzle.placements.map(\.word)) == Set(game.entries.map(\.word)))
        for entry in game.entries {
            let card = try #require(deck.cards.first { $0.id == entry.cardId })
            #expect(entry.clue == card.front)
            #expect(entry.word == card.back.uppercased())
        }
    }

    @Test func neverHidesMoreThanTenCards() throws {
        let deck = store.makeDeck(cards: (1...20).map { ("q\($0)", "word" + String(UnicodeScalar(UInt8(96 + $0)))) })
        let session = manager()
        session.startSession(deck: deck, cardLimit: 50, newCardsLimit: 50, mode: .wordSearch)
        #expect(session.cardQueue.count <= WordSearchPuzzle.maxWords)
        #expect(session.cardQueue.count >= 8)
    }

    @Test func skipsCardsThatRepeatAnAnswerOrCannotBeSearched() throws {
        let deck = store.makeDeck(cards: [("el", "the (masc.)"), ("la", "the (fem.)"), ("perro", "🐶"), ("gato", "cat")])
        let session = manager()
        session.startSession(deck: deck, cardLimit: 10, mode: .wordSearch)
        let words = try #require(session.wordSearchGame).entries.map(\.word)
        #expect(words.sorted() == ["CAT", "THE"])
    }

    @Test func numericAnswersAreFlippedSoTheNameIsSearched() throws {
        let deck = store.makeDeck(cards: [("George Washington", "1"), ("John Adams", "2"), ("Thomas Jefferson", "3")])
        let session = manager()
        session.startSession(deck: deck, cardLimit: 10, mode: .wordSearch)

        let game = try #require(session.wordSearchGame)
        #expect(Set(game.entries.map(\.clue)) == ["1", "2", "3"])
        #expect(Set(game.entries.map(\.word)) == ["WASHINGTON", "JOHNADAMS", "JEFFERSON"])
        #expect(Set(game.entries.map(\.answer)) == ["George Washington", "John Adams", "Thomas Jefferson"])
    }

    @Test func foundCardsScoreCorrectAndTheRestIncorrect() throws {
        let deck = store.makeDeck(cards: spanish)
        let session = manager()
        session.startSession(deck: deck, cardLimit: 10, mode: .wordSearch)
        let found = Set(session.cardQueue.prefix(4).map(\.id))

        session.recordWordSearchResults(found: found)

        let record = try #require(session.currentSession)
        #expect(!session.isSessionActive)
        #expect(record.cardsStudied == 6)
        #expect(record.correctCount == 4)
        for card in deck.cards {
            #expect(card.reviews.count == 1)
            #expect(card.reviews.first?.rating == (found.contains(card.id) ? .correct : .incorrect))
        }
    }
}
