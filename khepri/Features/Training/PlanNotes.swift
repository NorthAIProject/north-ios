import NorthAPI
import NorthKit
import SwiftUI

/// Why the plan is the way it is and how to follow it, with anything that no
/// longer fits what was asked for.
struct PlanNotesSheet: View {
    let plan: PlanDetail
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if !plan.rationale.isEmpty {
                    Section { Text(plan.rationale).textSelection(.enabled) }
                }
                if !plan.problems.isEmpty {
                    Section {
                        ForEach(plan.problems, id: \.self) { problem in
                            Label(problem, systemImage: "exclamationmark.triangle").font(.subheadline)
                        }
                    } header: {
                        Text("Worth a look")
                    } footer: {
                        Text("Where the plan no longer matches what you asked for. Edits are yours to make; nothing is changed for you.")
                    }
                }
            }
            .navigationTitle("Rules & notes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

/// How the plan reads: its name, its days' names and its notes. What it
/// trains does not change here.
struct PlanDetailsSheet: View {
    let store: TrainingStore
    let plan: PlanDetail
    @State private var name: String
    @State private var notes: String
    @State private var days: [String]
    @State private var saving = false
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss

    init(store: TrainingStore, plan: PlanDetail) {
        self.store = store
        self.plan = plan
        _name = State(initialValue: plan.name)
        _notes = State(initialValue: plan.rationale)
        _days = State(initialValue: plan.days.map(\.focus))
    }

    var body: some View {
        NavigationStack {
            Form {
                if failed { ErrorRow(store.notice ?? String(localized: "That was not saved. Try again.")) }
                Section("Name") {
                    TextField("Plan name", text: $name)
                }
                Section("Days") {
                    ForEach(plan.days.indices, id: \.self) { index in
                        LabeledContent(WeekdayName.display(plan.days[index].weekday)) {
                            TextField("Day name", text: $days[index]).multilineTextAlignment(.trailing)
                        }
                    }
                }
                Section("Rules & notes") {
                    TextField("Notes", text: $notes, axis: .vertical).lineLimit(4...16)
                }
            }
            .navigationTitle("Edit details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saving = true
                        Task {
                            // Not saved keeps the sheet, and what was typed.
                            if await store.describe(changes) { dismiss() } else { saving = false; failed = true }
                        }
                    }
                    .disabled(saving || !isComplete)
                }
            }
        }
    }

    private var isComplete: Bool {
        ([name] + days).allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// Only what was changed, so an edit made elsewhere meanwhile to the rest
    /// stays.
    private var changes: Components.Schemas.PlanDescription {
        let renamed = plan.days.indices.filter { days[$0] != plan.days[$0].focus }
        return .init(
            name: name == plan.name ? nil : name,
            rationale: notes == plan.rationale ? nil : notes,
            days: renamed.isEmpty ? nil : renamed.map { .init(dayIndex: $0, focus: days[$0]) }
        )
    }
}
