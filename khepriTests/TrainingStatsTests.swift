import Foundation
import NorthAPI
import Testing
@testable import khepri

/// The server's own golden responses, read from NorthKit's contract folder.
private func golden<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
    let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "NorthKit/Tests/NorthAPITests/Contract/\(name).golden.json")
    return try JSONDecoder().decode(type, from: Data(contentsOf: file))
}

/// Answers from the goldens; any part can be made to fail.
private struct StubStats: TrainingStatsServicing {
    var short = false
    var errors: [String: any Error] = [:]

    private func answer<T: Decodable>(_ part: String, _ name: String, _ type: T.Type) throws -> T {
        if let error = errors[part] ?? errors["all"] { throw error }
        return try golden(type, "trainingstats_" + name)
    }

    func strength(range: String) async throws -> TrainingStatsStrength {
        var strength = try answer("strength", "strength", TrainingStatsStrength.self)
        strength.range = range
        if short { strength.lifts = [] }
        return strength
    }

    func repRecords(_ key: String) async throws -> TrainingStatsRepRecords {
        try answer("records", "rep_records", TrainingStatsRepRecords.self)
    }

    func balance() async throws -> TrainingStatsBalance {
        try answer("balance", short ? "balance_needs_data" : "balance", TrainingStatsBalance.self)
    }

    func plan() async throws -> TrainingStatsPlan {
        try answer("plan", short ? "plan_no_plan" : "plan", TrainingStatsPlan.self)
    }

    func body(range: String) async throws -> TrainingStatsBody {
        try answer("body", short ? "body_needs_data" : "body", TrainingStatsBody.self)
    }

    func changes() async throws -> TrainingStatsChanges {
        try answer("changes", short ? "changes_needs_data" : "changes", TrainingStatsChanges.self)
    }
}

@MainActor
struct TrainingStatsStoreTests {
    @Test func everyPartIsReady() async {
        let store = TrainingStatsStore(service: StubStats())
        #expect(store.plan.phase == .loading)
        await store.load()
        #expect(store.changes.phase == .ready && store.plan.phase == .ready)
        #expect(store.strength.phase == .ready && store.balance.phase == .ready)
        #expect(!store.isUnavailable)
    }

    @Test func tooLittleLoggedKeepsWhatIsMissing() async {
        let store = TrainingStatsStore(service: StubStats(short: true))
        await store.load()
        #expect(store.changes.phase == .needsData && store.plan.phase == .needsData)
        #expect(store.strength.phase == .needsData && store.balance.phase == .needsData)
        #expect(store.plan.value?.needs.first?.text == "No training plan yet")
    }

    @Test func aServerWithoutTheRoutesIsUnavailableNotBroken() async {
        let store = TrainingStatsStore(service: StubStats(errors: ["all": APIError.notFound(nil)]))
        await store.load()
        #expect(store.isUnavailable)
    }

    @Test func oneFailingPartLeavesTheOthers() async {
        let store = TrainingStatsStore(service: StubStats(errors: ["plan": APIError.server("Something went wrong.")]))
        await store.load()
        #expect(store.plan.phase == .failed("Something went wrong."))
        #expect(store.changes.phase == .ready && store.strength.phase == .ready && store.balance.phase == .ready)
    }

    @Test func oneMissingRouteIsNotTheWholeScreen() async {
        let store = TrainingStatsStore(service: StubStats(errors: ["balance": APIError.notFound(nil)]))
        await store.load()
        #expect(store.balance.phase == .unavailable && !store.isUnavailable)
    }

    @Test func aFailedRefreshKeepsWhatWasThere() async throws {
        let ready = await TrainingStatsBlock<Int>().reloaded { 1 }
        let after = await ready.reloaded { throw URLError(.notConnectedToInternet) }
        #expect(after.phase == .ready && after.value == 1)
    }

    @Test func aStateThisBuildDoesNotKnowIsDrawn() {
        #expect(trainingStatsIsShort("needs_data"))
        #expect(!trainingStatsIsShort("ready") && !trainingStatsIsShort("partial"))
    }

