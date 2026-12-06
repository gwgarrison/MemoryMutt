import Foundation
import Testing
@testable import MemoryMutt

@Suite("SM-2 scheduling")
struct SM2AlgorithmTests {

    private func next(_ status: CardStatus, interval: Int, ease: Double = 2.5, _ rating: ReviewRating) -> (easeFactor: Double, interval: Int, nextReviewDate: Date, status: CardStatus) {
        SM2Algorithm.calculateNextReview(currentEaseFactor: ease, currentInterval: interval, currentStatus: status, rating: rating)
    }

    @Test func newCardAnsweredCorrectlyStartsLearningTomorrow() {
        let result = next(.new, interval: 0, .correct)
        #expect(result.status == .learning)
        #expect(result.interval == 1)
        #expect(Calendar.current.isDateInTomorrow(result.nextReviewDate))
    }

    @Test func correctAnswerKeepsEaseFactor() {
        // Quality 4 leaves EF unchanged: 0.1 - 1 * (0.08 + 0.02) = 0.
        #expect(abs(next(.review, interval: 10, ease: 2.2, .correct).easeFactor - 2.2) < 0.0001)
    }

    @Test func missResetsProgressAndIsDueNow() {
        let result = next(.review, interval: 30, .incorrect)
        #expect(result.interval == 0)
        #expect(result.status == .learning)
        #expect(result.nextReviewDate.timeIntervalSinceNow <= 1)
        #expect(result.easeFactor < 2.5)
    }

    @Test func easeFactorNeverDropsBelowFloor() {
        var ease = SM2Algorithm.defaultEaseFactor
        for _ in 0..<20 {
            ease = next(.learning, interval: 0, ease: ease, .incorrect).easeFactor
        }
        #expect(ease == SM2Algorithm.minimumEaseFactor)
    }

    @Test func learningLadderGoesOneThenSixThenMultiplies() {
        #expect(next(.learning, interval: 0, .correct).interval == 1)
        #expect(next(.learning, interval: 1, .correct).interval == 6)
        #expect(next(.learning, interval: 6, ease: 2.5, .correct).interval == 15)
    }

    @Test func graduatesToReviewAtTwentyOneDays() {
        let short = next(.learning, interval: 8, ease: 2.5, .correct)   // 8 * 2.5 = 20 days
        #expect(short.interval == 20)
        #expect(short.status == .learning)
        #expect(next(.learning, interval: 9, ease: 2.5, .correct).status == .review)     // 22 days
    }

    @Test func masteredAtSixtyDays() {
        #expect(next(.review, interval: 23, ease: 2.5, .correct).status == .review)      // 57
        #expect(next(.review, interval: 24, ease: 2.5, .correct).status == .mastered)    // 60
        #expect(next(.mastered, interval: 60, ease: 2.5, .correct).status == .mastered)
    }

    @Test func nextReviewDateIsIntervalDaysAway() {
        let result = next(.review, interval: 10, ease: 2.5, .correct)
        let expected = Calendar.current.date(byAdding: .day, value: result.interval, to: Date())!
        #expect(abs(result.nextReviewDate.timeIntervalSince(expected)) < 5)
    }
}
