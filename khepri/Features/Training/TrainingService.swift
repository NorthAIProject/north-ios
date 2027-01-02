import Foundation
import NorthAPI

typealias PlanDetail = Components.Schemas.PlanDetail
typealias PlanSummary = Components.Schemas.PlanSummary
typealias TrainingDay = Components.Schemas.TrainingDay
typealias DayExercise = Components.Schemas.DayExercise
typealias TrainingIntake = Components.Schemas.TrainingIntake
typealias ExerciseSummary = Components.Schemas.ExerciseSummary
typealias ActivitySession = Components.Schemas.ActivitySession
typealias TrainingWeek = Components.Schemas.TrainingWeek
typealias WeekSession = Components.Schemas.WeekSession
typealias WeekRequest = Components.Schemas.WeekRequest
typealias WeekSuggestion = Components.Schemas.WeekSuggestion

/// What an edit produced: the new version, or the newest one when the edit
/// was made against a version someone else had already replaced.
enum PlanEditResult: Equatable {
    case saved(PlanDetail)
    case superseded(PlanDetail)
}

/// Training over the generated client.
protocol TrainingServicing: Sendable {
    func plans() async throws -> [PlanSummary]
    func plan(_ id: String) async throws -> PlanDetail
    func latestIntake() async throws -> TrainingIntake?
    func createPlan(_ intake: TrainingIntake) async throws -> PlanDetail

    func setStartTime(plan: String, day: Int, to time: String?) async throws -> PlanEditResult
    func addExercise(plan: String, day: Int, slug: String) async throws -> PlanEditResult
    func swapExercise(plan: String, day: Int, index: Int, slug: String) async throws -> PlanEditResult
    func removeExercise(plan: String, day: Int, index: Int) async throws -> PlanEditResult
    func moveExercise(plan: String, day: Int, index: Int, up: Bool) async throws -> PlanEditResult
    func setPrescription(plan: String, day: Int, index: Int, sets: Int, reps: String, restSeconds: Int) async throws -> PlanEditResult

    func suggestions(plan: String, day: Int) async throws -> [ExerciseSummary]
    func replacements(plan: String, day: Int, index: Int) async throws -> [ExerciseSummary]
    func searchExercises(_ query: String, muscle: String?) async throws -> [ExerciseSummary]

    /// Follows a saved plan; answers with its newest version.
    func follow(plan: String) async throws -> PlanDetail

    /// This week, or next week, as the server schedules it.
    func week(next: Bool) async throws -> TrainingWeek
    func setWeek(_ request: WeekRequest, next: Bool) async throws -> TrainingWeek
    func resetWeek(next: Bool) async throws -> TrainingWeek
    /// One session of this week put on another day, let go, or put back.
    func moveSession(_ weekday: String, to: String) async throws -> TrainingWeek
    func skipSession(_ weekday: String) async throws -> TrainingWeek
    func undoSession(_ weekday: String) async throws -> TrainingWeek
    /// How a plan reads: its name, notes and day names.
    func describe(plan: String, as description: Components.Schemas.PlanDescription) async throws -> PlanEditResult
    /// What `setWeek` would make of a request, without saving it.
    func suggestWeek(_ request: WeekRequest, next: Bool) async throws -> WeekSuggestion
}

struct TrainingService: TrainingServicing {
    var api: Client = API.shared
    var generationAPI: Client = API.generation

    func plans() async throws -> [PlanSummary] {
        try await NorthAPI.call { try await api.listPlans().ok.body.json.plans }
    }

    func plan(_ id: String) async throws -> PlanDetail {
        try await NorthAPI.call { try await api.getPlan(path: .init(planID: id)).ok.body.json }
    }

    func latestIntake() async throws -> TrainingIntake? {
        // NorthAPI.call throws APIError (typed), so the error needs no cast.
        // A `catch let … as … where` here crashes the Swift 6.2.3 compiler.
        do {
            return try await NorthAPI.call { try await api.getLatestIntake().ok.body.json }
        } catch {
            if error.isNotFound { return nil }
            throw error
        }
    }

    func createPlan(_ intake: TrainingIntake) async throws -> PlanDetail {
        try await BackgroundActivity.run("Training plan") {
            try await NorthAPI.call { try await generationAPI.createPlan(body: .json(intake)).created.body.json }
        }
    }

    func setStartTime(plan: String, day: Int, to time: String?) async throws -> PlanEditResult {
        try await edit {
            try await api.setDayStartTime(path: .init(planID: plan, day: day), body: .json(.init(startTime: time ?? "")))
        }
    }

