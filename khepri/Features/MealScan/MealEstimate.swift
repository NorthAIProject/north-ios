import Foundation
import NorthAPI

typealias MealEstimate = Components.Schemas.MealEstimate
typealias MealEstimateItem = Components.Schemas.MealEstimateItem
typealias MealScan = Components.Schemas.MealScan
typealias LogEstimateRequest = Components.Schemas.LogEstimateRequest

extension ToolApproval {
    /// Every call is a plate read off a photo, so the card shows the plate.
    var isMeal: Bool { !calls.isEmpty && calls.allSatisfy { $0.meal != nil } }
}

/// A scanned plate while the person corrects it.
///
/// Changing a food's grams scales its nutrients with them, and the server works
/// out the calories again when the plate is added.
nonisolated struct MealScanDraft: Equatable, Sendable {
    /// What the server takes for one food's weight.
    static let gramsRange = 1...2000

    struct Line: Identifiable, Equatable, Sendable {
        let id: Int
        let estimated: MealEstimateItem
        /// What is in the field, which may be nothing while it is being typed.
        var gramsText: String

        var grams: Int? {
            Int(gramsText).flatMap { MealScanDraft.gramsRange.contains($0) ? $0 : nil }
        }

        /// The food at the weight in the field, or nil while that is no weight.
        var item: MealEstimateItem? {
            guard let grams, estimated.grams > 0 else { return nil }
            // Untouched, it goes back exactly as it came.
            guard grams != MealScanDraft.shown(estimated.grams) else { return estimated }
            let factor = Double(grams) / estimated.grams
            var scaled = estimated
            scaled.grams = Double(grams)
            scaled.calories *= factor
            scaled.proteinG *= factor
            scaled.carbG *= factor
            scaled.fatG *= factor
            scaled.alcoholG = estimated.alcoholG.map { $0 * factor }
            return scaled
        }
    }

    /// Made once a scan, and sent again on every retry of Add, so a lost answer
    /// cannot put the plate in the log twice.
    let id: String
    let name: String
    let confidence: String
    let notes: String?
    var lines: [Line]

    init(_ estimate: MealEstimate, id: UUID = UUID()) {
        self.id = id.uuidString.lowercased()
        name = estimate.name
        confidence = estimate.confidence
        notes = estimate.notes
        lines = estimate.items.enumerated().map { index, item in
            Line(id: index, estimated: item, gramsText: String(Self.shown(item.grams)))
        }
    }

    var totals: Macros {
        lines.compactMap(\.item).reduce(into: Macros(calories: 0, proteinG: 0, fatG: 0, carbG: 0)) { sum, item in
            sum.calories += item.calories
            sum.proteinG += item.proteinG
            sum.fatG += item.fatG
            sum.carbG += item.carbG
        }
    }

    /// The plate to add, or nil while there is nothing on it or a weight is
    /// missing.
    var request: LogEstimateRequest? {
        let items = lines.compactMap(\.item)
        guard !items.isEmpty, items.count == lines.count else { return nil }
        return .init(id: id, name: name, items: items)
    }

    /// A weight as the field shows it. A trace of oil is still a gram.
    private static func shown(_ grams: Double) -> Int { max(1, Int(grams.rounded())) }
}
