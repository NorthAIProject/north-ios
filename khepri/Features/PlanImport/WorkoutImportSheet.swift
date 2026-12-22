import NorthAPI
import SwiftUI

/// Checks a workout plan read from a file, then saves it.
///
/// Nothing reaches the plan list until Save. Cancel drops the draft, which only
/// ever lived here.
struct WorkoutImportSheet: View {
    let notes: [String]
    /// Whether another plan from the same file waits behind this one.
    let isLast: Bool
    var service: PlanImportServicing
    /// Called once, with whether the plan was saved.
    let onFinished: (Bool) -> Void

    @State private var draft: EditableWorkoutDraft
    @State private var saving = false
    @State private var error: String?

    init(draft: WorkoutImportDraft, notes: [String] = [], isLast: Bool = true,
         service: PlanImportServicing = PlanImportService(), onFinished: @escaping (Bool) -> Void) {
        _draft = State(initialValue: EditableWorkoutDraft(draft))
        self.notes = notes
        self.isLast = isLast
        self.service = service
        self.onFinished = onFinished
    }

    var body: some View {
        NavigationStack {
            WorkoutImportReview(draft: $draft, notes: notes, error: error)
                .navigationTitle("Import Plan")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(isLast ? String(localized: "Cancel") : String(localized: "Skip")) { onFinished(false) }
                            .disabled(saving)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { Task { await save() } }
                            .disabled(saving || !draft.isReadyToSave)
                    }
                }
                .overlay {
                    if saving { ImportProgressOverlay(title: String(localized: "Saving…")) }
                }
                .interactiveDismissDisabled()
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        do {
            _ = try await service.commitWorkout(draft.draft)
            onFinished(true)
        } catch {
            self.error = error.importMessage
        }
    }
}
