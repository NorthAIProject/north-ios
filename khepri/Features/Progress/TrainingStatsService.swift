import Foundation
import NorthAPI

typealias TrainingStatsStrength = Components.Schemas.TrainingStatsStrength
typealias TrainingStatsLift = Components.Schemas.TrainingStatsLift
typealias TrainingStatsRevision = Components.Schemas.TrainingStatsRevision
typealias TrainingStatsRepRecords = Components.Schemas.TrainingStatsRepRecords
typealias TrainingStatsBalance = Components.Schemas.TrainingStatsBalance
typealias TrainingStatsPlan = Components.Schemas.TrainingStatsPlan
typealias TrainingStatsBody = Components.Schemas.TrainingStatsBody
typealias TrainingStatsChanges = Components.Schemas.TrainingStatsChanges

/// Whether the plan was done, and whether it worked: strength, balance, plan,
/// body and the month's changes, each its own request.
protocol TrainingStatsServicing: Sendable {
    /// `range` is week, month, quarter or year.
    func strength(range: String) async throws -> TrainingStatsStrength
    /// The heaviest set at each rep count, over everything logged for a lift.
    func repRecords(_ key: String) async throws -> TrainingStatsRepRecords
    func balance() async throws -> TrainingStatsBalance
    func plan() async throws -> TrainingStatsPlan
    func body(range: String) async throws -> TrainingStatsBody
    /// The month the server picks: this one, or last month in its first days.
    func changes() async throws -> TrainingStatsChanges
}

struct TrainingStatsService: TrainingStatsServicing {
    var api: Client = API.shared

    func strength(range: String) async throws -> TrainingStatsStrength {
        try await NorthAPI.call { try await api.getTrainingStatsStrength(query: .init(range: range)).ok.body.json }
    }

    func repRecords(_ key: String) async throws -> TrainingStatsRepRecords {
        try await NorthAPI.call { try await api.getTrainingStatsRepRecords(path: .init(key: key)).ok.body.json }
    }

    func balance() async throws -> TrainingStatsBalance {
        try await NorthAPI.call { try await api.getTrainingStatsBalance().ok.body.json }
    }

    func plan() async throws -> TrainingStatsPlan {
        try await NorthAPI.call { try await api.getTrainingStatsPlan().ok.body.json }
    }

    func body(range: String) async throws -> TrainingStatsBody {
        try await NorthAPI.call { try await api.getTrainingStatsBody(query: .init(range: range)).ok.body.json }
    }

    func changes() async throws -> TrainingStatsChanges {
        try await NorthAPI.call { try await api.getTrainingStatsChanges().ok.body.json }
    }
}

/// The units a response's sentences are written in. Its numbers are always
/// kilograms and centimetres, so reading the units from the same response
/// keeps a chart and the sentence under it in step.
struct TrainingStatsUnits: Equatable {
    static let cmPerInch = 2.54

    let imperial: Bool

    /// Anything but "imperial", a value from a later server included, is metric.
    init(_ units: String) {
        imperial = units == "imperial"
    }

    var weightUnit: String { imperial ? "lb" : "kg" }
    var lengthUnit: String { imperial ? "in" : "cm" }

    func weight(_ kg: Double) -> Double { LiftMath.display(kg, imperial: imperial) }
    /// Converted but not rounded, for a chart: a slow trend drawn from tenths
    /// would climb in steps that never happened.
    func plottedWeight(_ kg: Double) -> Double { imperial ? kg * LiftMath.poundsPerKg : kg }
    func weightText(_ kg: Double) -> String { LiftMath.weight(kg, imperial: imperial) }

    func length(_ cm: Double) -> Double {
        ((imperial ? cm / Self.cmPerInch : cm) * 10).rounded() / 10
    }

    func lengthText(_ cm: Double) -> String {
        "\(length(cm).formatted(.number.precision(.fractionLength(0...1)))) \(lengthUnit)"
    }
}

/// A calendar date from the server ("2026-10-28") at local noon, which keeps
/// it on its day on every chart axis and in every label.
enum TrainingStatsDay {
    static func date(_ text: String) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar(identifier: .gregorian)
            .date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    /// "28 Oct"; the server's own text when it is not a date.
    static func short(_ text: String) -> String {
        date(text)?.formatted(.dateTime.day().month(.abbreviated)) ?? text
    }

    static func long(_ text: String) -> String {
        date(text)?.formatted(.dateTime.day().month(.abbreviated).year()) ?? text
    }

    /// "November" for "2026-11".
    static func month(_ text: String) -> String {
        date(text + "-01")?.formatted(.dateTime.month(.wide)) ?? text
    }
}