    func addExercise(plan: String, day: Int, slug: String) async throws -> PlanEditResult {
        try await edit {
            try await api.addExerciseToDay(path: .init(planID: plan, day: day), body: .json(.init(catalogSlug: slug)))
        }
    }

    func swapExercise(plan: String, day: Int, index: Int, slug: String) async throws -> PlanEditResult {
        try await edit {
            try await api.swapExercise(path: .init(planID: plan, day: day, index: index), body: .json(.init(catalogSlug: slug)))
        }
    }

    func removeExercise(plan: String, day: Int, index: Int) async throws -> PlanEditResult {
        try await edit { try await api.removeExercise(path: .init(planID: plan, day: day, index: index)) }
    }

    func moveExercise(plan: String, day: Int, index: Int, up: Bool) async throws -> PlanEditResult {
        try await edit {
            try await api.moveExercise(path: .init(planID: plan, day: day, index: index), body: .json(.init(direction: up ? .up : .down)))
        }
    }

    func setPrescription(plan: String, day: Int, index: Int, sets: Int, reps: String, restSeconds: Int) async throws -> PlanEditResult {
        try await edit {
            try await api.setPrescription(
                path: .init(planID: plan, day: day, index: index),
                body: .json(.init(sets: sets, reps: reps, restSeconds: restSeconds))
            )
        }
    }

    func suggestions(plan: String, day: Int) async throws -> [ExerciseSummary] {
        try await NorthAPI.call { try await api.suggestExercisesForDay(path: .init(planID: plan, day: day)).ok.body.json.exercises }
    }

    func replacements(plan: String, day: Int, index: Int) async throws -> [ExerciseSummary] {
        try await NorthAPI.call {
            try await api.suggestReplacements(path: .init(planID: plan, day: day, index: index)).ok.body.json.exercises
        }
    }

    func searchExercises(_ query: String, muscle: String?) async throws -> [ExerciseSummary] {
        try await NorthAPI.call {
            try await api.searchExercises(query: .init(q: query.isEmpty ? nil : query, muscle: muscle, limit: 60)).ok.body.json.exercises
        }
    }

    func follow(plan: String) async throws -> PlanDetail {
        try await NorthAPI.call { try await api.activatePlan(path: .init(planID: plan)).ok.body.json }
    }

    func week(next: Bool) async throws -> TrainingWeek {
        try await NorthAPI.call { try await api.getTrainingWeek(query: .init(week: next ? .next : nil)).ok.body.json }
    }

    func setWeek(_ request: WeekRequest, next: Bool) async throws -> TrainingWeek {
        try await NorthAPI.call {
            try await api.setTrainingWeek(query: .init(week: next ? .next : nil), body: .json(request)).ok.body.json
        }
    }

    func resetWeek(next: Bool) async throws -> TrainingWeek {
        try await NorthAPI.call { try await api.resetTrainingWeek(query: .init(week: next ? .next : nil)).ok.body.json }
    }

    func moveSession(_ weekday: String, to: String) async throws -> TrainingWeek {
        try await NorthAPI.call {
            try await api.moveTrainingSession(path: .init(weekday: weekday), body: .json(.init(to: to))).ok.body.json
        }
    }

    func skipSession(_ weekday: String) async throws -> TrainingWeek {
        try await NorthAPI.call { try await api.skipTrainingSession(path: .init(weekday: weekday)).ok.body.json }
    }

    func undoSession(_ weekday: String) async throws -> TrainingWeek {
        try await NorthAPI.call { try await api.undoTrainingSession(path: .init(weekday: weekday)).ok.body.json }
    }

    func describe(plan: String, as description: Components.Schemas.PlanDescription) async throws -> PlanEditResult {
        try await edit { try await api.describePlan(path: .init(planID: plan), body: .json(description)) }
    }

    func suggestWeek(_ request: WeekRequest, next: Bool) async throws -> WeekSuggestion {
        try await NorthAPI.call {
            try await api.suggestTrainingWeek(query: .init(week: next ? .next : nil), body: .json(request)).ok.body.json
        }
    }

    /// Every edit answers with a plan: 200 with the version it made, or 409
    /// with the newest one when the version edited had been replaced.
    private func edit<Output: PlanEditOutput>(_ call: @escaping () async throws -> Output) async throws -> PlanEditResult {
        try await NorthAPI.call {
            let output = try await call()
            if let saved = try output.savedPlan { return .saved(saved) }
            if let newest = try output.supersededPlan { return .superseded(newest) }
            throw APIError.invalidResponse
        }
    }
}

