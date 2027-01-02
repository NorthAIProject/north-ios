import Foundation
import NorthAPI
import NorthKit
import Testing
@testable import khepri

@MainActor
struct WorkoutSessionTests {
    @Test func walksSetsThenExercisesRestingAsPrescribed() async {
        let clock = TestClock()
        let live = FakeLiveActivity()
        let session = WorkoutSession.fixture(service: FakeActivity(), live: live, clock: clock)

        session.start()
        #expect(session.phase == .working)
        #expect(live.started?.exerciseName == "Goblet squat")

        await session.completeSet()                        // squat 1 of 2
        #expect(session.setNumber == 2)
        #expect(session.phase == .resting(until: clock.now.addingTimeInterval(90)))
        #expect(live.last?.phase == .resting)

        session.endRest()
        await session.completeSet()                        // squat 2 of 2: on to push-ups
        #expect(session.current?.name == "Push-up")
        #expect(session.setNumber == 1)
        #expect(session.restEndsAt == clock.now.addingTimeInterval(90), "rest after an exercise is that exercise's rest")
    }

    @Test func finishingTheLastSetStopsTheServerSession() async {
        let service = FakeActivity()
        let live = FakeLiveActivity()
        let session = WorkoutSession.fixture(service: service, live: live, clock: TestClock())
        session.start()

        for _ in 0..<session.totalSets {
            session.endRest()
            await session.completeSet()
        }

        #expect(session.phase == .finished)
        #expect(session.completedSets == 3)
        #expect(service.calls == ["start strength_training", "stop s1"])
        #expect(service.startedFor == "Monday", "the session names its plan day, so finishing completes it")
        #expect(session.recorded?.status == .completed)
        #expect(live.ended)
        #expect(live.dismissedImmediately)
        #expect(live.last?.phase == .finished)
    }

    /// A plan imported without set counts used to open a workout with nothing
    /// in it, whose button did nothing.
    @Test func exercisesWithNoSetCountAreDoneOnce() async {
        let service = FakeActivity()
        let day = TrainingDay(weekday: "Monday", focus: "Push", exercises: ["Supino", "Prancha"].map {
            DayExercise(name: $0, sets: 0, reps: "", restSeconds: 0, equipment: "", hasArt: false, primaryMuscles: [], secondaryMuscles: [])
        }, completedThisWeek: false, isNext: true)
        let session = WorkoutSession(title: "Monday", day: day, service: service, live: FakeLiveActivity())

        session.start()
        #expect(session.current?.name == "Supino")
        await session.completeSet()
        #expect(session.current?.name == "Prancha")
        await session.completeSet()
        #expect(session.phase == .finished)
        #expect(service.calls == ["start strength_training", "stop s1"])
    }

    @Test func aServerRefusalKeepsTheWorkoutGoingAndSaysWhy() async {
        let service = FakeActivity(startError: .fieldValidation(
            message: "Add your weight in Settings so calories can be estimated.", fields: ["weight": "required"]))
        let session = WorkoutSession.fixture(service: service, live: FakeLiveActivity(), clock: TestClock())

        session.start()
        await session.completeSet()
        #expect(session.setNumber == 2, "the workout does not wait on the server")

        await session.finish()
        #expect(session.recorded == nil)
        #expect(session.notice?.contains("Add your weight") == true)
        #expect(!service.calls.contains { $0.hasPrefix("stop") })
    }

    @Test func joinsASessionAlreadyOpenOnTheAccount() async {
        let service = FakeActivity(startError: .server("A session is already running."), open: .fixture(id: "web", status: .active))
        let session = WorkoutSession.fixture(service: service, live: FakeLiveActivity(), clock: TestClock())

        session.start()
        await session.finish()

        #expect(service.calls.last == "stop web")
        #expect(session.notice?.contains("already running") == true)
    }

    @Test func pausingMidRestKeepsTheRestLeft() async {
        let clock = TestClock()
        let service = FakeActivity()
        let session = WorkoutSession.fixture(service: service, live: FakeLiveActivity(), clock: clock)
        session.start()
        await session.completeSet()                        // 90s rest begins

        clock.advance(30)
        await session.pause()
        clock.advance(600)                                 // a long phone call
        await session.resume()

        #expect(session.restEndsAt == clock.now.addingTimeInterval(60))
        #expect(session.movingTime == 30)
        #expect(service.calls == ["start strength_training", "pause s1", "resume s1"])
    }

