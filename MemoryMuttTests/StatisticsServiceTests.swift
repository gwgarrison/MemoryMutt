import Foundation
import Testing
@testable import MemoryMutt

@Suite("Statistics")
@MainActor
struct StatisticsServiceTests {

    /// A fresh in-memory store per test; Swift Testing makes a new suite instance each time.
    let store: TestStore

    init() throws {
        store = try TestStore()
    }

    private func reviewOnDays(_ days: [Int]) throws -> StatisticsService {
        let card = store.makeDeck(cards: [("q", "a")]).cards[0]
        for day in days { store.addReview(.correct, to: card, at: .noon(daysFromToday: day)) }
        try store.context.save()
        return StatisticsService(modelContext: store.context)
    }

    @Test func streakCountsConsecutiveDaysIncludingToday() throws {
        let stats = try reviewOnDays([0, -1, -2, -4])
        #expect(stats.currentStreak() == 3)
    }

    @Test func streakSurvivesUntilTodayIsStudied() throws {
        // Studied yesterday and the day before, not yet today: still a live 2-day streak.
        let stats = try reviewOnDays([-1, -2])
        #expect(stats.currentStreak() == 2)
    }

    @Test func streakResetsAfterAMissedDay() throws {
        let stats = try reviewOnDays([-2, -3])
        #expect(stats.currentStreak() == 0)
    }

    @Test func noHistoryMeansNoStreak() throws {
        #expect(StatisticsService(modelContext: store.context).currentStreak() == 0)
    }

    @Test func averageAccuracyIgnoresEmptySessions() throws {
        store.context.insert(StudySession(cardsStudied: 10, correctCount: 8))   // 80%
        store.context.insert(StudySession(cardsStudied: 4, correctCount: 2))    // 50%
        store.context.insert(StudySession(cardsStudied: 0, correctCount: 0))    // ignored
        try store.context.save()
        #expect(abs(StatisticsService(modelContext: store.context).averageAccuracy() - 65) < 0.01)
    }

    @Test func activityBucketsReviewsByDay() throws {
        let activity = try reviewOnDays([0, 0, -1, -6]).studyActivity(days: 7)
        let calendar = Calendar.current
        func count(_ day: Int) -> Int? { activity[calendar.startOfDay(for: .noon(daysFromToday: day))] }
        #expect(activity.count == 7)
        #expect(count(0) == 2)
        #expect(count(-1) == 1)
        #expect(count(-3) == 0)
        #expect(count(-6) == 1)
    }
}
