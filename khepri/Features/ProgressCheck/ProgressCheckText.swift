import Foundation
import NorthAPI

/// One measurement of a saved check as the history shows it.
struct ProgressChip: Equatable, Identifiable {
    var field: ProgressCheckDraft.Field
    /// In the person's unit.
    var value: Double
    /// The change since the check before, when that had it too; nil when
    /// there is nothing to compare or nothing changed.
    var delta: Double?
    /// A weight copied from the last known one, not read off a scale.
    var carried: Bool
    var id: ProgressCheckDraft.Field { field }
}

extension ProgressCheck {
    func value(_ field: ProgressCheckDraft.Field) -> Double? {
        switch field {
        case .height: heightCm
        case .weight: weightKg
        case .waist: waistCm
        case .waistNarrow: waistNarrowCm
        case .neck: neckCm
        case .hips: hipsCm
        case .chest: chestCm
        case .thigh: thighCm
        case .arm: armCm
        }
    }

    /// Each number against the check before it. A carried weight is not a
    /// reading, so it neither shows a change nor is one to compare against.
    func chips(since older: ProgressCheck?, units: TrainingStatsUnits = .init("metric")) -> [ProgressChip] {
        func shown(_ value: Double, _ field: ProgressCheckDraft.Field) -> Double {
            field.isMass ? units.plottedWeight(value) : units.imperial ? value / TrainingStatsUnits.cmPerInch : value
        }
        return ProgressCheckDraft.Field.measured.compactMap { field in
            guard let value = value(field).map({ shown($0, field) }) else { return nil }
            if field.isMass, weightCarried { return ProgressChip(field: field, value: value, delta: nil, carried: true) }
            var delta: Double?
            if let older, let was = older.value(field), !(field.isMass && older.weightCarried) {
                let change = ((value - shown(was, field)) * 10).rounded() / 10
                delta = change == 0 ? nil : change
            }
            return ProgressChip(field: field, value: value, delta: delta, carried: false)
        }
    }

    func photo(_ pose: ProgressPose) -> Components.Schemas.ProgressPhoto? {
        photos.first { $0.pose == pose.rawValue }
    }

    var isAssisted: Bool { source == "assisted" }
    var wasFlexed: Bool { poseState == ProgressPoseState.flexed.rawValue }
}

extension ProgressChecks {
    /// For each pose, the newest photo any check has: a check saved with
    /// numbers only still leaves the last photos to compare against.
    var lastPhotos: [ProgressPose: Components.Schemas.ProgressPhoto] {
        var out: [ProgressPose: Components.Schemas.ProgressPhoto] = [:]
        for check in checks {
            for pose in ProgressPose.allCases where out[pose] == nil {
                out[pose] = check.photo(pose)
            }
        }
        return out
    }
}

/// The pages' dates, numbers and open words, as the person reads them. The
/// server's words are open strings: one this build does not know says nothing,
/// or something general.
enum ProgressCheckText {
    static func date(_ day: String) -> String {
        CalendarDay.date(from: day)?.formatted(.dateTime.day().month(.abbreviated).year()) ?? day
    }