    @Test func eachSetStartsFromLastTimeThenFromTheSetBefore() async {
        let lifts = FakeLifts(last: ["goblet squat": [.fixture(set: 1, kg: 20, reps: 8), .fixture(set: 2, kg: 22.5, reps: 8)]])
        let session = WorkoutSession.fixture(service: FakeActivity(), live: FakeLiveActivity(), clock: TestClock(), lifts: lifts)
        session.start()
        await session.loadingLastTime?.value

        #expect(session.suggestedWeightKg == 20, "set 1 starts from last time's set 1")
        #expect(session.suggestedReps == 8, "reps come from the plan")
        await session.completeSet(weightKg: 24, reps: 8)
        #expect(session.suggestedWeightKg == 24, "set 2 starts from the set just done")

        session.endRest()
        await session.completeSet(weightKg: 24, reps: 6)
        #expect(session.current?.name == "Push-up")
        #expect(session.suggestedWeightKg == nil, "never lifted with a weight: nothing to suggest")
        #expect(session.suggestedReps == 10, "AMRAP has no number and there is no last time")

        await session.finish()
        #expect(session.logged.count == 2)
        #expect(session.volumeKg == 24 * 8 + 24 * 6)
        #expect(session.improvements.map(\.weightKg) == [24], "24x8 beats last time's best of 22.5x8")
        let saved = await lifts.logged
        #expect(saved.map(\.setNumber) == [1, 2])
        #expect(saved.allSatisfy { $0.activitySessionId == "s1" }, "sets attach to the timed workout")
    }

    /// The server's next set fills the first set of an exercise, with its
    /// reason; after that the set just done is the guide again.
    @Test func theFirstSetStartsFromTheSuggestedNextSet() async {
        let lifts = FakeLifts(last: ["goblet squat": [.fixture(set: 1, kg: 20, reps: 8)]])
        let next = FakeNextSets(sets: ["goblet squat": NextSet(weightKg: 22.5, reps: 6, reason: "More weight, fewer reps")])
        let session = WorkoutSession.fixture(service: FakeActivity(), live: FakeLiveActivity(), clock: TestClock(),
                                             lifts: lifts, suggestions: next)
        session.start()
        await session.loadingLastTime?.value

        #expect(session.suggestedWeightKg == 22.5 && session.suggestedReps == 6)
        #expect(session.nextSetForCurrent?.reason == "More weight, fewer reps")

        await session.completeSet(weightKg: 20, reps: 8)
        #expect(session.nextSetForCurrent == nil, "said once, for the first set")
        #expect(session.suggestedWeightKg == 20, "set 2 starts from what was actually done")
        #expect(session.suggestedReps == 8, "and the plan's reps")
    }

    /// No signal, or a lift without enough history: the prefill is last
    /// time's, exactly as before.
    @Test func withoutASuggestionThePrefillIsLastTimes() async {
        let lifts = FakeLifts(last: ["goblet squat": [.fixture(set: 1, kg: 20, reps: 8)]])
        let session = WorkoutSession.fixture(service: FakeActivity(), live: FakeLiveActivity(), clock: TestClock(),
                                             lifts: lifts, suggestions: FakeNextSets(offline: true))
        session.start()
        await session.loadingLastTime?.value
        #expect(session.suggestedWeightKg == 20 && session.suggestedReps == 8)
        #expect(session.nextSetForCurrent == nil)
    }

    @Test func aSetDoneWithoutAWeightIsNotLogged() async {
        let lifts = FakeLifts()
        let session = WorkoutSession.fixture(service: FakeActivity(), live: FakeLiveActivity(), clock: TestClock(), lifts: lifts)
        session.start()
        await session.completeSet()
        await session.finish()
        #expect(session.logged.isEmpty)
        #expect(await lifts.logged.isEmpty)
    }

    @Test func discardingTakesTheSetsBack() async {
        let lifts = FakeLifts()
        let session = WorkoutSession.fixture(service: FakeActivity(), live: FakeLiveActivity(), clock: TestClock(), lifts: lifts)
        session.start()
        await session.completeSet(weightKg: 20, reps: 8)
        await session.discard()
        #expect(await lifts.deleted == ["set-1"])
        #expect(session.logged.isEmpty)
    }

    @Test func discardingCancelsOnTheServer() async {
        let service = FakeActivity()
        let live = FakeLiveActivity()
        let session = WorkoutSession.fixture(service: service, live: live, clock: TestClock())
        session.start()

        await session.discard()

        #expect(service.calls.last == "cancel s1")
        #expect(session.recorded == nil)
        #expect(live.dismissedImmediately)
        #expect(live.last?.phase == .finished)
    }
}

// MARK: - Fakes

@MainActor
final class TestClock {
    var now = Date(timeIntervalSince1970: 1_800_000_000)
    func advance(_ seconds: TimeInterval) { now.addTimeInterval(seconds) }
}

@MainActor
final class FakeLiveActivity: WorkoutLiveActivityControlling {
    private(set) var started: WorkoutLiveState?
    private(set) var last: WorkoutLiveState?
    private(set) var ended = false
    private(set) var dismissedImmediately = false
    private(set) var activityID: String?
    /// The id a restored workout asked to take over.
    private(set) var reattachedTo: String?

    func start(title: String, startedAt: Date, state: WorkoutLiveState) {
        started = state
        last = state
        activityID = "live-1"
    }

    func reattach(activityID: String?, title: String, startedAt: Date, state: WorkoutLiveState) {
        reattachedTo = activityID
        self.activityID = activityID ?? "live-2"
        last = state
    }
    func update(_ state: WorkoutLiveState) { last = state }
    func end(_ state: WorkoutLiveState, dismissImmediately: Bool) {
        last = state
        ended = true
        dismissedImmediately = dismissImmediately
    }
}

