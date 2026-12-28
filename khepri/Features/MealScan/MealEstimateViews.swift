import NorthAPI
import NorthKit
import SwiftUI

enum MealEstimateText {
    /// Said on every plate: these numbers are read off a photo, and the person
    /// is about to count them.
    static func provenance(_ confidence: String) -> String {
        guard confidence != "low" else { return String(localized: "Rough estimate from a photo") }
        return String(localized: "Estimate from a photo · \(ProgressCheckText.confidence(confidence))")
    }

    static func calories(_ value: Double) -> String { String(localized: "\(Int(value.rounded())) kcal") }
    static func grams(_ value: Double) -> String { String(localized: "\(Int(value.rounded())) g") }

    static func macros(_ macros: Macros) -> String {
        String(localized: """
        Protein \(Int(macros.proteinG.rounded())) g · Carbs \(Int(macros.carbG.rounded())) g · Fat \(Int(macros.fatG.rounded())) g
        """)
    }
}

/// The plate's name, calories and macros.
struct MealEstimateHeader: View {
    let name: String
    let totals: Macros

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.headline)
            Text("about \(Int(totals.calories.rounded())) kcal")
                .font(.title2.weight(.light).monospacedDigit())
            Text(MealEstimateText.macros(totals))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A plate the coach read off a photo, inside its approval card.
struct MealEstimateSummary: View {
    let meal: MealEstimate

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            MealEstimateHeader(name: meal.name, totals: meal.totals)
            ForEach(Array(meal.items.enumerated()), id: \.offset) { _, item in
                LabeledContent {
                    Text(MealEstimateText.calories(item.calories)).monospacedDigit()
                } label: {
                    Text(item.name)
                    Text(MealEstimateText.grams(item.grams))
                }
                .font(.subheadline)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(MealEstimateText.provenance(meal.confidence))
                if let notes = meal.notes { Text(notes) }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .accessibilityIdentifier("meal-estimate")
    }
}
