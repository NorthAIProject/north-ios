import Foundation
import NorthAPI
import Testing
@testable import khepri

/// The week as Plan lays it out, and what can be done with it.
@MainActor
struct WeekBoardTests {
    /// 28 December 2026 is a Monday; "today" is the Friday, in Lisbon.
    private let lisbon = TimeZone(identifier: "Europe/Lisbon") ?? .gmt
    private let friday = ISO8601DateFormatter().date(from: "2027-01-01T13:00:00Z") ?? .now

    private func session(_ weekday: String, _ date: String, _ state: String?, label: String? = nil, to: String? = nil) -> WeekSession {
        WeekSession(weekday: weekday, date: date, planId: "p", planName: "Base", dayIndex: 0, focus: "Upper A", exerciseCount: 7,
                    completed: state == "completed", isNext: false, label: label, state: state, movedTo: to)
    }

    private func board(_ sessions: [WeekSession], activities: [ActivitySession] = [], today: Date? = nil, zone: TimeZone? = nil) -> WeekBoard {
        WeekBoard(
            week: .init(weekStart: "2026-12-28", custom: false, weekVolume: .hold, days: [], sessions: sessions),
            activities: activities, today: today ?? friday, timeZone: zone ?? lisbon
        )
    }

    @Test func aWeekHasSevenDaysAndKnowsToday() {
        let week = board([])
        #expect(week.days.map(\.date).first == "2026-12-28")
        #expect(week.days.map(\.date).last == "2027-01-03")
        #expect(week.days.filter(\.isToday).map(\.weekday) == ["Friday"])
        #expect(week.openDays.map(\.weekday) == ["Friday", "Saturday", "Sunday"], "a day gone by takes nothing")
    }

    @Test func aMissedSessionStaysOnItsDay() {
        let week = board([session("Tuesday", "2026-12-29", "missed"), session("Friday", "2027-01-01", "planned")])
        #expect(week.missed.map(\.weekday) == ["Tuesday"])
        #expect(week.openDays.map(\.weekday) == ["Saturday", "Sunday"], "Friday has a session of its own")
    }

    @Test func aDayItsSessionLeftIsFreeAgain() {
        let week = board([
            session("Friday", "2027-01-01", "skipped"),
            session("Saturday", "2027-01-02", "moved", to: "Sunday"),
            session("Sunday", "2027-01-03", "planned"),
        ])
        #expect(week.openDays.map(\.weekday) == ["Friday", "Saturday"])
    }

    /// The account's day decides, not the phone's: 13:00 in Lisbon is already
    /// Saturday in Auckland.
    @Test func todayFollowsTheAccountsTimeZone() throws {
        let auckland = try #require(TimeZone(identifier: "Pacific/Auckland"))
        #expect(board([], zone: auckland).days.first(where: \.isToday)?.weekday == "Saturday")
    }

    @Test func anOlderServersWeekStillReads() {
        let week = WeekBoard(
            week: .init(weekStart: "2026-12-28", custom: false, weekVolume: .hold, days: [session("Friday", "2027-01-01", nil)]),
            today: friday, timeZone: lisbon
        )
        #expect(week.days[4].sessions.first?.sessionState == .planned)
    }

    @Test func aStateThisBuildDoesNotKnowReadsAsPlanned() {
        #expect(SessionState("postponed") == .planned)
        #expect(session("Friday", "2027-01-01", nil, label: "Upper").displayName == "Upper")
        #expect(session("Friday", "2027-01-01", nil).displayName == "Upper A")
    }

    @Test func theReceiptSaysOnlyWhatWasLogged() {
        #expect(SessionReceipt(sessionId: "s", minutes: 58, setsDone: 14, setsPlanned: 16, volumeKg: 5230).summary == "58 min · 14 of 16 sets")
        #expect(SessionReceipt(sessionId: "s", minutes: 45, setsDone: 0, setsPlanned: 16, volumeKg: 0).summary == "45 min")
    }

    @Test func movingASessionShowsTheWeekItMade() async {
        let service = FakeTraining()
        let store = TrainingStore(service: service, activity: FakeActivity(), reschedule: { _, _, _ in })
        await store.load()
        service.week = .init(weekStart: "2026-12-28", custom: true, weekVolume: .hold, days: [])
        #expect(await store.move("Tuesday", to: "Saturday"))
        #expect(service.changes == ["move Tuesday Saturday"])
        #expect(store.week?.custom == true)
    }

    @Test func aRefusedChangeSaysWhyAndKeepsTheWeek() async {
        let service = FakeTraining()
        let store = TrainingStore(service: service, activity: FakeActivity(), reschedule: { _, _, _ in })
        await store.load()
        service.refusal = "Saturday already has a session."
        #expect(await !store.move("Tuesday", to: "Saturday"))
        #expect(store.notice == "Saturday already has a session.")
        #expect(store.week != nil)
    }
}
