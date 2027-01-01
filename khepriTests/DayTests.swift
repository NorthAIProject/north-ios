import Foundation
import NorthAPI
import NorthKit
import Testing
@testable import khepri

private func response(date: String = "2026-09-26", isToday: Bool = true) -> DayResponse {
    let now = Date(timeIntervalSince1970: 1_790_444_760) // 2026-09-26 14:46 UTC
    let hour: (Double) -> Date = { now.addingTimeInterval($0 * 3600) }
    return DayResponse(
        date: date, isToday: isToday, now: now,
        vitals: .init(energyPercent: 32, daylightMinutes: 84),
        food: .init(calories: 1750, proteinG: 80, carbG: 110, fatG: 90, goal: .init(calories: 2200, proteinG: 160, carbG: 220, fatG: 60)),
        water: .init(totalMl: 1550, targetMl: 2500),
        activity: .init(move: .init(value: 250, goal: 500, percent: 50),
                        exercise: .init(value: 62, goal: 30, percent: 207),
                        stand: .init(value: 0, goal: 12, percent: 0)),
        sleep: .init(totalMinutes: 433, stages: .init(additionalProperties: ["deep": 60]),
                     blocks: [.init(stage: .core, start: hour(-10), end: hour(-9)),
                              .init(stage: .awake, start: hour(-9), end: hour(-8))],
                     source: "apple_health"),
        workouts: .init(count: 0, minutes: 0, calories: 0, labels: []),
        body: .init(soreness: []),
        streak: 9,
        level: 2,
        caffeine: .init(totalMg: 100, activeMg: 72, limitMg: 400, afterCutoff: false),
        nutrients: .init(covered: ["omega3"], missing: ["iron"], total: 2),
        milestones: [],
        timeline: [.init(kind: "food", at: hour(-1), title: "Lunch", icon: "utensils"),
                   .init(kind: "hydration", at: hour(1), title: "Water", icon: "droplet")],
        markers: [.init(kind: "kitchen_closes", label: "Kitchen closes", at: hour(5), passed: false)]
    )
}

func liveDay(date: String = "2026-09-26", isToday: Bool = true, waterMl: Int = 0, status: String = "none") -> DaySnapshot {
    DaySnapshot(
        date: date, isToday: isToday, now: .now, summary: isToday ? "Still to log: water." : "", coachPrompts: [],
        workout: .init(status: status, exerciseCount: 0, lighter: false),
        finished: .init(count: 0, minutes: 0, calories: 0, labels: []),
        nutrition: .init(logged: false, entries: 0, calories: 0, proteinG: 0, carbG: 0, fatG: 0),
        water: .init(totalMl: waterMl, targetMl: 2000, incrementMl: 250),
        habits: [], consistency: .init(checkInStreak: 0, sessionsDone: 0, sessionsPlanned: 0)
    )
}

@MainActor
final class FakeDayService: DayServicing {
    private(set) var asked: [String?] = []
    var fail = false
    /// What the server has counted so far.
    var waterMl = 0
    /// Runs while a live answer is on its way.
    var duringLive: (() async -> Void)?

    func live(_ date: String?) async throws -> DaySnapshot {
        if fail { throw URLError(.notConnectedToInternet) }
        let answer = liveDay(date: date ?? "2026-09-26", isToday: date == nil, waterMl: waterMl)
        await duringLive?()
        return answer
    }

    func day(_ date: String?) async throws -> DayResponse {
        asked.append(date)
        if fail { throw URLError(.notConnectedToInternet) }
        return response(date: date ?? "2026-09-26", isToday: date == nil)
    }

    func failNext() { fail = true }

    func trends() async throws -> DayTrends {
        DayTrends(series: [], fasts: [])
    }

    func bodyMap(days: Int) async throws -> BodyMap {
        BodyMap(days: days, lastSessionOn: "2026-09-25", muscles: [.init(id: "quads", intensity: 0.6, lastTrainedOn: "2026-09-25")])
    }

    func bodyShape() async throws -> BodyShape {
        BodyShape(waist: 0.4)
    }

    func sorenessFigure() async throws -> [String: [String]]? {
        ["quads": ["quads"], "knees": []]
    }

    func sorenessHistory(days: Int) async throws -> SorenessHistory {
        SorenessHistory(days: days, to: "2026-09-26", entries: [.init(date: "2026-09-25", region: "quads", severity: 2)])
    }
}

@MainActor
struct DayStoreTests {
    @Test func todayAsksWithoutADateAndSteppingSendsOne() async throws {
        let service = FakeDayService()
        let store = DayStore(service: service)
        await store.load()
        #expect(store.isToday)

        await store.step(-1)
        let yesterday = try #require(Calendar.current.date(byAdding: .day, value: -1, to: Calendar.current.startOfDay(for: .now)))
        #expect(await service.asked == [nil, CalendarDay.string(from: yesterday)])
        #expect(!store.isToday)

        await store.step(1)
        #expect(await service.asked.last == .some(nil), "stepping back onto today follows today again")
    }