    static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)))
    }

    /// A change with its sign; the minus is a true minus, as on the web.
    static func delta(_ change: Double) -> String {
        change > 0 ? "+\(number(change))" : "−\(number(-change))"
    }

    /// "18%", a half rounded up as the server rounds the range.
    static func percent(_ value: Double) -> String { "\(Int(value.rounded()).formatted())%" }

    /// "18–21%": body fat is only ever shown as a range.
    static func percentRange(_ low: Double, _ high: Double) -> String {
        "\(Int(low.rounded()).formatted())–\(percent(high))"
    }

    /// "76.6–83.4 kg", in the person's unit.
    static func massRange(_ kilograms: ClosedRange<Double>, _ units: TrainingStatsUnits) -> String {
        "\(tenths(units.plottedWeight(kilograms.lowerBound)))–\(tenths(units.plottedWeight(kilograms.upperBound))) \(units.weightUnit)"
    }

    static func tenths(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(1))) }
    static func hundredths(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(2))) }

    /// A point's value: "18–21%", "89 cm", "76.6–83.4 kg".
    static func value(_ point: ProgressTrend.Point, _ metric: ProgressMetric, _ units: TrainingStatsUnits) -> String {
        if metric == .fat { return percentRange(point.low, point.high) }
        let unit = metric.unit(units)
        return point.low == point.high
            ? "\(number(point.low)) \(unit)" : "\(tenths(point.low))–\(tenths(point.high)) \(unit)"
    }

    static func confidence(_ value: String) -> String {
        switch value {
        case "high": String(localized: "high confidence")
        case "medium": String(localized: "medium confidence")
        default: String(localized: "low confidence")
        }
    }

    static func fatConfidence(_ value: String) -> String? {
        switch value {
        case "tape_only": String(localized: "Tape only")
        case "low": String(localized: "Low confidence")
        case "moderate": String(localized: "Moderate confidence")
        case "moderate_high": String(localized: "Moderate to high confidence")
        default: nil
        }
    }

    static func source(_ value: String) -> String? {
        switch value {
        case "tape": String(localized: "From your tape measurements only. The range is the equation's published error.")
        case "photo": String(localized: "From your photos only.")
        case "hybrid": String(localized: "From your tape measurements and photos.")
        default: nil
        }
    }

    static func bmiBand(_ value: String?) -> String? {
        switch value {
        case "underweight": String(localized: "Underweight")
        case "healthy": String(localized: "Healthy")
        case "overweight": String(localized: "Overweight")
        case "obese": String(localized: "Obese")
        default: nil
        }
    }

    /// The waist-to-height band as the numbers that bound it: a position, not
    /// a verdict.
    static func waistBand(_ ratio: Double) -> String {
        if ratio < 0.5 { return String(localized: "Under \(hundredths(0.5))") }
        if ratio < 0.6 { return "\(hundredths(0.5))–\(hundredths(0.59))" }
        return String(localized: "\(hundredths(0.6)) and over")
    }

    static func light(_ value: String) -> String? {
        switch value {
        case "harsh_downlight":
            String(localized: "Hard light from above deepens shadows and can make you look leaner.")
        case "backlit": String(localized: "The light came from behind you.")
        case "dim": String(localized: "The light was dim.")
        default: nil
        }
    }

    /// Why there is no body fat for someone's age.
    static func ageGate(_ value: String?) -> String? {
        switch value {
        case "birth_date":
            String(localized: "Body fat is only worked out for adults, so it needs your date of birth.")
        case "under_18":
            String(localized: "Body fat and BMI categories are for people aged 18 and over, so they are not shown.")
        default: nil
        }
    }

    static func rejection(_ reason: String) -> String {
        switch reason {
        case "too_dark": String(localized: "The photo is too dark.")
        case "overexposed": String(localized: "The photo is too bright.")
        case "blurry": String(localized: "The photo is blurry.")
        case "loose_clothing": String(localized: "Loose clothing hides your outline.")
        case "torso_obscured": String(localized: "Your torso is partly covered.")
        case "extreme_angle": String(localized: "The camera angle is too steep.")
        case "multiple_subjects": String(localized: "There is more than one person in the photo.")
        case "non_adult_or_uncertain": String(localized: "The photo could not be confirmed to show an adult.")
        case "not_body_photo": String(localized: "The photo doesn't show a body.")
        default: String(localized: "The photos can't be read well enough.")
        }
    }

    static let scanMethods = ["dexa", "bod_pod", "hydrostatic", "mri", "other"]

    static func scanMethod(_ value: String) -> String {
        switch value {
        case "dexa": "DEXA"
        case "bod_pod": "Bod Pod"
        case "hydrostatic": String(localized: "Underwater weighing")
        case "mri": "MRI"
        default: String(localized: "Another method")
        }
    }
}
