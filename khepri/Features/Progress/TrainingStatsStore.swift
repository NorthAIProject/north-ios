import Foundation
import NorthAPI
import Observation

/// One part of the training stats: where its request got to, and its last
/// answer. Each part has its own, so one failing leaves the others standing.
struct TrainingStatsBlock<Value: Sendable> {
    enum Phase: Equatable {
        case loading
        case ready
        /// Answered, but with too little logged to draw; the value says what is missing.
        case needsData
        /// The server does not have this yet.
        case unavailable
        case failed(String)
    }

    private(set) var phase = Phase.loading
    private(set) var value: Value?

    /// The block after asking again. A failure keeps what was already there;
    /// a request cancelled on the way changes nothing.
    func reloaded(isShort: (Value) -> Bool = { _ in false }, _ fetch: () async throws -> Value) async -> Self {
        var next = self
        do {
            let value = try await fetch()
            next.value = value
            next.phase = isShort(value) ? .needsData : .ready
        } catch {
            guard !Task.isCancelled else { return self }
            if (error as? APIError)?.isNotFound == true {
                next.value = nil
                next.phase = .unavailable
            } else if value == nil {
                next.phase = .failed(error.localizedDescription)
            }
        }
        return next
    }
}

/// Reads a block's open state string: only "needs_data" is short of data, and
/// a state this build does not know is drawn like a ready one.
func trainingStatsIsShort(_ state: String) -> Bool { state == "needs_data" }

extension TrainingStatsLift {
    /// The state asks for six sessions in the last six weeks, which a lift
    /// trained once a week can miss with months of points behind it. Such a
    /// lift is still drawn, only its trend goes unnamed.
    static let pointsWorthDrawing = 6

    var hasLine: Bool { !trainingStatsIsShort(state) || points.count >= Self.pointsWorthDrawing }
}

extension Components.Schemas.TrainingStatsLoad {
    /// The finished weeks with a usual to compare against. It is a daily
    /// average, so in the running week it jumps right after a session; and 0
    /// means no set had been logged yet, not a usual of nothing.
    var usualWeeks: [Components.Schemas.TrainingStatsLoadWeek] {
        weekly.dropLast().filter { $0.baseline > 0 }
    }
}

/// The Training Stats screen: four parts that load side by side.
@MainActor
@Observable
final class TrainingStatsStore {
    /// The window behind the small lines on the strength rows.
    static let strengthRange = "quarter"

    private(set) var changes = TrainingStatsBlock<TrainingStatsChanges>()
    private(set) var plan = TrainingStatsBlock<TrainingStatsPlan>()
    private(set) var strength = TrainingStatsBlock<TrainingStatsStrength>()
    private(set) var balance = TrainingStatsBlock<TrainingStatsBalance>()

    let service: any TrainingStatsServicing

    init(service: any TrainingStatsServicing = TrainingStatsService()) {
        self.service = service
    }

    /// No part exists on this server: the app is ahead of it.
    var isUnavailable: Bool {
        changes.phase == .unavailable && plan.phase == .unavailable
            && strength.phase == .unavailable && balance.phase == .unavailable
    }

    func load() async {
        async let changes: Void = loadChanges()
        async let plan: Void = loadPlan()
        async let strength: Void = loadStrength()
        async let balance: Void = loadBalance()
        _ = await (changes, plan, strength, balance)
    }

    func loadChanges() async {
        changes = await changes.reloaded(isShort: { trainingStatsIsShort($0.state) }, service.changes)
    }

    func loadPlan() async {
        plan = await plan.reloaded(isShort: { trainingStatsIsShort($0.state) }, service.plan)
    }

    func loadStrength() async {
        strength = await strength.reloaded(isShort: \.lifts.isEmpty) { try await service.strength(range: Self.strengthRange) }
    }

    func loadBalance() async {
        balance = await balance.reloaded(isShort: { trainingStatsIsShort($0.state) }, service.balance)
    }
}

/// One lift's page: its line over a chosen window, and its rep records, which
/// are asked for only once somebody opens them.
@MainActor
@Observable
final class TrainingStatsLiftStore {
    enum Window: String, CaseIterable, Identifiable {
        case month, quarter, year
        var id: String { rawValue }
    }

    private(set) var strength = TrainingStatsBlock<TrainingStatsStrength>()
    private(set) var records = TrainingStatsBlock<TrainingStatsRepRecords>()
    var window = Window.quarter

    let key: String
    let service: any TrainingStatsServicing

    init(key: String, service: any TrainingStatsServicing = TrainingStatsService()) {
        self.key = key
        self.service = service
    }

    /// Nil when the lift is not among the ones the server follows.
    var lift: TrainingStatsLift? { strength.value?.lifts.first { $0.key == key } }

    func load() async {
        let range = window.rawValue
        // Another window's line is no fallback for this one's failure.
        let last = strength.value?.range == range ? strength : .init()
        let next = await last.reloaded { try await service.strength(range: range) }
        // A newer window may have been picked while this one was loading.
        guard range == window.rawValue, !Task.isCancelled else { return }
        strength = next
    }

    func openRecords() async {
        guard records.phase != .ready, records.phase != .needsData else { return }
        records = await records.reloaded(isShort: \.rows.isEmpty) { try await service.repRecords(key) }
    }
}
