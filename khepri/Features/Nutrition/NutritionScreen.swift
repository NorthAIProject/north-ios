import NorthAPI
import NorthKit
import SwiftUI

/// What you ate today against your goal, your meal plans, and the
/// ingredients both are built from.
struct NutritionScreen: View {
    var service: NutritionServicing = NutritionService()

    enum Part: String, CaseIterable, Identifiable {
        case today = "Today", plans = "Plans", ingredients = "Ingredients"
        var id: String { rawValue }

        var title: String {
            switch self {
            case .today: String(localized: "Today")
            case .plans: String(localized: "Plans")
            case .ingredients: String(localized: "Ingredients")
            }
        }
    }

    @State private var part = Part.today

    var body: some View {
        VStack(spacing: 0) {
            Picker("Section", selection: $part) {
                ForEach(Part.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            switch part {
            case .today: FoodLogView(service: service)
            case .plans: MealPlansView(service: service)
            case .ingredients: IngredientsView(service: service)
            }
        }
        .navigationTitle("Nutrition")
    }
}

// MARK: - Today

private struct FoodLogView: View {
    let service: NutritionServicing
    @State private var log: FoodLog?
    @State private var error: String?
    @State private var adding = false
    @State private var importing = false
    @State private var scanning = false
    @Environment(AppRouter.self) private var router

    var body: some View {
        List {
            if let error { ErrorRow(error) }
            if let log {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(log.totals.calories.formatted(.number.precision(.fractionLength(0))))
                                .font(.system(size: 36, weight: .light).monospacedDigit())
                            Text(log.progress.map { String(localized: "of \(Int($0.goal.calories)) kcal") } ?? String(localized: "kcal")).foregroundStyle(.secondary)
                        }
                        if let goal = log.progress?.goal {
                            Gauge(value: min(log.totals.calories, goal.calories), in: 0...max(goal.calories, 1)) { EmptyView() }
                                .gaugeStyle(.linearCapacity)
                                .tint(NorthColor.Day.food)
                        }
                        MacroRow(macros: log.totals, goal: log.progress?.goal)
                        if let summary = log.progress?.summary { Text(summary).font(.subheadline).foregroundStyle(.secondary) }
                    }
                    .padding(.vertical, 4)
                } footer: {
                    if log.progress == nil {
                        Text("Set a macro goal in Settings → Body & Goal to see how today compares.")
                    } else if let recommendation = log.progress?.recommendation {
                        Text(recommendation)
                    }
                }
                Section("Eaten") {
                    if log.entries.isEmpty { Text("Nothing logged yet today.").foregroundStyle(.secondary) }
                    ForEach(log.entries, id: \.id) { entry in
                        LabeledContent {
                            Text("\(Int(entry.macros.calories)) kcal").monospacedDigit()
                        } label: {
                            Text(entry.label)
                            if let grams = entry.quantityGrams { Text("\(Int(grams)) g") }
                        }
                        .swipeActions {
                            Button("Delete", role: .destructive) { Task { await run { try await service.deleteEntry(entry.id) } } }
                        }
                    }
                    Button("Log Food", systemImage: "plus") { adding = true }
                    Button("Scan Meal", systemImage: "camera") { scanning = true }
                        .accessibilityHint("Estimates calories and macros from a photo of your plate")
                        .accessibilityIdentifier("nutrition-scan-meal")
                    Button("Import Plan", systemImage: "doc.badge.plus") { importing = true }
                        .accessibilityHint("Reads a meal plan from a file or photo")
                }
            } else if error == nil {
                ProgressView()
            }
        }
        .sheet(isPresented: $adding) {
            LogFoodSheet(service: service) { newLog in log = newLog }
        }
        .sheet(isPresented: $importing) {
            PlanImportSheet(expecting: .meal)
        }
        .sheet(isPresented: $scanning) {
            MealScanSheet { newLog in
                log = newLog
                router.dataChanged()
            }
        }
        // Again when something else logs food, such as a plate added in the
        // coach's chat while this screen is open.
        .task(id: router.dataVersion) { await run { try await service.log() } }
        .refreshable { await run { try await service.log() } }
    }

    private func run(_ load: () async throws -> FoodLog) async {
        do {
            log = try await load()
            error = nil
        } catch {
            // Replaced by a newer load, which has the answer.
            guard !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
    }
}

private struct MacroRow: View {
    let macros: Macros
    let goal: Macros?

    var body: some View {
        HStack(spacing: 24) {
            item(String(localized: "PROTEIN"), macros.proteinG, goal?.proteinG)
            item(String(localized: "FAT", comment: "The macronutrient, as a small caps label"), macros.fatG, goal?.fatG)
            item(String(localized: "CARBS"), macros.carbG, goal?.carbG)
        }
    }

    private func item(_ label: String, _ value: Double, _ target: Double?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(target.map { String(localized: "\(Int(value))/\(Int($0)) g") } ?? String(localized: "\(Int(value)) g")).font(.subheadline.monospacedDigit())
            Text(label).font(.caption2.weight(.medium)).tracking(1.5).foregroundStyle(.secondary)
        }
    }
}

/// Log an ingredient by weight, or a whole meal from a plan.
private struct LogFoodSheet: View {
    let service: NutritionServicing
    let onLogged: (FoodLog) -> Void

    @State private var query = ""
    @State private var results: [Ingredient] = []
    @State private var meals: [LoggableMeal] = []
    @State private var picked: Ingredient?
    @State private var grams = 100.0
    @State private var error: String?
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
                            Button { log { try await service.logMeal(meal.id) } } label: {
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

    private func log(_ action: @escaping () async throws -> FoodLog) {
        Task {
            do { onLogged(try await action()); dismiss() } catch { self.error = error.localizedDescription }
        }
    }
}

// MARK: - Ingredients

private struct IngredientsView: View {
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
