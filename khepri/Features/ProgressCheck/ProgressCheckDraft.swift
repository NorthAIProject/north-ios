import Foundation
import NorthAPI

/// How the person stood. Flexed photos read leaner, so the two never share a
/// trend.
enum ProgressPoseState: String, CaseIterable, Identifiable {
    case relaxed, flexed
    var id: Self { self }

    var title: String {
        self == .relaxed ? String(localized: "Relaxed") : String(localized: "Flexed")
    }
}

/// What the calculator already knows about the person.
struct ProgressPerson: Equatable {
    /// Why there is no body fat: "birth_date", "under_18", or nil for an adult.
    var ageGate: String? = "birth_date"
    var weightKg: Double?
    var heightCm: Double?
    var sex: String?

    /// The equation a first check starts on.
    var equation: TapeEquation? { sex.flatMap(TapeEquation.init).flatMap { $0 == .skip ? nil : $0 } }
}

/// The numbers half of a new progress check, as typed, in the person's units.
///
/// Fields hold text rather than numbers so a half-typed "82," survives, and
/// either decimal mark reads, as on the web.
struct ProgressCheckDraft: Equatable {
    enum Field: String, CaseIterable, Identifiable {
        case height, weight, waist, waistNarrow = "waist_narrow", neck, hips, chest, thigh, arm
        var id: Self { self }

        var isMass: Bool { self == .weight }

        var title: String {
            switch self {
            case .height: String(localized: "Height")
            case .weight: String(localized: "Weight")
            case .waist: String(localized: "Waist")
            case .waistNarrow: String(localized: "Narrowest waist")
            case .neck: String(localized: "Neck")
            case .hips: String(localized: "Hips")
            case .chest: String(localized: "Chest")
            case .thigh: String(localized: "Thigh")
            case .arm: String(localized: "Arm")
            }
        }

        /// Where to hold the tape, for the ones the equations rest on.
        var help: String? {
            switch self {
            case .waist: String(localized: "At the navel, relaxed, tape level.")
            case .waistNarrow: String(localized: "The narrowest point between ribs and navel.")
            case .neck: String(localized: "Just below the larynx, tape sloping slightly down to the front.")
            default: nil
            }
        }

        /// What the server accepts, in kilograms or centimetres.
        var bounds: ClosedRange<Double> {
            switch self {
            case .height: 50...250
            case .weight: 20...400
            case .waist, .waistNarrow: 40...250
            case .neck: 20...80
            case .hips, .chest: 50...250
            case .thigh: 25...120
            case .arm: 15...80
            }
        }

        /// The server's name for the field in a refusal.
        var serverKey: String { self == .weight ? "weight_kg" : "\(rawValue)_cm" }

        /// The ones a saved check is compared on. Height is not among them:
        /// it is an input to the arithmetic, not progress.
        static let measured = allCases.filter { $0 != .height }
    }

    var measuredOn: Date = .now
    var values: [Field: String] = [:]
    var equation: TapeEquation?
    var pose: ProgressPoseState = .relaxed
    var units = TrainingStatsUnits("metric")

    // MARK: Layout

    /// The tape measurements the chosen equation needs.
    var tapeFields: [Field] {
        switch equation {
        case .male: [.waist, .neck]
        case .female: [.waist, .waistNarrow, .hips, .neck]
        case .skip, nil: [.waist]
        }
    }

    /// The rest, under "More measurements".
    var moreFields: [Field] {
        equation == .female ? [.chest, .thigh, .arm] : [.hips, .chest, .thigh, .arm]
    }

    /// Only the fields on screen count: one typed before the equation
    /// changed, and hidden since, is not sent.
    private var shownFields: [Field] { [.height, .weight] + tapeFields + moreFields }

    // MARK: Reading

