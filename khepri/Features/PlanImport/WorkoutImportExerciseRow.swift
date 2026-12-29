import NorthAPI
import NorthKit
import SwiftUI

/// One imported exercise, every field editable and blank when the file was silent.
struct WorkoutImportExerciseRow: View {
    @Binding var exercise: WorkoutImportExercise

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Exercise", text: name).font(.headline)
            HStack {
                ImportLabeledField(label: String(localized: "Sets"), text: number($exercise.sets), keyboard: .numberPad)
                ImportLabeledField(label: String(localized: "Reps"), text: $exercise.reps)
                ImportLabeledField(label: String(localized: "Load"), text: $exercise.load)
                ImportLabeledField(
                    label: String(localized: "Rest s"), text: number($exercise.restSeconds), keyboard: .numberPad
                )
            }
            TextField("Notes", text: $exercise.notes, axis: .vertical)
                .font(.subheadline)
                .lineLimit(1...3)
            ForEach(exercise.flags ?? [], id: \.self) { flag in
                Label(flag, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(NorthColor.warning)
            }
        }
        .padding(.vertical, 4)
    }

    /// The catalog match belongs to the name as it was read. Under a new name
    /// the server matches again on save.
    private var name: Binding<String> {
        Binding(
            get: { exercise.name },
            set: { new in
                guard new != exercise.name else { return }
                exercise.name = new
                exercise.catalogSlug = nil
            }
        )
    }

    /// An optional count as text: empty is "not stated", never zero.
    private func number(_ value: Binding<Int?>) -> Binding<String> {
        Binding(
            get: { value.wrappedValue.map(String.init) ?? "" },
            set: { value.wrappedValue = Int($0.filter(\.isNumber)) }
        )
    }
}
