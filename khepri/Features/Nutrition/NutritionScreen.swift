import NorthAPI
import NorthKit
import SwiftUI

/// Plan → Meals: what today should add up to, its planned meals each one tap
/// from logged, and the plan they come from.
struct NutritionScreen: View {
    @State private var store: MealsStore
    @State private var sheet: Sheet?
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase

    init(service: NutritionServicing = NutritionService()) {
        _store = State(initialValue: MealsStore(service: service))
    }

    private enum Sheet: Identifiable, Hashable {
        case log, scan, importPlan, build
        var id: Self { self }
    }

    var body: some View {
        List {
            if let error = store.error { ErrorRow(error) }
            if let today = store.today {
                TargetsSection(today: today)
                if today.plan != nil { slots(today) }
                eaten(today)
                plans(today)
            } else if store.error == nil {
                ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .log: LogFoodSheet(service: store.service) { _ in router.dataChanged() }
            case .scan: MealScanSheet { _ in router.dataChanged() }
            case .importPlan: PlanImportSheet(expecting: .meal)
            case .build: MealImportSheet(source: .coach) { _ in self.sheet = nil }
            }
        }
        // Again when something else logs food or changes a plan, such as a
        // plate added in the coach's chat while this screen is open.
        .task(id: router.dataVersion) { await store.load() }
        // A plan built or imported here is the one to follow now.
        .onChange(of: sheet) { _, now in if now == nil { Task { await store.load() } } }
        // The tab keeps this screen alive: a new day, or food logged somewhere
        // else, shows on coming back to it.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await store.load() } }
        }
        .onChange(of: router.selectedTab) { _, tab in
            if tab == .plan { Task { await store.load() } }
        }
        .refreshable { await store.load() }
    }

    private func change(_ run: @escaping () async -> Bool) {
        Task { if await run() { router.dataChanged() } }
    }

    private func slots(_ today: NutritionToday) -> some View {
        Section {
            if today.slots.isEmpty {
                Text("Your plan has no meals for today.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(today.slots, id: \.mealNumber) { slot in
                SlotRow(slot: slot, isLogging: slot.options.contains { store.logging.contains($0.id) }) { mealID in
                    change { await store.log(mealID) }
                }
                .swipeActions {
                    if let entry = slot.entry {
                        Button("Remove", role: .destructive) { change { await store.delete(entry.id) } }
                    }
                }
            }
        } header: {
            Text("Today's meals")
        }
    }

    private func eaten(_ today: NutritionToday) -> some View {
        Section {
            ForEach(today.others, id: \.id) { entry in
                LabeledContent {
                    Text("\(Int(entry.macros.calories)) kcal").monospacedDigit()
                } label: {
                    Text(entry.label)
                    if let grams = entry.quantityGrams { Text("\(Int(grams)) g") }
                }
                .swipeActions {
                    Button("Delete", role: .destructive) { change { await store.delete(entry.id) } }
                }
            }
            Button("Log Food", systemImage: "plus") { sheet = .log }
            Button("Scan Meal", systemImage: "camera") { sheet = .scan }
                .accessibilityHint("Estimates calories and macros from a photo of your plate")
                .accessibilityIdentifier("nutrition-scan-meal")
        } header: {
            today.plan == nil ? Text("Eaten") : Text("Also eaten")
        }
    }

    private func plans(_ today: NutritionToday) -> some View {
        Section {
            if let plan = today.plan {
                NavigationLink(value: MealsRoute.plan(plan.id)) {
                    LabeledContent(MealPlanSummary.followingTitle, value: plan.name)
                }
                .accessibilityIdentifier("meals-followed-plan")
            } else {
                Button("Build a meal plan", systemImage: "sparkles") { sheet = .build }
            }
            NavigationLink(value: MealsRoute.plans) { Label("All meal plans", systemImage: "list.bullet.rectangle") }
                .accessibilityIdentifier("meals-all-plans")
            NavigationLink(value: MealsRoute.ingredients) { Label("Ingredients", systemImage: "carrot") }
                .accessibilityIdentifier("meals-ingredients")
            Button("Import Plan", systemImage: "doc.badge.plus") { sheet = .importPlan }
                .accessibilityHint("Reads a meal plan from a file or photo")
        } header: {
            Text("Meal plan")
        }
    }
}

/// A screen pushed from Plan → Meals.
enum MealsRoute: Hashable {
    case plans, ingredients, goal
    case plan(String)
}

/// Calories and macros against the day's target.
private struct TargetsSection: View {
    let today: NutritionToday

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(today.totals.calories.formatted(.number.precision(.fractionLength(0))))
                        .font(.system(.largeTitle, weight: .light).monospacedDigit())
                    Text(today.target.map { String(localized: "of \(Int($0.calories)) kcal") } ?? String(localized: "kcal"))
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("meals-calories")
                if let target = today.target {
                    Gauge(value: min(today.totals.calories, target.calories), in: 0...max(target.calories, 1)) { EmptyView() }
                        .gaugeStyle(.linearCapacity)
                        .tint(NorthColor.Day.food)
                        .accessibilityHidden(true)
                }
                MacroRow(macros: today.totals, goal: today.target)
            }
            .padding(.vertical, 4)
            if today.target == nil {
                NavigationLink(value: MealsRoute.goal) { Label("Set a daily target", systemImage: "target") }
            }
        } footer: {
            if let synced = today.synced {
                Text("\(Int(synced.calories)) kcal came from Apple Health or another app.")
            }
        }
    }
}

/// One of today's planned meals: what it adds, and Log until it is eaten.
private struct SlotRow: View {
    let slot: MealSlot
    let isLogging: Bool
    let log: (_ mealID: String) -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: slot.name)
                Text(verbatim: detail).font(.subheadline).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            if slot.entry != nil {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(NorthColor.success)
                    .accessibilityLabel("Logged")
            } else if isLogging {
                ProgressView()
            } else if slot.options.count > 1 {
                Menu("Log") {
                    ForEach(slot.options, id: \.id) { option in
                        Button { log(option.id) } label: {
                            Text(verbatim: option.label ?? slot.name)
                            Text(verbatim: Self.line(option.macros))
                        }
                    }
                }
                .modifier(LogButtonStyle(meal: slot.name, number: slot.mealNumber))
            } else if let only = slot.options.first {
                Button("Log") { log(only.id) }
                    .modifier(LogButtonStyle(meal: slot.name, number: slot.mealNumber))
            }
        }
        .sensoryFeedback(.success, trigger: slot.entry?.id) { _, new in new != nil }
    }

    private var detail: String {
        let macros = slot.entry?.macros ?? slot.options.first?.macros
        return [macros.map(Self.line), slot.optional ? String(localized: "Optional") : nil]
            .compactMap(\.self).joined(separator: " · ")
    }

    private static func line(_ macros: Macros) -> String {
        String(localized: "\(Int(macros.calories.rounded())) kcal · \(Int(macros.proteinG.rounded())) g protein")
    }
}

private struct LogButtonStyle: ViewModifier {
    let meal: String
    let number: Int

    func body(content: Content) -> some View {
        content
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .accessibilityLabel("Log \(meal)")
            .accessibilityIdentifier("log-meal-\(number)")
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
