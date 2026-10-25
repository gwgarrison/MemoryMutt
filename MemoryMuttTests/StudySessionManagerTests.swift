import Foundation
import SwiftData
import Testing
@testable import MemoryMutt

@Suite("Study sessions")
@MainActor
struct StudySessionManagerTests {

    /// A fresh in-memory store per test; Swift Testing makes a new suite instance each time.
    let store: TestStore

    init() throws {
        store = try TestStore()
    }

    private func manager() -> StudySessionManager {
        let manager = StudySessionManager()
        manager.setModelContext(store.context)
        return manager
    }

    private func numberedDeck(count: Int) -> Deck {
        store.makeDeck(cards: (1...count).map { ("q\($0)", "a\($0)") })
    }

    // MARK: - Queue

    @Test func respectsNewCardLimitEvenWithRoomToSpare() throws {
        let deck = numberedDeck(count: 30)
        let session = manager()
        session.startSession(deck: deck, cardLimit: 20, newCardsLimit: 5, mode: .flashcard)
        #expect(session.cardQueue.count == 5)
        #expect(session.currentSession?.cardsNew == 5)
    }

    @Test func topsUpWithLearningCardsThatAreNotDueYet() throws {
        let deck = numberedDeck(count: 10)
        for card in deck.cards.prefix(4) { card.status = .learning; card.nextReviewDate = .noon(daysFromToday: 3) }
        let session = manager()
        session.startSession(deck: deck, cardLimit: 20, newCardsLimit: 2, mode: .flashcard)
        #expect(session.cardQueue.count == 6)   // 2 new + 4 learning top-ups
        #expect(session.cardQueue.filter { $0.status == .new }.count == 2)
    }

    @Test func sessionNeverExceedsCardLimit() throws {
        let deck = numberedDeck(count: 30)
        let session = manager()
        session.startSession(deck: deck, cardLimit: 5, newCardsLimit: 20, mode: .flashcard)
        #expect(session.cardQueue.count == 5)
    }

    @Test func doesNotTopUpWithMasteredCards() throws {
        let deck = numberedDeck(count: 6)
        for card in deck.cards { card.status = .mastered; card.nextReviewDate = .noon(daysFromToday: 30) }
        let session = manager()
        session.startSession(deck: deck, cardLimit: 20, mode: .flashcard)
        #expect(session.cardQueue.isEmpty)
    }

    @Test func recordReviewWritesReviewAndAdvances() throws {
        let deck = numberedDeck(count: 3)
        let session = manager()
        session.startSession(deck: deck, cardLimit: 3, mode: .flashcard)
        let card = try #require(session.currentCard)

        session.recordReview(rating: .correct)

        #expect(card.reviews.count == 1)
        #expect(card.status == .learning)
        #expect(session.currentCardIndex == 1)
        #expect(session.currentSession?.correctCount == 1)
    }

    @Test func missedCardIsRetriedAtMostTwice() throws {
        let deck = numberedDeck(count: 1)
        let session = manager()
        session.startSession(deck: deck, cardLimit: 1, mode: .flashcard)
        for _ in 0..<3 { session.recordReview(rating: .incorrect) }
        #expect(!session.isSessionActive)
        #expect(session.currentSession?.cardsStudied == 3)
    }

    @Test func sessionEndsWhenQueueIsDone() throws {
        let deck = numberedDeck(count: 2)
        let session = manager()
        session.startSession(deck: deck, cardLimit: 2, mode: .flashcard)
        session.recordReview(rating: .correct)
        session.recordReview(rating: .correct)
        #expect(!session.isSessionActive)
        #expect(session.currentSession?.endTime != nil)
    }

    // MARK: - Choices

    @Test func multipleChoiceHasFourDistinctOptionsIncludingTheAnswer() throws {
        let deck = numberedDeck(count: 10)
        let session = manager()
        session.startSession(deck: deck, cardLimit: 10, mode: .multipleChoice)
        for _ in 0..<10 {
            let answer = try #require(session.correctAnswer)
            #expect(session.currentChoices.count == 4)
            #expect(Set(session.currentChoices).count == 4)
            #expect(session.currentChoices.contains(answer))
            session.recordReview(rating: .correct)
        }
    }