    /// A lift trained once a week misses the state's six sessions in six
    /// weeks with months of points behind it.
    @Test func aShortLiftIsDrawnFromSixPoints() throws {
        var lift = try #require(golden(TrainingStatsStrength.self, "trainingstats_strength").lifts.first)
        let point = try #require(lift.points.first)
        lift.state = "needs_data"
        lift.points = Array(repeating: point, count: 6)
        #expect(lift.hasLine)
        lift.points.removeLast()
        #expect(!lift.hasLine)
        lift.state = "ready"
        #expect(lift.hasLine)
    }

    @Test func theUsualWeekStopsAtTheLastFinishedWeek() throws {
        var load = try golden(TrainingStatsBalance.self, "trainingstats_balance").load
        let running = try #require(load.weekly.last)
        #expect(running.baseline > 0)
        #expect(load.usualWeeks.last?.weekStart == load.weekly.dropLast().last?.weekStart)
        load.weekly[0].baseline = 0
        #expect(load.usualWeeks.count == load.weekly.count - 2)
    }

    @Test func repRecordsWaitUntilTheyAreOpened() async {
        let store = TrainingStatsLiftStore(key: "barbell-squat", service: StubStats())
        await store.load()
        #expect(store.lift?.name == "Barbell Squat")
        #expect(store.records.phase == .loading && store.records.value == nil)
        await store.openRecords()
        #expect(store.records.value?.rows.map(\.reps) == [1, 5, 8])
    }

    @Test func aLiftTheServerDoesNotFollowHasNoLine() async {
        let store = TrainingStatsLiftStore(key: "wrist-roller", service: StubStats())
        await store.load()
        #expect(store.strength.phase == .ready && store.lift == nil)
    }

    @Test func unknownStatusesAndDirectionsStayNeutral() {
        #expect(TrainingStatsStatus.symbol("progressing") != nil)
        #expect(TrainingStatsStatus.symbol("from-a-later-server") == nil)
    }
}

/// An old server's answer to a route it does not have, through the real client.
struct TrainingStatsOldServerTests {
    private final class NoSuchRoute: URLProtocol {
        override static func canInit(with request: URLRequest) -> Bool { true }
        override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func stopLoading() {}
        override func startLoading() {
            guard let url = request.url,
                  let response = HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil,
                                                 headerFields: ["Content-Type": "application/json"]) else { return }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(#"{"error":{"message":"Not Found"}}"#.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    @MainActor
    @Test func aMissingRouteReadsAsUnavailable() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [NoSuchRoute.self]
        let url = try #require(URL(string: "http://stats.invalid"))
        let api = NorthAPI.client(baseURL: url, token: { nil }, session: URLSession(configuration: configuration))
        let store = TrainingStatsStore(service: TrainingStatsService(api: api))
        await store.load()
        #expect(store.isUnavailable)
        let body = await TrainingStatsBlock<TrainingStatsBody>().reloaded { try await TrainingStatsService(api: api).body(range: "week") }
        #expect(body.phase == .unavailable)
    }
}

struct TrainingStatsUnitsTests {
    @Test func weightsConvertBeforeTheyRound() {
        let pounds = TrainingStatsUnits("imperial"), kilos = TrainingStatsUnits("metric")
        // 81.25 kg is 179.13 lb; rounded to 81.3 kg first it would be 179.2.
        #expect(pounds.weight(81.25) == 179.1)
        #expect(kilos.weight(82.5) == 82.5)
        #expect(pounds.weightUnit == "lb" && kilos.weightUnit == "kg")
    }

    @Test func lengthsConvertBeforeTheyRound() {
        #expect(TrainingStatsUnits("imperial").length(84.5) == 33.3)
        #expect(TrainingStatsUnits("metric").length(84.5) == 84.5)
        // A move of 1.5 cm, not the difference of two rounded inches.
        #expect(TrainingStatsUnits("imperial").length(-1.5) == -0.6)
    }

