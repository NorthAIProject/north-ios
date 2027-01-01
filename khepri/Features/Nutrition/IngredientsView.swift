import NorthAPI
import NorthKit
import SwiftUI

/// Every food a meal or a log can be built from, the person's own included.
struct IngredientsView: View {
    let service: NutritionServicing
    @State private var query = ""
    @State private var results: [Ingredient] = []
    @State private var error: String?
    @State private var adding = false

    var body: some View {
        List {
            if let error { ErrorRow(error) }
            ForEach(results, id: \.id) { ingredient in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(ingredient.name)
                        if ingredient.own { Text("YOURS").font(.caption2.weight(.medium)).tracking(1.5).foregroundStyle(NorthColor.signal) }
                    }
                    let m = ingredient.per100g
                    Text("\(Int(m.calories)) kcal · P \(Int(m.proteinG)) · F \(Int(m.fatG)) · C \(Int(m.carbG)) per 100 g")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .swipeActions {
                    if ingredient.own {
                        Button("Delete", role: .destructive) {
                            Task {
                                do { try await service.deleteIngredient(ingredient.id); await search() } catch { self.error = error.localizedDescription }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Ingredients")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Search ingredients")
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Button("Add Ingredient", systemImage: "plus") { adding = true } }
        }
        .sheet(isPresented: $adding) {
            IngredientForm { name, macros in
                try await service.createIngredient(name: name, per100g: macros)
                await search()
            }
        }
        .task(id: query) {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            await search()
        }
    }

    private func search() async {
        do { results = try await service.ingredients(matching: query); error = nil } catch { self.error = error.localizedDescription }
    }
}

private struct IngredientForm: View {
    let onSave: (String, Macros) async throws -> Void
    @State private var name = ""
    // Empty until typed: a field showing 0 took typing in front of the 0,
    // so "380" became 3800.
    @State private var calories: Double?
    @State private var protein: Double?
    @State private var fat: Double?
    @State private var carbs: Double?
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                Section("Per 100 g") {
                    number(String(localized: "Calories (kcal)"), $calories)
                    number(String(localized: "Protein (g)"), $protein)
                    number(String(localized: "Fat (g)"), $fat)
                    number(String(localized: "Carbs (g)"), $carbs)
                }
                if let error { ErrorRow(error) }
            }
            .navigationTitle("New Ingredient")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            do {
                                try await onSave(name, .init(calories: calories ?? 0, proteinG: protein ?? 0,
                                                             fatG: fat ?? 0, carbG: carbs ?? 0))
                                dismiss()
                            } catch { self.error = error.localizedDescription }
                        }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || calories == nil)
                }
            }
        }
    }

    private func number(_ label: String, _ value: Binding<Double?>) -> some View {
        LabeledContent(label) {
            TextField(label, value: value, format: .number)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
        }
    }
}