    @Test func aFailedRefreshKeepsTheDayOnScreen() async {
        let service = FakeDayService()
        let store = DayStore(service: service)
        await store.load()
        await service.failNext()
        await store.load()
        #expect(store.day != nil)
        #expect(store.error == nil)
    }

    @Test func aFailedFirstLoadSaysWhy() async {
        let service = FakeDayService()
        await service.failNext()
        let store = DayStore(service: service)
        await store.load()
        #expect(store.day == nil)
        #expect(store.error != nil)
    }
}

struct DayMathTests {
    @Test func ringsCapAtFullAndReadEmptyWithoutAGoal() {
        let day = response()
        let rings = DayMath.activityRings(day.activity)
        #expect(rings.map(\.fraction) == [0.5, 1, 0])
        #expect(DayMath.fraction(10, 0) == 0)
    }

    @Test func theTimelineReadsLatestFirstWithNowAndMarkersInPlace() {
        let rows = DayMath.timeline(response())
        let ids = rows.map(\.id)
        #expect(ids == ["m0", "e1", "now", "e0"])
        #expect(DayMath.timeline(response(isToday: false)).allSatisfy { $0.id != "now" })
    }

    @Test func aRunningFastShadesTheRowsItCovers() {
        var day = response()
        day.fast = .init(startedAt: day.now.addingTimeInterval(-2 * 3600), targetHours: 16, elapsedMinutes: 120, phase: .fasting, fraction: 0.125)
        let rows = DayMath.timeline(day)
        #expect(rows.contains { $0.id == "b0s" }, "the fast's start is a row")
        #expect(!rows.contains { $0.id == "b0e" }, "a running fast has no end row")
        #expect(rows.first { $0.id == "e0" }?.bands.first?.kind == "fast", "lunch an hour ago falls inside the fast")
        #expect(rows.first { $0.id == "e1" }?.bands.isEmpty == true, "water an hour from now is after it")
    }

    @Test func theHypnogramSpansTheNight() throws {
        let blocks = DayMath.hypnogram(try #require(response().sleep))
        #expect(blocks.map(\.start) == [0, 0.5])
        #expect(blocks.map(\.width) == [0.5, 0.5])
        #expect(blocks.map(\.row) == [2, 0], "core sits two rows down, awake on top")
    }

    @Test func durationsReadLikeTheWeb() {
        #expect(DayMath.duration(433) == "7h 13m")
        #expect(DayMath.duration(45) == "45m")
    }
}

@MainActor
final class RecordingActions: DayActing {
    private(set) var calls: [String] = []
    var onWater: ((Int) async throws -> Void)?
    func logWater(_ ml: Int) async throws {
        try await onWater?(ml)
        calls.append("water \(ml)")
    }
    func logSleep(_ request: Components.Schemas.SleepRequest) async throws { calls.append("sleep \(request.durationMinutes)") }
    func setHabit(id: String, done: Bool) async throws { calls.append("habit \(id) \(done)") }
    func logCaffeine(preset: String) async throws { calls.append("caffeine \(preset)") }
    func logCaffeine(mg: Int, label: String?) async throws { calls.append("caffeine \(mg) \(label ?? "")") }
    func logSupplement(preset: String, count: Int) async throws { calls.append("supplement \(preset) \(count)") }
    func startFast(hours: Int) async throws { calls.append("fast \(hours)") }
    func stopFast() async throws { throw URLError(.badServerResponse) }
    func setScreenTime(minutes: Int) async throws { calls.append("screen \(minutes)") }
    func setSoreness(region: String, severity: Int) async throws { calls.append("sore \(region) \(severity)") }
    func clearSoreness(region: String) async throws { calls.append("clear \(region)") }
    func recordBloodPressure(systolic: Int, diastolic: Int) async throws { calls.append("bp \(systolic)/\(diastolic)") }
    func setTargetWeight(_ kg: Double?) async throws { calls.append("target \(kg ?? 0)") }
    func createTracker(name: String, lastDone: Date?) async throws { calls.append("tracker \(name)") }
    func trackerDone(id: String) async throws { calls.append("done \(id)") }
}

@MainActor
struct DayActionTests {
    @Test func aWriteReloadsTheDay() async {
        let service = FakeDayService()
        let actions = RecordingActions()
        let store = DayStore(service: service, actions: actions)
        await store.perform { try await $0.logCaffeine(preset: "coffee") }
        #expect(await actions.calls == ["caffeine coffee"])
        #expect(await service.asked.count == 1, "the day reloads after the write")
        #expect(store.actionError == nil)
        #expect(store.writes == 1, "Today refreshes its snapshot on each write")
    }

