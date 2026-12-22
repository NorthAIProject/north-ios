import NorthAPI
import SwiftUI

/// Import a plan: pick a file or photo, check what was read, save.
///
/// The person never says what the file is. The server finds the workout plan,
/// the meal plan or both, and each is reviewed and saved in turn. `expecting`
/// is only the screen this was opened from, tried first.
struct PlanImportSheet: View {
    let expecting: PlanKind
    var service: PlanImportServicing = PlanImportService()
    var onSaved: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @Environment(AppRouter.self) private var router
    /// Read and still to be reviewed, in order.
    @State private var waiting: [ImportedPlan] = []
    @State private var unread: String?
    @State private var picking = false
    @State private var reading = false
    @State private var error: String?

    var body: some View {
        if let plan = waiting.first {
            review(plan).id(plan.kind)
        } else {
            start
        }
    }

    @ViewBuilder
    private func review(_ plan: ImportedPlan) -> some View {
        let notes = [note(for: plan), unread].compactMap(\.self)
        let isLast = waiting.count == 1
        switch plan {
        case .workout(let draft):
            WorkoutImportSheet(draft: draft, notes: notes, isLast: isLast, service: service) { saved in finish(saved: saved) }
        case .meal(let draft):
            MealImportSheet(source: .file(draft), notes: notes, isLast: isLast, service: service) { saved in finish(saved: saved) }
        }
    }

    /// Says what was found when it isn't what the screen was about.
    private func note(for plan: ImportedPlan) -> String? {
        if waiting.count > 1 {
            return String(localized: "This file has a workout plan and a meal plan. Check them one at a time.")
        }
        guard plan.kind != expecting else { return nil }
        switch plan.kind {
        case .workout: return String(localized: "This is a workout plan. Once saved, it's in Training.")
        case .meal: return String(localized: "This is a meal plan. Once saved, it's in Nutrition.")
        }
    }

    /// The plan in hand was saved or passed over: on to the next, if any.
    private func finish(saved: Bool) {
        if saved {
            onSaved()
            router.dataChanged()
        }
        waiting.removeFirst()
        if waiting.isEmpty { dismiss() }
    }

    private var start: some View {
        NavigationStack {
            Form {
                Section {
                    Button("Choose File or Photo", systemImage: "doc.badge.plus") { picking = true }
                        .disabled(reading)
                } footer: {
                    Text("""
                        A workout plan, a meal plan, or both in one file. \
                        Nothing is saved until you've checked it.
                        """)
                }
                if let error { ErrorRow(error) }
            }
            .navigationTitle("Import Plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(reading)
                }
            }
            .importSourcePicker(isPresented: $picking) { file in
                Task { await read(file) }
            } onError: { message in
                error = message
            }
            .overlay {
                if reading {
                    ImportProgressOverlay(
                        title: String(localized: "Reading your plan…"),
                        detail: String(localized: "A document or photo can take up to a minute.")
                    )
                }
            }
            .interactiveDismissDisabled(reading)
        }
    }

    private func read(_ file: ImportFile) async {
        reading = true
        defer { reading = false }
        do {
            let found = try await service.parse(filename: file.filename, data: file.data, expecting: expecting)
            error = nil
            unread = found.unread
            waiting = found.plans(first: expecting)
        } catch {
            self.error = error.importMessage
        }
    }
}

/// What a file can be a plan of.
enum PlanKind: String {
    case workout
    case meal
}

/// One plan read out of a file.
enum ImportedPlan: Equatable {
    case workout(WorkoutImportDraft)
    case meal(MealImportDraft)

    var kind: PlanKind {
        switch self {
        case .workout: .workout
        case .meal: .meal
        }
    }
}

extension PlanImportDrafts {
    /// The plans found, the expected kind first.
    func plans(first expected: PlanKind) -> [ImportedPlan] {
        let found = [workout.map(ImportedPlan.workout), meal.map(ImportedPlan.meal)].compactMap(\.self)
        return found.filter { $0.kind == expected } + found.filter { $0.kind != expected }
    }
}

/// Notes shown above a draft under review.
struct ImportNotesSection: View {
    let notes: [String]

    var body: some View {
        if !notes.isEmpty {
            Section {
                ForEach(notes, id: \.self) { Label($0, systemImage: "info.circle").font(.subheadline) }
            }
        }
    }
}