/// The two plan-bearing answers every edit operation's generated Output has.
protocol PlanEditOutput: Sendable {
    var savedPlan: PlanDetail? { get throws }
    var supersededPlan: PlanDetail? { get throws }
}

// Each edit's generated answer: the version it made (200), or the newest
// version when the one edited had been replaced (409).
extension Operations.SetDayStartTime.Output: PlanEditOutput {
    var savedPlan: PlanDetail? {
        get throws { if case .ok(let ok) = self { try ok.body.json } else { nil } }
    }
    var supersededPlan: PlanDetail? {
        get throws { if case .conflict(let conflict) = self { try conflict.body.json } else { nil } }
    }
}

extension Operations.AddExerciseToDay.Output: PlanEditOutput {
    var savedPlan: PlanDetail? {
        get throws { if case .ok(let ok) = self { try ok.body.json } else { nil } }
    }
    var supersededPlan: PlanDetail? {
        get throws { if case .conflict(let conflict) = self { try conflict.body.json } else { nil } }
    }
}

extension Operations.SwapExercise.Output: PlanEditOutput {
    var savedPlan: PlanDetail? {
        get throws { if case .ok(let ok) = self { try ok.body.json } else { nil } }
    }
    var supersededPlan: PlanDetail? {
        get throws { if case .conflict(let conflict) = self { try conflict.body.json } else { nil } }
    }
}

extension Operations.RemoveExercise.Output: PlanEditOutput {
    var savedPlan: PlanDetail? {
        get throws { if case .ok(let ok) = self { try ok.body.json } else { nil } }
    }
    var supersededPlan: PlanDetail? {
        get throws { if case .conflict(let conflict) = self { try conflict.body.json } else { nil } }
    }
}

extension Operations.MoveExercise.Output: PlanEditOutput {
    var savedPlan: PlanDetail? {
        get throws { if case .ok(let ok) = self { try ok.body.json } else { nil } }
    }
    var supersededPlan: PlanDetail? {
        get throws { if case .conflict(let conflict) = self { try conflict.body.json } else { nil } }
    }
}

extension Operations.SetPrescription.Output: PlanEditOutput {
    var savedPlan: PlanDetail? {
        get throws { if case .ok(let ok) = self { try ok.body.json } else { nil } }
    }
    var supersededPlan: PlanDetail? {
        get throws { if case .conflict(let conflict) = self { try conflict.body.json } else { nil } }
    }
}

extension Operations.DescribePlan.Output: PlanEditOutput {
    var savedPlan: PlanDetail? {
        get throws { if case .ok(let ok) = self { try ok.body.json } else { nil } }
    }
    var supersededPlan: PlanDetail? {
        get throws { if case .conflict(let conflict) = self { try conflict.body.json } else { nil } }
    }
}

extension TrainingService {
    /// One page of the whole library, for indexing it in Spotlight.
    func exercisePage(offset: Int, limit: Int) async throws -> Components.Schemas.ExerciseList {
        try await NorthAPI.call {
            try await api.searchExercises(query: .init(limit: limit, offset: offset)).ok.body.json
        }
    }
}

extension DayExercise {
    /// The exercise with this week's set count: fewer in a deload week, one
    /// more on a day's first two exercises in a build week. `sets` itself
    /// stays the plan as written, which is what an edit changes.
    /// "3 × 8-12 · 100 kg · rest 90s", leaving out what the plan doesn't
    /// state. An imported plan can leave sets, reps or rest blank, and "0 ×"
    /// would read as an instruction to do nothing.
    var prescription: String {
        let week = forThisWeek
        var parts: [String] = []
        switch (week.sets > 0, !reps.isEmpty) {
        case (true, true): parts.append(String(localized: "\(week.sets) × \(reps)", comment: "Sets × reps, e.g. 3 × 8-12"))
        case (true, false): parts.append(String(localized: "\(week.sets) sets"))
        case (false, true): parts.append(String(localized: "\(reps) reps"))
        case (false, false): parts.append(String(localized: "Sets & reps not set"))
        }
        if let load, !load.isEmpty { parts.append(load) }
        if restSeconds > 0 { parts.append(String(localized: "rest \(restSeconds)s", comment: "Rest between sets, in seconds")) }
        return parts.joined(separator: " · ")
    }

    var forThisWeek: DayExercise {
        var copy = self
        copy.sets = thisWeekSets ?? sets
        return copy
    }

    /// The exercise as a guided workout does it. One whose plan states no set
    /// count is done once: left out, a plan imported without set counts would
    /// have nothing to train.
    var forWorkout: DayExercise {
        guard sets == 0 else { return forThisWeek }
        var copy = self
        copy.sets = 1
        return copy
    }
}