    @Test func unitsThisBuildDoesNotKnowAreMetric() {
        #expect(!TrainingStatsUnits("stone").imperial)
    }

    @Test func aServerDateStaysOnItsDay() throws {
        let date = try #require(TrainingStatsDay.date("2026-10-28"))
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        #expect(parts.year == 2026 && parts.month == 10 && parts.day == 28)
        #expect(TrainingStatsDay.date("soon") == nil && TrainingStatsDay.short("soon") == "soon")
    }
}

/// The server's one rule for an estimated max, and what is compared with it.
@MainActor
struct EstimatedMaxTests {
    private func estimate(_ kg: Double, _ reps: Int, rir: Int? = nil, kind: SetKind = .work) -> Double? {
        LiftMath.estimatedMax(weightKg: kg, reps: reps, rir: rir, kind: kind)
    }

    @Test func theRuleIsTheServers() throws {
        #expect(estimate(100, 1) == 100)
        #expect(estimate(90, 10) == 120)
        // Reps in reserve count as done, four at most.
        #expect(estimate(100, 5, rir: 2) == estimate(100, 7))
        #expect(estimate(100, 5, rir: 9) == estimate(100, 9))
        #expect(estimate(100, 5, rir: 0) == estimate(100, 5))
        // Twelve is judged on the logged reps, before any credit.
        #expect(try #require(estimate(60, 12, rir: 4)) == LiftMath.e1rm(weightKg: 60, reps: 16))
        #expect(estimate(60, 13) == nil)
        #expect(estimate(0, 8) == nil && estimate(60, 0) == nil && estimate(60, 8, kind: .warmup) == nil)
        #expect(estimate(60, 8, kind: .drop) != nil)
    }

    private func workout(last: [LiftSet]) -> WorkoutSession {
        .fixture(service: FakeActivity(), live: FakeLiveActivity(), clock: TestClock(),
                 lifts: FakeLifts(last: ["goblet squat": last]))
    }

    private func previous(_ kg: Double, _ reps: Int, rir: Int? = nil, serverEstimate: Double) -> LiftSet {
        LiftSet(id: "old", exerciseKey: "goblet squat", exerciseName: "Goblet squat", exerciseSlug: "", setNumber: 1,
                weightKg: kg, reps: reps, e1rmKg: serverEstimate, performedAt: .now, kind: .work, rir: rir)
    }

    /// The same set with the same reps in reserve is not an improvement. Read
    /// against the server's plain figure it would have been one.
    @Test func lastTimeIsReadByTheSameRule() async {
        let session = workout(last: [previous(20, 8, rir: 3, serverEstimate: 1)])
        session.start()
        await session.loadingLastTime?.value
        await session.completeSet(weightKg: 20, reps: 8, rir: 3)
        #expect(session.improvements.isEmpty)
        #expect(WorkoutRecapModel.local(from: session).exercises.first?.changeKg == 0)
        session.endRest()
        await session.completeSet(weightKg: 22, reps: 8, rir: 3)
        #expect(session.improvements.map(\.weightKg) == [22])
    }

    @Test func aLongSetNeitherBeatsNorIsBeaten() async throws {
        let session = workout(last: [previous(20, 20, serverEstimate: 33)])
        session.start()
        await session.loadingLastTime?.value
        await session.completeSet(weightKg: 20, reps: 8)
        #expect(session.improvements.isEmpty, "last time gave no estimate to beat")
        let recap = try #require(WorkoutRecapModel.local(from: session).exercises.first)
        #expect(recap.changeKg == nil && recap.previousVolumeKg == 400)
    }

    @Test func aWorkoutOfLongSetsStillNamesItsBest() async throws {
        let session = workout(last: [])
        session.start()
        await session.completeSet(weightKg: 20, reps: 15)
        session.endRest()
        await session.completeSet(weightKg: 24, reps: 15)
        let recap = try #require(WorkoutRecapModel.local(from: session).exercises.first)
        #expect(recap.bestWeightKg == 24 && recap.bestReps == 15 && recap.e1rmKg == 0)
    }
}
