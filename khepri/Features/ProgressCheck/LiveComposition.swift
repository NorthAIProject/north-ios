import Foundation

/// Which tape equation applies. Nothing is chosen until the person or their
/// profile says so.
enum TapeEquation: String, CaseIterable, Identifiable {
    case male, female, skip
    var id: Self { self }

    var title: String {
        switch self {
        case .male: String(localized: "Male")
        case .female: String(localized: "Female")
        case .skip: String(localized: "No tape")
        }
    }
}

/// The form's live line: BMI and the tape estimate, worked out on the phone
/// while someone types. A saved result always comes from the server; this
/// repeats the server's arithmetic, and both are held to the same vectors
/// (`composition_vectors.json`).
struct LiveComposition: Equatable {
    struct Input: Equatable {
        var weightKg: Double?
        var heightCm: Double?
        var equation: TapeEquation?
        /// At the navel, where the men's equation measures.
        var waistCm: Double?
        /// At the narrowest point, where the women's equation measures.
        var waistNarrowCm: Double?
        var hipsCm: Double?
        var neckCm: Double?
        /// The equations were made for adults.
        var adult: Bool
    }

    var bmi: Double?
    var waistToHeight: Double?
    var tapePercent: Double?

    /// Outside these something was misread, so there is no answer rather
    /// than a clamped one.
    private static let possible = 3.0...65.0

    init(_ input: Input) {
        guard let height = input.heightCm, height > 0 else { return }
        if let weight = input.weightKg, weight > 0 { bmi = weight / pow(height / 100, 2) }
        if let waist = input.waistCm, waist > 0 { waistToHeight = waist / height }
        if input.adult { tapePercent = Self.navy(input, height: height) }
    }

    private static func navy(_ input: Input, height: Double) -> Double? {
        guard let neck = input.neckCm, neck > 0 else { return nil }
        let girth: Double
        let density: Double
        switch input.equation {
        case .male:
            guard let waist = input.waistCm else { return nil }
            girth = waist - neck
            density = 1.0324 - 0.19077 * log10(girth) + 0.15456 * log10(height)
        case .female:
            guard let waist = input.waistNarrowCm, let hips = input.hipsCm else { return nil }
            girth = waist + hips - neck
            density = 1.29579 - 0.35004 * log10(girth) + 0.221 * log10(height)
        case .skip, nil:
            return nil
        }
        guard girth > 0, density > 0 else { return nil }
        let percent = 495 / density - 450
        return possible.contains(percent) ? percent : nil
    }

    /// A tape estimate as the range it stands for: the equation's published
    /// standard error either side.
    static func tapeRange(_ percent: Double, equation: TapeEquation?) -> ClosedRange<Double> {
        let error = equation == .female ? 4.0 : 3.5
        return max(possible.lowerBound, percent - error)...min(possible.upperBound, percent + error)
    }

    /// What someone would weigh at a body fat level if only fat changed.
    static func weight(leanKg: ClosedRange<Double>, atPercent percent: Double) -> ClosedRange<Double> {
        let kept = 1 - percent / 100
        return (leanKg.lowerBound / kept)...(leanKg.upperBound / kept)
    }
}
