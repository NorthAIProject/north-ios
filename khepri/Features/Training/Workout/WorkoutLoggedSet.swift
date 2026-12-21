import Foundation
import NorthAPI

extension WorkoutSession {
    /// One set as it was done.
    struct LoggedSet: Equatable, Codable, Identifiable {
        var id = UUID()
        let exerciseKey: String
        let exerciseName: String
        var exerciseSlug: String?
        let setNumber: Int
        let weightKg: Double
        let reps: Int
        var kind: SetKind = .work
        /// Reps in reserve; nil when not said.
        var rir: Int?
        var performedAt: Date
        var upload: SetUpload = .pending

        var counts: Bool { kind.counts }
        /// Weight times reps. A warm-up has none, as on the server.
        var volumeKg: Double { counts ? weightKg * Double(reps) : 0 }
        /// Nil when the set gives no estimate; see `LiftMath.estimatedMax`.
        var estimatedMaxKg: Double? { LiftMath.estimatedMax(weightKg: weightKg, reps: reps, rir: rir, kind: kind) }

        var serverID: String? { if case .saved(let id) = upload { id } else { nil } }

        /// What `POST /lifts/sets` is sent for the set. Kind and reps in
        /// reserve are sent only when they say something: a work set is what
        /// the server assumes without one, and a server that predates the two
        /// fields rejects any body that carries them, so leaving them out keeps
        /// ordinary sets saving against it.
        func input(activitySessionID: String?) -> Components.Schemas.LiftSetInput {
            Components.Schemas.LiftSetInput(
                exerciseName: exerciseName, exerciseSlug: exerciseSlug, setNumber: setNumber,
                weightKg: weightKg, reps: reps, performedAt: performedAt, activitySessionId: activitySessionID,
                kind: kind == .work ? nil : kind.payload, rir: rir,
                // The set's own id, the same on every attempt: a retry after
                // a lost answer finds the set already logged, not a second one.
                clientId: id.uuidString)
        }
    }
}

extension LiftSet {
    /// The set's estimated max by the same rule as a set on the phone, from
    /// what was logged. Never the server's `e1rmKg`: that one is plain Epley,
    /// without the reps in reserve, so it does not compare with this.
    var estimatedMaxKg: Double? { LiftMath.estimatedMax(weightKg: weightKg, reps: reps, rir: rir, kind: setKind) }
}

/// Whether the server has a set.
enum SetUpload: Equatable, Codable {
    /// Not answered yet, or the app was killed before it was.
    case pending
    case saved(id: String)
    case failed
}
