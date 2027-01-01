import Foundation
import NorthAPI

/// What a trend can show.
enum ProgressMetric: String, CaseIterable, Identifiable {
    case fat, waist, weight, lean
    var id: Self { self }

    var title: String {
        switch self {
        case .fat: String(localized: "Body fat")
        case .waist: String(localized: "Waist")
        case .weight: String(localized: "Weight")
        case .lean: String(localized: "Lean mass")
        }
    }

    /// Photo readings depend on the pose; a tape and a scale do not.
    var dependsOnPose: Bool { self == .fat || self == .lean }

    func unit(_ units: TrainingStatsUnits) -> String {
        switch self {
        case .fat: "%"
        case .waist: units.lengthUnit
        case .weight, .lean: units.weightUnit
        }
    }
}

/// One metric over the checks that have it. A plain number is a range of no
/// width.
struct ProgressTrend: Equatable {
    struct Point: Equatable, Identifiable {
        let id: String
        let day: Date
        let low: Double
        let high: Double
        /// How the number was worked out: tape, photos or both, and by which
        /// model.
        let basis: String
        /// Which unbroken stretch of the line the point is on.
        var stretch = 0
        var middle: Double { (low + high) / 2 }
    }

    private(set) var points: [Point] = []
    /// Where the method changed, halfway between the two checks. The line
    /// breaks there, so a new method is never read as a change in the body.
    private(set) var breaks: [Date] = []

    init(_ checks: [ProgressCheck], metric: ProgressMetric, pose: ProgressPoseState, units: TrainingStatsUnits) {
        let shown = metric.dependsOnPose ? checks.filter { $0.wasFlexed == (pose == .flexed) } : checks
        for var point in shown.compactMap({ Self.point($0, metric, units) }).sorted(by: { $0.day < $1.day }) {
            if let last = points.last {
                point.stretch = last.stretch
                if last.basis != point.basis {
                    point.stretch += 1
                    breaks.append(last.day.addingTimeInterval(point.day.timeIntervalSince(last.day) / 2))
                }
            }
            points.append(point)
        }
    }

    private static func point(_ check: ProgressCheck, _ metric: ProgressMetric, _ units: TrainingStatsUnits) -> Point? {
        guard let day = TrainingStatsDay.date(check.measuredOn) else { return nil }
        let fat = check.composition?.bodyFat
        let basis = [fat?.source, check.photoEstimate?.model].compactMap { $0 }.joined(separator: " ")
        switch metric {
        case .fat:
            return fat.map { Point(id: check.id, day: day, low: $0.low, high: $0.high, basis: basis) }
        case .lean:
            return check.composition?.leanKg.map {
                Point(id: check.id, day: day, low: units.plottedWeight($0.low), high: units.plottedWeight($0.high), basis: basis)
            }
        case .waist:
            return check.waistCm.map { Point(id: check.id, day: day, low: units.length($0), high: units.length($0), basis: "") }
        case .weight:
            // A carried weight was not read on the day, so it is no point.
            guard let weight = check.weightKg, !check.weightCarried else { return nil }
            let value = units.plottedWeight(weight)
            return Point(id: check.id, day: day, low: value, high: value, basis: "")
        }
    }
}