    /// Vocabulary decks repeat answers. Duplicates must not show twice, and in reversed
    /// mode another card meaning the same thing must not appear as a "wrong" option.
    @Test func choicesSkipDuplicateAndEquallyCorrectAnswers() throws {
        let deck = store.makeDeck(cards: [
            ("mano", "hand"), ("la mano", "hand"), ("palma", "hand"),
            ("mismo", "same"), ("igual", "same"),
            ("perro", "dog"), ("gato", "cat"), ("casa", "house"),
        ])
        let session = manager()
        let mano = try #require(deck.cards.first { $0.front == "mano" })

        session.isReversed = false
        let forward = session.distractorAnswers(for: mano, from: deck.cards.filter { $0 !== mano })
        #expect(Set(forward).count == forward.count)
        #expect(!forward.contains("hand"))

        session.isReversed = true
        let reversed = session.distractorAnswers(for: mano, from: deck.cards.filter { $0 !== mano })
        #expect(!reversed.contains("la mano"))
        #expect(!reversed.contains("palma"))
        #expect(Set(reversed).isSubset(of: ["mismo", "igual", "perro", "gato", "casa"]))
    }

    @Test func trueFalseNeverShowsACorrectAnswerAsFalse() throws {
        let deck = store.makeDeck(cards: [("mano", "hand"), ("la mano", "hand"), ("perro", "dog"), ("gato", "cat")])
        let session = manager()
        var sawTrue = false, sawFalse = false
        for _ in 0..<60 {
            session.startSession(deck: deck, cardLimit: 4, reversed: true, mode: .trueFalse)
            let card = try #require(session.currentCard)
            if session.trueFalseIsTrue {
                sawTrue = true
                #expect(session.trueFalseDisplayedAnswer == card.front)
            } else {
                sawFalse = true
                let rightAnswers = Set(deck.cards.filter { $0.back == card.back }.map(\.front))
                #expect(!rightAnswers.contains(session.trueFalseDisplayedAnswer))
            }
        }
        #expect(sawTrue && sawFalse)
    }

    // MARK: - Rescue Round

    @Test func rescueNeedsRecognitionThenRecall() throws {
        let deck = numberedDeck(count: 6)
        let card = deck.cards[0]
        card.lapseCount = 3
        let session = manager()
        session.startRescueSession(cards: [card], deck: deck, distractorPool: deck.cards)

        #expect(session.rescuePhase == .recognition)
        #expect(session.currentChoices.count == 4)
        session.recordRescueAnswer(correct: true)
        #expect(session.rescuePhase == .recall)
        #expect(session.isSessionActive)

        session.recordRescueAnswer(correct: true)
        #expect(session.rescuedCount == 1)
        #expect(!session.isSessionActive)
        #expect(card.lapseCount == 0)
    }

    @Test func rescueMissGoesBackToRecognitionAndOffersAHint() throws {
        let deck = numberedDeck(count: 6)
        let card = deck.cards[0]
        card.lapseCount = 3
        let session = manager()
        session.startRescueSession(cards: [card], deck: deck, distractorPool: deck.cards)

        session.recordRescueAnswer(correct: true)   // → recall
        session.recordRescueAnswer(correct: false)  // miss → back to recognition
        #expect(session.rescuePhase == .recognition)
        #expect(session.cardNeedingHint === card)
        #expect(card.lapseCount == 3)
    }

    @Test func stubbornCardIsReleasedSoTheRoundEnds() throws {
        let deck = numberedDeck(count: 6)
        let card = deck.cards[0]
        card.lapseCount = 3
        let session = manager()
        session.startRescueSession(cards: [card], deck: deck, distractorPool: deck.cards)
        for _ in 0..<6 { session.recordRescueAnswer(correct: false) }
        #expect(session.releasedCount == 1)
        #expect(!session.isSessionActive)
    }
}
