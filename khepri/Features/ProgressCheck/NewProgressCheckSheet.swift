import NorthAPI
import NorthKit
import SwiftUI

/// A new progress check in two steps: the numbers, with BMI and the tape
/// estimate worked out as they are typed, then the photos. Either half alone
/// is a check.
struct NewProgressCheckSheet: View {
    let store: ProgressCheckStore
    let lock: ProgressPhotoLock
    /// The saved check's id, for its result to open.
    let onSaved: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(AppRouter.self) private var router
    @State private var model: NewCheckModel
    @State private var addingPhotos = false
    @State private var showsMore = false
    @State private var discarding = false
    @FocusState private var focus: ProgressCheckDraft.Field?

    init(store: ProgressCheckStore, lock: ProgressPhotoLock, onSaved: @escaping (String) -> Void) {
        self.store = store
        self.lock = lock
        self.onSaved = onSaved
        _model = State(initialValue: NewCheckModel(store: store))
    }

    var body: some View {
        NavigationStack {
            numbers
                .navigationTitle("New check")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            if model.hasContent { discarding = true } else { dismiss() }
                        }
                        .disabled(model.isBusy)
                        .confirmationDialog("Discard this check?", isPresented: $discarding, titleVisibility: .visible) {
                            Button("Discard", role: .destructive) { dismiss() }
                        }
                    }
                    ToolbarItemGroup(placement: .keyboard) {
                        // A number pad has no return key, and the next field
                        // is often behind it.
                        Button("Next field", systemImage: "chevron.down") { focus = nextField }
                            .disabled(nextField == nil)
                            .accessibilityIdentifier("progress-next-field")
                        Spacer()
                        Button("Done") { focus = nil }
                    }
                }
                .navigationDestination(isPresented: $addingPhotos) {
                    NewCheckPhotos(model: model, last: store.list?.lastPhotos ?? [:], lock: lock, save: save)
                }
        }
        .interactiveDismissDisabled(model.isBusy || model.hasContent)
    }

    private var numbers: some View {
        Form {
            Section {
                DatePicker("Date", selection: $model.draft.measuredOn, in: ...Date.now, displayedComponents: .date)
                if let error = model.dateError { FieldProblem(error) }
                field(.height)
                field(.weight)
            } header: {
                Text("Step \(1) of \(2)")
            }
            Section {
                Picker("Tape equation", selection: $model.draft.equation) {
                    if model.draft.equation == nil {
                        Text("Choose one").tag(TapeEquation?.none)
                    }
                    ForEach(TapeEquation.allCases) { equation in
                        Text(equation.title).tag(Optional(equation))
                    }
                }
                .accessibilityIdentifier("progress-equation")
                ForEach(model.draft.tapeFields) { field($0) }
            } footer: {
                Text("Estimates body fat from tape measurements. Each equation uses different ones.")
            }
            Section {
                DisclosureGroup("More measurements", isExpanded: $showsMore) {
                    ForEach(model.draft.moreFields) { field($0) }
                }
            } footer: {
                Text("Optional. Chest also shapes the figure on Today.")
            }
            live
            if let message = model.message {
                Section { ErrorRow(message) }
            }
            Section {
                Button {
                    if soundNumbers() { addingPhotos = true }
                } label: {
                    Text("Continue to photos").mainButtonLabel()
                }
                .mainButtonRow()
                .accessibilityIdentifier("progress-next")
            }
            Section {
                SaveButton(title: "Save numbers only", model: model) { await save(.numbers) }
                    .accessibilityIdentifier("progress-save")
            } footer: {
                Text("A wellness estimate, not a medical scan or a diagnosis.")
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .disabled(model.isBusy)
    }

    /// What the numbers say so far. The tape is a range from the start: one
    /// number would claim more than a tape can.
    @ViewBuilder private var live: some View {
        let soFar = model.draft.live(model.person)
        if soFar.bmi != nil || soFar.waistToHeight != nil || model.person.ageGate != nil {
            Section {
                if let bmi = soFar.bmi {
                    LabeledContent("BMI", value: ProgressCheckText.tenths(bmi))
                }
                if let ratio = soFar.waistToHeight {
                    LabeledContent("Waist to height", value: ProgressCheckText.hundredths(ratio))
                }
                if let tape = soFar.tapePercent {
                    let range = LiveComposition.tapeRange(tape, equation: model.draft.equation)
                    LabeledContent(
                        "Body fat by tape",
                        value: ProgressCheckText.percentRange(range.lowerBound, range.upperBound)
                    )
                    .accessibilityIdentifier("progress-live-tape")
                }
            } footer: {
                if let gate = ProgressCheckText.ageGate(model.person.ageGate) { Text(gate) }
            }
            .monospacedDigit()
        }
    }

    private func field(_ field: ProgressCheckDraft.Field) -> some View {
        MeasurementField(
            field: field, unit: field.isMass ? model.draft.units.weightUnit : model.draft.units.lengthUnit,
            onFile: onFile(field), problem: model.fieldErrors[field],
            text: Binding(
                get: { model.draft.values[field] ?? "" },
                set: { model.draft.values[field] = $0; model.edited(field) }
            )
        )
        .focused($focus, equals: field)
    }

    /// The number on file is a hint, never a value: filled in, it would come
    /// back rounded from inches and read as typed today.
    private func onFile(_ field: ProgressCheckDraft.Field) -> String {
        let units = model.draft.units
        switch field {
        case .height: return model.person.heightCm.map { ProgressCheckText.number(units.length($0)) } ?? ""
        case .weight: return model.person.weightKg.map { ProgressCheckText.number(units.plottedWeight($0)) } ?? ""
        default: return ""
        }
    }

    private func soundNumbers() -> Bool {
        focus = nil
        guard !model.numbersAreSound() else { return true }
        showProblem()
        return false
    }

    /// Takes the person to the first field that has to be put right.
    private func showProblem() {
        let wrong = model.fieldErrors
        guard !wrong.isEmpty || model.dateError != nil else { return }
        addingPhotos = false
        if model.draft.moreFields.contains(where: { wrong[$0] != nil }) { showsMore = true }
        focus = fields.first { wrong[$0] != nil }
    }

    /// The fields on screen, top to bottom.
    private var fields: [ProgressCheckDraft.Field] {
        [.height, .weight] + model.draft.tapeFields + (showsMore ? model.draft.moreFields : [])
    }

    private var nextField: ProgressCheckDraft.Field? {
        guard let focus, let index = fields.firstIndex(of: focus), index + 1 < fields.count else { return nil }
        return fields[index + 1]
    }

    private func save(_ what: NewCheckModel.Saving) async {
        focus = nil
        guard let check = await model.save(what) else { return showProblem() }
        store.insert(check)
        onSaved(check.id)
        dismiss()
        // Today's figure takes its shape from the new check.
        router.dataChanged()
        await store.load()
    }
}

/// A button that keeps its place while the check is being saved.
struct SaveButton: View {
    let title: LocalizedStringKey
    let model: NewCheckModel
    /// The step's main button, as opposed to one of the other ways on.
    var isMain = false
    let action: () async -> Void

    var body: some View {
        let button = Button { Task { await action() } } label: {
            if isMain { label.mainButtonLabel() } else { label }
        }
        .disabled(model.isBusy)
        if isMain { button.mainButtonRow() } else { button }
    }

    @ViewBuilder private var label: some View {
        switch model.phase {
        case .editing: Text(title)
        case .reading: HStack { ProgressView(); Text("Reading the photos…") }
        case .saving: HStack { ProgressView(); Text("Saving…") }
        }
    }
}

/// A step's main button in a form: full width, in place of its row, as the
/// workout day starts a workout.
private extension View {
    func mainButtonLabel() -> some View {
        font(.headline).frame(maxWidth: .infinity).padding(.vertical, 4)
    }

    func mainButtonRow() -> some View {
        northProminentButton().listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
    }
}

private struct FieldProblem: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.caption).foregroundStyle(NorthColor.destructive)
    }
}

private struct MeasurementField: View {
    let field: ProgressCheckDraft.Field
    let unit: String
    let onFile: String
    let problem: String?
    @Binding var text: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout())
            layout {
                Text(field.title)
                HStack {
                    TextField(field.title, text: $text, prompt: Text(verbatim: onFile))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
                        .accessibilityLabel("\(field.title), \(unit)")
                        .accessibilityHint(problem ?? field.help ?? "")
                        .accessibilityIdentifier("progress-\(field.rawValue)")
                    Text(unit).foregroundStyle(.secondary).accessibilityHidden(true)
                }
            }
            if let help = field.help {
                Text(help).font(.caption).foregroundStyle(.secondary)
            }
            if let problem { FieldProblem(problem) }
        }
    }
}