    @Test func aFailedWriteSaysWhyAndStillReloads() async {
        let service = FakeDayService()
        let store = DayStore(service: service, actions: RecordingActions())
        await store.perform { try await $0.stopFast() }
        #expect(store.actionError != nil)
        #expect(await service.asked.count == 1)
        #expect(store.writes == 0, "nothing changed, so nothing else reloads")
    }
}

@MainActor
struct WaterTests {
    /// Three quick taps: each is on the tile at once, none is lost when the
    /// answers come back, and the day is read after the last.
    @Test func quickTapsAddUp() async {
        let service = FakeDayService(), actions = RecordingActions()
        let store = DayStore(service: service, actions: actions)
        await store.load()
        var taps: [Task<Void, Never>] = []
        actions.onWater = { ml in
            if taps.count < 3 { taps.append(Task { await store.drinkWater() }); await Task.yield() }
            service.waterMl += ml
        }
        await store.drinkWater()
        for tap in taps { await tap.value }
        #expect(actions.calls.count == 4)
        #expect(store.waterMl == 1000)
        #expect(service.waterMl == 1000)
    }

    @Test func theTileMovesBeforeTheServerAnswers() async {
        let service = FakeDayService(), actions = RecordingActions()
        let store = DayStore(service: service, actions: actions)
        await store.load()
        var shown = 0
        actions.onWater = { ml in
            shown = store.waterMl
            service.waterMl += ml
        }
        await store.drinkWater()
        #expect(shown == 250)
        #expect(store.waterMl == 250)
        #expect(store.writes == 1)
    }

    @Test func aRefusedTapGoesBack() async {
        let service = FakeDayService(), actions = RecordingActions()
        service.waterMl = 500
        let store = DayStore(service: service, actions: actions)
        await store.load()
        actions.onWater = { _ in throw URLError(.notConnectedToInternet) }
        await store.drinkWater()
        #expect(store.waterMl == 500)
        #expect(store.actionError != nil)
        #expect(store.writes == 0)
    }

    /// Yesterday's name over today's numbers would be worse than an error.
    @Test func aDayThatDidNotLoadShowsNoOtherDaysNumbers() async {
        let service = FakeDayService()
        let store = DayStore(service: service)
        await store.load()
        service.failNext()
        await store.step(-1)
        #expect(store.live == nil)
        #expect(store.day == nil)
        #expect(store.error != nil)
    }

    /// Two loads of the same day: the one asked last is the one that counts.
    @Test func aSlowLoadDoesNotReplaceANewerOne() async {
        let service = FakeDayService()
        let store = DayStore(service: service)
        service.duringLive = {
            service.duringLive = nil
            service.waterMl = 500
            await store.load()
        }
        await store.load()
        #expect(store.live?.water.totalMl == 500)
    }

    /// Today is the account's: on Kiritimati it is often tomorrow already.
    @Test(arguments: ["Pacific/Kiritimati", "Pacific/Pago_Pago"])
    func steppingStartsFromTheAccountsToday(_ name: String) async throws {
        let zone = try #require(TimeZone(identifier: name))
        let service = FakeDayService()
        let store = DayStore(service: service, timeZone: { zone })
        await store.step(-1)
        var account = Calendar(identifier: .gregorian)
        account.timeZone = zone
        let parts = account.dateComponents([.year, .month, .day], from: try #require(account.date(byAdding: .day, value: -1, to: .now)))
        let expected = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        #expect(service.asked == [expected])
        #expect(store.isYesterday)
        await store.step(1)
        #expect(service.asked.last == .some(nil))
    }

    /// An answer for the day just left must not land on the one now showing.
    @Test func aLateAnswerForAnotherDateIsDropped() async {
        let service = FakeDayService()
        let store = DayStore(service: service)
        await store.load()
        service.duringLive = {
            service.duringLive = nil
            await store.goToToday()
        }
        await store.step(-1)
        #expect(store.isToday)
        #expect(store.live?.isToday == true)
    }
}

struct DayNamesTests {
    @Test func everyRegionTheServerKnowsHasAName() {
        let server = ["neck", "shoulders", "chest", "upper_back", "lower_back", "abs", "biceps", "triceps",
                      "forearms", "hips", "glutes", "quads", "hamstrings", "knees", "calves", "feet"]
        #expect(DayMath.regions.map(\.key) == server)
        #expect(DayMath.clock(766) == "12:46")
        #expect(DayMath.nutrientName("omega3") == "Omega-3")
    }
}