final class FakeActivity: ActivityServicing, @unchecked Sendable {
    private(set) var calls: [String] = []
    /// The plan day the last start named.
    private(set) var startedFor: String?
    private let startError: APIError?
    private let open: ActivitySession?

    init(startError: APIError? = nil, open: ActivitySession? = nil) {
        self.startError = startError
        self.open = open
    }

    func start(_ activityCode: String, planWeekday: String?) async throws -> ActivitySession {
        calls.append("start \(activityCode)")
        startedFor = planWeekday
        if let startError { throw startError }
        return .fixture(id: "s1", status: .active)
    }

    func openSession() async throws -> ActivitySession? { open }

    func pause(_ sessionID: String) async throws -> ActivitySession {
        calls.append("pause \(sessionID)")
        return .fixture(id: sessionID, status: .paused)
    }

    func resume(_ sessionID: String) async throws -> ActivitySession {
        calls.append("resume \(sessionID)")
        return .fixture(id: sessionID, status: .active)
    }

    func stop(_ sessionID: String) async throws -> ActivitySession {
        calls.append("stop \(sessionID)")
        return .fixture(id: sessionID, status: .completed)
    }

    func cancel(_ sessionID: String) async throws {
        calls.append("cancel \(sessionID)")
    }

    func overview() async throws -> Components.Schemas.ActivityOverview {
        .init(todayCalories: 0, active: open, recent: [], kinds: [])
    }

    func log(_ request: Components.Schemas.LogActivityRequest) async throws -> ActivitySession {
        calls.append("log \(request.activityCode) \(request.durationMinutes)")
        return .fixture(id: "logged", status: .completed)
    }
}

extension ActivitySession {
    static func fixture(id: String, status: StatusPayload) -> ActivitySession {
        ActivitySession(id: id, activityCode: "strength_training", activityName: "Strength training (general)",
                        source: "manual", status: status, startedAt: .now, totalPausedSeconds: 0, elapsedSeconds: 0)
    }
}

extension WorkoutSession {
    /// Two sets of squats with 90s rest, then one set of push-ups.
    static func fixture(service: ActivityServicing, live: WorkoutLiveActivityControlling, clock: TestClock,
                        lifts: LiftServicing? = nil, suggestions: NextSetServicing? = nil,
                        snapshots: WorkoutSnapshotStoring? = nil,
                        restNotifications: RestNotificationScheduling? = nil) -> WorkoutSession {
        let day = TrainingDay(weekday: "Monday", focus: "Full body", exercises: [
            DayExercise(name: "Goblet squat", sets: 2, reps: "8", restSeconds: 90, equipment: "dumbbell",
                        hasArt: true, primaryMuscles: [], secondaryMuscles: []),
            DayExercise(name: "Push-up", sets: 1, reps: "AMRAP", restSeconds: 60, equipment: "none",
                        hasArt: true, primaryMuscles: [], secondaryMuscles: []),
        ], completedThisWeek: false, isNext: true)
        return WorkoutSession(title: "Monday · Full body", day: day, service: service, live: live, lifts: lifts,
                              suggestions: suggestions, snapshots: snapshots, restNotifications: restNotifications, now: { clock.now })
    }
}

/// Suggests what it was given, or fails as a phone offline would.
struct FakeNextSets: NextSetServicing {
    var sets: [String: NextSet] = [:]
    var offline = false

    func nextSets(_ keys: [String]) async throws -> [String: NextSet] {
        if offline { throw URLError(.notConnectedToInternet) }
        return sets.filter { keys.contains($0.key) }
    }
}

@MainActor
final class FakeLifts: LiftServicing {
    let history: [String: [LiftSet]]
    private(set) var logged: [Components.Schemas.LiftSetInput] = []
    private(set) var deleted: [String] = []

    init(last: [String: [LiftSet]] = [:]) { history = last }

    func last(_ keys: [String]) async throws -> [String: [LiftSet]] { history.filter { keys.contains($0.key) } }

    func log(_ input: Components.Schemas.LiftSetInput) async throws -> LiftSet {
        logged.append(input)
        return .fixture(id: "set-\(logged.count)", set: input.setNumber, kg: input.weightKg, reps: input.reps)
    }

    func delete(_ id: String) async throws { deleted.append(id) }

    func stats(range: String) async throws -> LiftStats {
        LiftStats(range: range, workouts: 0, sets: 0, reps: 0, volumeKg: 0, priorVolumeKg: 0,
                  exercises: [], records: [], weekly: [], muscles: [])
    }
}

extension LiftSet {
    static func fixture(id: String = "old", set: Int, kg: Double, reps: Int, kind: KindPayload? = nil) -> LiftSet {
        LiftSet(id: id, exerciseKey: "goblet squat", exerciseName: "Goblet squat", exerciseSlug: "", setNumber: set,
                weightKg: kg, reps: reps, e1rmKg: LiftMath.e1rm(weightKg: kg, reps: reps), performedAt: .now,
                kind: kind)
    }
}
