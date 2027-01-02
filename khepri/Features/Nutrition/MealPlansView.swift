import NorthAPI
import NorthKit
import SwiftUI

/// The person's meal plans, and making a new one.
struct MealPlansView: View {
    let service: NutritionServicing
    @State private var plans: [MealPlanSummary] = []
    @State private var error: String?
    @State private var creating = false
    @State private var importing = false
    @State private var building = false
    @Environment(AppRouter.self) private var router

    var body: some View {
        List {
            if let error { ErrorRow(error) }
            ForEach(plans, id: \.id) { plan in
                NavigationLink(value: MealsRoute.plan(plan.id)) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Text(plan.name)
                            if plan.following { Text(MealPlanSummary.followingTitle).northEyebrow(NorthColor.signal) }
                        }
                        Text("\(plan.planType.title) · \(plan.dayCount == 1 ? String(localized: "1 day") : String(localized: "\(plan.dayCount) days")) · \(plan.mode.title)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .contextMenu { if !plan.following { followButton(plan) } }
                .swipeActions(edge: .leading) { if !plan.following { followButton(plan) } }
                .swipeActions {
                    Button("Delete", role: .destructive) {
                        Task {
                            do { try await service.deletePlan(plan.id); await load(); router.dataChanged() } catch { self.error = error.localizedDescription }
                        }
                    }
                }
            }
            Button("New Plan", systemImage: "plus") { creating = true }
            Button("Import Plan", systemImage: "doc.badge.plus") { importing = true }
            Button("Build with AI", systemImage: "sparkles") { building = true }
                .accessibilityIdentifier("meal-plans.build")
        }
        .sheet(isPresented: $creating, onDismiss: { Task { await load() } }) {
            NewPlanSheet(service: service)
        }
        .sheet(isPresented: $importing, onDismiss: { Task { await load() } }) {
            PlanImportSheet(expecting: .meal)
        }
        .sheet(isPresented: $building, onDismiss: { Task { await load() } }) {
            MealImportSheet(source: .coach) { _ in building = false }
        }
        .navigationTitle("Meal plans")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
    }

    private func followButton(_ plan: MealPlanSummary) -> some View {
        Button("Follow", systemImage: "checkmark.circle") {
            Task {
                do { try await service.follow(plan: plan.id); await load(); router.dataChanged() } catch { self.error = error.localizedDescription }
            }
        }
        .tint(NorthColor.success)
    }

    private func load() async {
        do { plans = try await service.plans(); error = nil } catch { self.error = error.localizedDescription }
    }
}

