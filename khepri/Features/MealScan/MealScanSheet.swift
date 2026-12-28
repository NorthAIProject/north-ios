import NorthAPI
import NorthKit
import SwiftUI

/// Photograph a plate, correct what was read off it, and add it to today.
struct MealScanSheet: View {
    var service: MealScanServicing = MealScanService()
    let onAdded: (FoodLog) -> Void

    @State private var provider: ProgressAssist?
    @State private var draft: MealScanDraft?
    /// Why the last photo gave nothing to add.
    @State private var nothing: String?
    @State private var error: String?
    @State private var choosing = false
    @State private var scanning = false
    @State private var adding = false
    @FocusState private var editing: Int?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if let draft { plate(draft) }
                if let provider { photoSection(provider) } else if error == nil { ProgressView() }
                if let error { ErrorRow(error) }
            }
            .navigationTitle("Scan Meal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(adding ? "Adding…" : "Add to Today") { Task { await add() } }
                        .disabled(adding || scanning || draft?.request == nil)
                        .accessibilityIdentifier("meal-scan-add")
                }
                // The number pad has no return key of its own.
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { editing = nil }
                }
            }
            .interactiveDismissDisabled(scanning || adding || draft != nil)
            .task { await loadProvider() }
        }
    }

    @ViewBuilder
    private func plate(_ plate: MealScanDraft) -> some View {
        Section {
            MealEstimateHeader(name: plate.name, totals: plate.totals)
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text(MealEstimateText.provenance(plate.confidence))
                if let notes = plate.notes { Text(notes) }
            }
        }
        Section {
            ForEach(plate.lines) { line in lineRow(line) }
                .onDelete { draft?.lines.remove(atOffsets: $0) }
        } header: {
            Text("On the plate")
        } footer: {
            Text("Change a weight and its calories follow. Swipe to take a food off the plate.")
        }
    }

    private func lineRow(_ line: MealScanDraft.Line) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(line.estimated.name)
                Text(line.item.map { MealEstimateText.calories($0.calories) } ?? "–")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer()
            TextField("Weight of \(line.estimated.name)", text: gramsText(line.id), prompt: Text(verbatim: ""))
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 80)
                .focused($editing, equals: line.id)
                .foregroundStyle(line.grams == nil ? .red : .primary)
                .accessibilityIdentifier("meal-scan-grams-\(line.id)")
            Text(verbatim: "g").foregroundStyle(.secondary).accessibilityHidden(true)
        }
    }

    /// The provider is named before a photo is sent.
    @ViewBuilder
    private func photoSection(_ provider: ProgressAssist) -> some View {
        Section {
            if provider.available, provider.providerLabel != nil {
                if let nothing { Text(nothing) }
                Button {
                    choosing = true
                } label: {
                    if scanning {
                        Label("Reading the photo…", systemImage: "hourglass")
                    } else if draft == nil {
                        Label("Choose a Photo", systemImage: "camera")
                    } else {
                        Label("Use Another Photo", systemImage: "camera")
                    }
                }
                .disabled(scanning || adding)
                .accessibilityIdentifier("meal-scan-photo")
                // On the button, not the form: the row is what asks.
                .importSourcePicker(
                    String(localized: "Scan a meal from"),
                    message: String(localized: "One plate, taken from above or at an angle, works best."),
                    photosOnly: true,
                    // Plenty to read a plate by, and well under the 3.5 MB the server takes.
                    longestSide: 1600,
                    isPresented: $choosing,
                    onPick: { photo in Task { await scan(photo) } },
                    onError: { error = $0 }
                )
            } else {
                Text("Photos of food can't be read right now. Describe what you ate in Log Food instead.")
            }
        } footer: {
            if provider.available, let label = provider.providerLabel {
                Text(provider.ownProvider
                    ? "Sends the photo to \(label), on your own key, to estimate calories and macros. Rumosol doesn't keep the photo, and nothing is logged until you add it."
                    : "Sends the photo to \(label) to estimate calories and macros. Rumosol doesn't keep the photo, and nothing is logged until you add it.")
            }
        }
    }

    private func gramsText(_ id: Int) -> Binding<String> {
        Binding {
            draft?.lines.first { $0.id == id }?.gramsText ?? ""
        } set: { text in
            guard let index = draft?.lines.firstIndex(where: { $0.id == id }) else { return }
            draft?.lines[index].gramsText = text
        }
    }

    private func loadProvider() async {
        do { provider = try await service.provider() } catch { self.error = error.localizedDescription }
    }

    private func scan(_ photo: ImportFile) async {
        scanning = true
        defer { scanning = false }
        error = nil
        nothing = nil
        do {
            let scan = try await service.scan(photo)
            draft = scan.estimate.map { MealScanDraft($0) }
            guard draft == nil else { return }
            nothing = scan.kind == "menu"
                ? String(localized: "That looks like a menu or a recipe. Take a photo of the food itself.")
                : String(localized: "No food was found in that photo. Try another one.")
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func add() async {
        guard let plate = draft?.request else { return }
        adding = true
        defer { adding = false }
        do {
            onAdded(try await service.add(plate))
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
