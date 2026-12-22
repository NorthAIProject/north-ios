import NorthAPI
import SwiftUI

/// Checks a meal plan's foods against what's left of the macro target, then
/// saves it. The plan was read from a file, or the coach builds one here.
///
/// A built plan arrives as the same draft a file does, so it is reviewed and
/// saved by the same screen.
///
/// The target is only read. A day over it is refused on save exactly as it is
/// when building a plan by hand: always on an easy plan, until confirmed on an
/// advanced one.
struct MealImportSheet: View {
    /// Where the draft comes from.
    enum Source {
        case file(MealImportDraft)
        case coach
    }

    let source: Source
    let notes: [String]
    /// Whether another plan from the same file waits behind this one.
    let isLast: Bool
    var service: PlanImportServicing
    /// Called once, with whether the plan was saved.
    let onFinished: (Bool) -> Void

    @State private var draft: EditableMealDraft?
    @State private var working: String?
    @State private var error: String?
    @State private var overage: MacroOverage?
    @State private var previewTask: Task<Void, Never>?

    init(source: Source, notes: [String] = [], isLast: Bool = true,
         service: PlanImportServicing = PlanImportService(), onFinished: @escaping (Bool) -> Void) {
        if case .file(let draft) = source { _draft = State(initialValue: EditableMealDraft(draft)) }
        self.source = source
        self.notes = notes
        self.isLast = isLast
        self.service = service
        self.onFinished = onFinished
    }

    var body: some View {
        NavigationStack {
            Group {
                if let binding = Binding($draft) {
                    MealImportReview(draft: binding, notes: notes, error: error, recompute: recompute)
                } else {
                    MealGenerateForm(service: service, disabled: working != nil, buildError: error) { intake in
                        Task { await build(intake) }
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(isLast ? String(localized: "Cancel") : String(localized: "Skip")) { onFinished(false) }
                        .disabled(working != nil)
                }
                if draft != nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { Task { await save(confirm: false) } }
                            .disabled(working != nil || !(draft?.settings.hasTarget ?? false))
                    }
                }
            }
            .alert("Over your target", isPresented: Binding(get: { overage != nil }, set: { if !$0 { overage = nil } }),
                   presenting: overage) { over in
                if over.canConfirm {
                    Button("Save Anyway", role: .destructive) { Task { await save(confirm: true) } }
                    Button("Cancel", role: .cancel) {}
                } else {
                    Button("OK", role: .cancel) {}
                }
            } message: { over in
                Text(over.explanation)
            }
            .overlay {
                if let working {
                    ImportProgressOverlay(title: working)
                }
            }
            .interactiveDismissDisabled(working != nil || draft != nil)
        }
    }

    private var title: String {
        if case .coach = source { return String(localized: "Build Meal Plan") }
        return String(localized: "Import Meal Plan")
    }

    private func build(_ intake: MealPlanIntake) async {
        working = String(localized: "Building your plan…")
        defer { working = nil }
        do {
            draft = EditableMealDraft(try await service.generateMeal(intake))
            error = nil
        } catch {
            self.error = error.importMessage
        }
    }

    /// Asks the server to recompute, replacing any request still in flight:
    /// its answer would describe a draft that no longer exists.
    private func recompute() {
        previewTask?.cancel()
        previewTask = Task { await preview() }
    }

    /// Applies the server's recomputed draft only if nothing was edited while
    /// it was asked; otherwise asks again for what is on screen now, so an
    /// edit made mid-request is neither overwritten nor left uncounted.
    private func preview() async {
        while let sent = draft?.draft, !Task.isCancelled {
            do {
                let result = try await service.previewMeal(sent)
                guard !Task.isCancelled else { return }
                guard let latest = draft, latest.draft == sent else { continue }
                draft = EditableMealDraft(result, keeping: latest)
                error = nil
                return
            } catch {
                guard !Task.isCancelled else { return }
                self.error = error.importMessage
                return
            }
        }
    }

    private func save(confirm: Bool) async {
        guard let current = draft else { return }
        previewTask?.cancel()
        working = String(localized: "Saving…")
        defer { working = nil }
        do {
            switch try await service.commitMeal(current.draft, confirm: confirm) {
            case .saved:
                onFinished(true)
            case .over(let over):
                overage = over
                recompute()
            }
        } catch {
            // The refresh clears the error when it succeeds, so the save's
            // reason is set after it, not before.
            let message = error.importMessage
            recompute()
            await previewTask?.value
            self.error = message
        }
    }
}