/// A new plan: easy takes a carb level and a number of days, advanced also a
/// custom carb share and chosen weekdays. Shares and grams come from the
/// server's plan options, worked out from the person's macro target.
private struct NewPlanSheet: View {
    let service: NutritionServicing
    @State private var options: MealPlanOptions?
    @State private var name = ""
    @State private var mode = MealPlanMode.easy
    @State private var planType = MealPlanType.midCarb
    @State private var customPct = 40.0
    @State private var dayCount = 7
    @State private var weekdays: Set<Int> = [1, 2, 3, 4, 5]
    @State private var error: String?
    @State private var saving = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if let error { ErrorRow(error) }
                if let options {
                    if let target = options.target {
                        Section("Your daily target") { TargetRow(target: target) }
                        form(options)
                    } else {
                        Section {
                            NavigationLink("Work out your macro target") { BodyAndGoalScreen() }
                        } footer: {
                            Text("Meal plans are built on the daily target from Body & Goal.")
                        }
                    }
                } else if error == nil {
                    ProgressView()
                }
            }
            .navigationTitle("New Meal Plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") { Task { await create() } }
                        .disabled(!canCreate)
                }
            }
            .task { await loadOptions() }
            // Reloaded on the way back from Body & Goal, where a target may
            // just have been worked out.
            .onAppear { if options?.target == nil { Task { await loadOptions() } } }
        }
    }

    @ViewBuilder
    private func form(_ options: MealPlanOptions) -> some View {
        Section {
            TextField("Name, e.g. Training weeks", text: $name)
            Picker("Mode", selection: $mode) {
                Text("Easy").tag(MealPlanMode.easy)
                Text("Advanced").tag(MealPlanMode.advanced)
            }
            .pickerStyle(.segmented)
        } footer: {
            mode == .easy
                ? Text("Pick a carb level and a number of days. Every day gets the same target, and nothing can go over it.")
                : Text("Choose weekdays and a custom carb share; each day can get its own target, and you can go over once you confirm.")
        }
        Section("Carbs") {
            Picker("Plan type", selection: $planType) {
                ForEach(options.planTypes.filter { !$0.advancedOnly || mode == .advanced }, id: \.id) { option in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(option.id.title)
                        Text(option.detail).font(.caption).foregroundStyle(.secondary)
                    }
                    .tag(option.id)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            if planType == .custom {
                Stepper("\(Int(customPct))% of your carbs", value: $customPct, in: 0...100, step: 5)
            }
        }
        .onChange(of: mode) { _, mode in if mode == .easy, planType == .custom { planType = .midCarb } }
        if mode == .easy {
            Section {
                Stepper(dayCount == 1 ? String(localized: "1 day") : String(localized: "\(dayCount) days"), value: $dayCount, in: 1...options.maxDays)
            } footer: {
                Text("Days start on Monday.")
            }
        } else {
            Section("Weekdays") {
                ForEach(MealPlanDay.mondayFirst, id: \.self) { weekday in
                    Toggle(Calendar.current.standaloneWeekdaySymbols[weekday], isOn: Binding(
                        get: { weekdays.contains(weekday) },
                        set: { isOn in if isOn { weekdays.insert(weekday) } else { weekdays.remove(weekday) } }
                    ))
                }
            }
        }
    }

    private var canCreate: Bool {
        options?.target != nil && !saving && !name.trimmingCharacters(in: .whitespaces).isEmpty
            && (mode == .easy || !weekdays.isEmpty)
    }

    private func loadOptions() async {
        do { options = try await service.planOptions(); error = nil } catch { self.error = error.localizedDescription }
    }

    private func create() async {
        saving = true
        defer { saving = false }
        let request = MealPlanRequest(
            name: name, planType: planType, customCarbPct: planType == .custom ? customPct : nil, mode: mode,
            dayCount: mode == .easy ? dayCount : nil,
            weekdays: mode == .advanced ? MealPlanDay.mondayFirst.filter(weekdays.contains) : nil
        )
        do { _ = try await service.createPlan(request); dismiss() } catch { self.error = error.localizedDescription }
    }
}

/// A macro target in one line: calories, then grams of each macro.
struct TargetRow: View {
    let target: Macros

    var body: some View {
        Text("\(Int(target.calories)) kcal · \(Int(target.proteinG)) g protein · \(Int(target.carbG)) g carbs · \(Int(target.fatG)) g fat")
            .font(.subheadline.monospacedDigit())
    }
}

extension Components.Schemas.MealPlanTypeOption {
    /// "26–45% of your carbs · about 92 g a day".
    var detail: String {
        guard let grams = defaultCarbG else { return String(localized: "\(Int(minPct))–\(Int(maxPct))% of your carbs") }
        return String(localized: "\(Int(minPct))–\(Int(maxPct))% of your carbs · about \(Int(grams.rounded())) g a day")
    }
}

extension MealPlanType {
    var title: String {
        switch self {
        case .noCarb: String(localized: "No carb")
        case .lowCarb: String(localized: "Low carb")
        case .midCarb: String(localized: "Mid carb")
        case .highCarb: String(localized: "High carb")
        case .custom: String(localized: "Custom", comment: "Meal plan type with a custom carb share")
        }
    }
}

extension MealPlanSummary {
    /// Marks the plan today's meals come from.
    static var followingTitle: String {
        String(localized: "meals.following", defaultValue: "Following", comment: "The meal plan being followed, as a label")
    }
}

extension MealPlanMode {
    var title: String { self == .easy ? String(localized: "Easy", comment: "Meal plan mode") : String(localized: "Advanced", comment: "Meal plan mode") }
}
