import NorthAPI
import NorthKit
import SwiftUI

/// Log an ingredient by weight, or a whole meal from a plan.
struct LogFoodSheet: View {
    let service: NutritionServicing
    let onLogged: (FoodLog) -> Void

    @State private var query = ""
    @State private var results: [Ingredient] = []
    @State private var meals: [LoggableMeal] = []
    @State private var picked: Ingredient?
    @State private var grams = 100.0
    @State private var error: String?
    @State private var logging = false
    /// The entry id each meal was sent under: a second try after a lost
    /// answer is the same meal, not another one.
    @State private var entryIDs: [String: String] = [:]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let error { ErrorRow(error) }
                if let picked {
                    Section(picked.name) {
                        Stepper("\(Int(grams)) g", value: $grams, in: 5...2000, step: 5)
                        LabeledContent("Calories", value: String(localized: "\(Int(picked.per100g.calories * grams / 100)) kcal"))
                        Button("Log It") { log { try await service.logFood(picked.id, grams: grams) } }
                            .northProminentButton()
                            .disabled(logging)
                    }
                }
                if picked == nil, query.isEmpty {
                    Section {
                        CaptureComposer(prompt: "Two eggs and a slice of toast…") {
                            log { try await service.log() }
                        }
                    } header: {
                        Text("Describe what you ate")
                    } footer: {
                        Text("Or search for each ingredient below to log it by weight.")
                    }
                }
                if !meals.isEmpty, query.isEmpty {
                    Section("From Your Plans") {
                        ForEach(meals) { meal in
                            Button { logMeal(meal.id) } label: {
                                LabeledContent(meal.title, value: String(localized: "\(Int(meal.calories)) kcal"))
                            }
                        }
                    }
                }
                Section("Ingredients") {
                    ForEach(results, id: \.id) { ingredient in
                        Button {
                            picked = ingredient
                            grams = ingredient.servingSizeGrams > 0 ? ingredient.servingSizeGrams : 100
                        } label: {
                            LabeledContent(ingredient.name, value: String(localized: "\(Int(ingredient.per100g.calories)) kcal/100 g"))
                        }
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search ingredients")
            .navigationTitle("Log Food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .task(id: query) {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                do { results = try await service.ingredients(matching: query) } catch { self.error = error.localizedDescription }
            }
            .task { await loadMeals() }
        }
    }

    private func loadMeals() async {
        do {
            // The API counts weekdays from 0 for Sunday; Calendar from 1.
            let today = Calendar.current.component(.weekday, from: .now) - 1
            var out: [LoggableMeal] = []
            for summary in try await service.plans() {
                out += try await service.plan(summary.id).loggableMeals(today: today)
            }
            meals = out
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func logMeal(_ id: String) {
        let entryID = entryIDs[id] ?? UUID().uuidString.lowercased()
        entryIDs[id] = entryID
        log { try await service.logMeal(id, entryID: entryID) }
    }

    /// One at a time: a second tap while the first is on its way would eat it
    /// twice.
    private func log(_ action: @escaping () async throws -> FoodLog) {
        guard !logging else { return }
        logging = true
        Task {
            defer { logging = false }
            do { onLogged(try await action()); dismiss() } catch { self.error = error.localizedDescription }
        }
    }
}