    static func number(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        // Digits and one mark only: Double alone also reads "1e2" and "0x10".
        guard trimmed.wholeMatch(of: #/\d+\.?\d*|\.\d+/#) != nil else { return nil }
        return Double(trimmed)
    }

    /// A field in kilograms or centimetres, or nil when it is blank, not a
    /// number, or hidden.
    func number(_ field: Field) -> Double? {
        guard shownFields.contains(field) else { return nil }
        return Self.number(values[field] ?? "").map { metric($0, field) }
    }

    private func metric(_ value: Double, _ field: Field) -> Double {
        guard units.imperial else { return (value * 10).rounded() / 10 }
        let converted = field.isMass ? value / LiftMath.poundsPerKg : value * TrainingStatsUnits.cmPerInch
        return (converted * 10).rounded() / 10
    }

    /// Why a field cannot be sent, in the person's language and unit.
    func problem(_ field: Field) -> String? {
        let text = (values[field] ?? "").trimmingCharacters(in: .whitespaces)
        guard shownFields.contains(field), !text.isEmpty else { return nil }
        guard let value = number(field) else { return String(localized: "Enter a number.") }
        guard !field.bounds.contains(value) else { return nil }
        let bounds = shownBounds(field)
        return String(localized: "Enter a number from \(bounds.lowerBound.formatted()) to \(bounds.upperBound.formatted()).")
    }

    /// The bounds as whole numbers in the person's unit, just inside what
    /// the server accepts.
    func shownBounds(_ field: Field) -> ClosedRange<Int> {
        let scale = !units.imperial ? 1 : field.isMass ? LiftMath.poundsPerKg : 1 / TrainingStatsUnits.cmPerInch
        return Int((field.bounds.lowerBound * scale).rounded(.up))...Int((field.bounds.upperBound * scale).rounded(.down))
    }

    var problems: [Field: String] {
        Dictionary(uniqueKeysWithValues: shownFields.compactMap { field in problem(field).map { (field, $0) } })
    }

    var hasMeasurement: Bool {
        Field.measured.contains { number($0) != nil }
    }

    // MARK: Working out

    /// BMI and the tape estimate so far; a blank weight or height falls back
    /// to the one on file.
    func live(_ person: ProgressPerson) -> LiveComposition {
        let sound = problems
        func value(_ field: Field) -> Double? { sound[field] == nil ? number(field) : nil }
        return LiveComposition(.init(
            weightKg: value(.weight) ?? person.weightKg,
            heightCm: value(.height) ?? person.heightCm,
            equation: equation,
            waistCm: value(.waist),
            waistNarrowCm: value(.waistNarrow),
            hipsCm: value(.hips),
            neckCm: value(.neck),
            adult: person.ageGate == nil
        ))
    }

    /// What is saved. Nothing on this form is filled in from a photo, so the
    /// list of such fields is always empty. A pose belongs to photos: on a
    /// check without any it would only move it to another trend. Today is left
    /// for the server to fill in: the account's day can differ from the phone's.
    func input(today: Date = .now, withPhotos: Bool, estimateID: String? = nil) -> ProgressCheckInput {
        ProgressCheckInput(
            measuredOn: Calendar.current.isDate(measuredOn, inSameDayAs: today) ? nil : CalendarDay.string(from: measuredOn),
            weightKg: number(.weight),
            waistCm: number(.waist),
            hipsCm: number(.hips),
            chestCm: number(.chest),
            thighCm: number(.thigh),
            armCm: number(.arm),
            neckCm: number(.neck),
            waistNarrowCm: number(.waistNarrow),
            heightCm: number(.height),
            equationProfile: equation?.rawValue,
            poseState: withPhotos ? pose.rawValue : nil,
            estimatedFields: [],
            photoEstimateId: estimateID
        )
    }

    /// What goes to the model beside the photos, named one by one: it must
    /// never see a tape measurement, or the two could not be compared.
    func setup(_ person: ProgressPerson) -> Components.Schemas.BodyFatSetup {
        .init(
            heightCm: number(.height) ?? person.heightCm,
            weightKg: number(.weight) ?? person.weightKg,
            equationProfile: equation?.rawValue,
            poseState: pose.rawValue
        )
    }
}
