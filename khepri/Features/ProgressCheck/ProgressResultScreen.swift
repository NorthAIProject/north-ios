import NorthAPI
import NorthKit
import SwiftUI

/// One check's result. Body fat is a range with what it rests on beside it;
/// when tape and photos disagree, both are named and the range holds both.
struct ProgressResultScreen: View {
    let store: ProgressCheckStore
    let lock: ProgressPhotoLock
    let id: String

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(AppRouter.self) private var router
    @State private var confirming = false

    var body: some View {
        Group {
            if let check = store.check(id) {
                content(check)
            } else {
                ContentUnavailableView("That check was not found.", systemImage: "ruler")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func content(_ check: ProgressCheck) -> some View {
        let composition = check.composition
        return List {
            BodyFatSection(check: check)
            if let composition { CompositionSection(composition: composition, units: store.units) }
            if let composition, let fat = composition.bodyFat, let lean = composition.leanKg,
               let target = composition.targetPct {
                TargetSection(fat: fat, lean: lean.low...lean.high, usual: target.low...target.high, units: store.units)
            }
            if let photo = check.photoEstimate { PhotoCuesSection(photo: photo) }
            measured(check)
            if !check.photos.isEmpty { photos(check) }
            Section {
                Button("Ask the coach", systemImage: "bubble.left.and.text.bubble.right") {
                    let day = ProgressCheckText.date(check.measuredOn)
                    router.open(.askCoach(
                        String(localized: "What does my progress check from \(day) tell us, and what should I watch next?")
                    ))
                }
                Button("Delete", systemImage: "trash", role: .destructive) { confirming = true }
                    .accessibilityIdentifier("result-delete")
            } footer: {
                Text("A wellness estimate, not a medical scan or a diagnosis.")
            }
        }
        .navigationTitle(ProgressCheckText.date(check.measuredOn))
        .keepsPhotoLinksFresh(store, lock)
        .confirmationDialog("Delete this check?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                Task {
                    await store.delete(check)
                    if store.check(id) == nil { dismiss() }
                }
            }
        } message: {
            Text("Its photos are deleted too. This cannot be undone.")
        }
    }

    @ViewBuilder private func measured(_ check: ProgressCheck) -> some View {
        let chips = check.chips(since: store.older(than: check), units: store.units)
        if !chips.isEmpty {
            Section("What you measured") {
                ForEach(chips) { chip in
                    LabeledContent(chip.field.title) {
                        VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing) {
                            Text("\(ProgressCheckText.number(chip.value)) \(chip.field.isMass ? store.units.weightUnit : store.units.lengthUnit)")
                                .foregroundStyle(.primary)
                            if let delta = chip.delta { Text(ProgressCheckText.delta(delta)).font(.caption) }
                            if chip.carried { Text("last known").font(.caption) }
                        }
                        .monospacedDigit()
                    }
                }
            }
        }
    }

    private func photos(_ check: ProgressCheck) -> some View {
        Section("Photos") {
            HStack(spacing: 8) {
                ForEach(check.photos, id: \.pose) { photo in
                    PrivateProgressPhoto(url: photo.url, lock: lock)
                        .aspectRatio(3 / 4, contentMode: .fit)
                        .accessibilityLabel(ProgressPose(rawValue: photo.pose)?.title ?? photo.pose)
                }
            }
            if !lock.showsPhotos {
                Button("Show photos", systemImage: "lock.open") { Task { await lock.open() } }
                if let problem = lock.problem { ErrorRow(problem) }
            }
        }
    }
}

/// How far a range should be trusted, in words; amber only when tape and
/// photos disagree.
struct FatConfidence: View {
    let fat: Components.Schemas.BodyFatRange

    var body: some View {
        if let text = ProgressCheckText.fatConfidence(fat.confidence) {
            Text(text)
                .font(.caption)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                // Not a capsule: its ends cut into the words once they wrap.
                .overlay(
                    RoundedRectangle(cornerRadius: NorthRadius.small)
                        .stroke(fat.differs ? NorthColor.warning : .secondary.opacity(0.5))
                )
                .accessibilityIdentifier("fat-confidence")
        }
    }
}

extension Components.Schemas.BodyFatRange {
    var differs: Bool { agreement == "differs" }
}

private struct BodyFatSection: View {
    let check: ProgressCheck

    var body: some View {
        Section("Estimated body fat") {
            if let fat = check.composition?.bodyFat {
                range(fat)
            } else {
                Text(missing).foregroundStyle(.secondary).accessibilityIdentifier("result-missing")
                if check.composition?.unavailable == "birth_date" {
                    NavigationLink("Add your date of birth") { BodyAndGoalScreen() }
                }
            }
        }
    }

    @ViewBuilder private func range(_ fat: Components.Schemas.BodyFatRange) -> some View {
        let tape = check.composition?.tapePct
        let photo = check.photoEstimate
        VStack(alignment: .leading, spacing: 12) {
            Text(ProgressCheckText.percentRange(fat.low, fat.high))
                .font(.largeTitle.weight(.medium))
                .monospacedDigit()
                .accessibilityIdentifier("result-range")
            FatConfidence(fat: fat)
            // Alone, the tape is the range; its own number is only worth a
            // mark beside the photos.
            FatRangeBar(low: fat.low, high: fat.high, tape: photo == nil ? nil : tape, differs: fat.differs)
        }
        .padding(.vertical, 4)
        if fat.differs, let tape, let photo {
            VStack(alignment: .leading, spacing: 4) {
                Label {
                    Text("The photos and the tape disagree").font(.headline)
                } icon: {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(NorthColor.warning)
                }
                Text("The tape suggests \(ProgressCheckText.percent(tape)) and the photos suggest \(ProgressCheckText.percentRange(photo.low, photo.high)). The range covers both. Tape tension, light and where you carry fat can all cause this.")
                    .font(.subheadline)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("result-conflict")
        } else if fat.agreement == "agrees" {
            Text("The photos and the tape agree.")
        }
        if let source = ProgressCheckText.source(fat.source) {
            Text(source).font(.subheadline).foregroundStyle(.secondary)
        }
    }

    /// Why there is no range, in the order someone can do something about it.
    private var missing: String {
        ProgressCheckText.ageGate(check.composition?.unavailable)
            ?? (check.equationProfile == TapeEquation.skip.rawValue
                ? String(localized: "No tape equation was chosen for this check, so there is no body fat estimate.")
                : String(localized: "Not enough to estimate body fat. A tape estimate needs your height, neck and waist, and the female equation also needs the narrowest waist and hips."))
    }
}

/// A range on a fixed scale, so the same range always sits in the same place,
/// with a tick where the tape alone put it. The numbers are in the text, so
/// the drawing is hidden from assistive technologies.
private struct FatRangeBar: View {
    let low: Double
    let high: Double
    let tape: Double?
    let differs: Bool

    /// Most people fit in 0 to 50; the scale only grows for a range that
    /// does not.
    private var end: Double { high > 50 ? 70 : 50 }
    private var tint: Color { differs ? NorthColor.warning : NorthColor.signal }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { proxy in
                let scale = proxy.size.width / end
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(.tertiarySystemFill)).frame(height: 12)
                    Capsule().fill(tint)
                        .frame(width: max(12, (high - low) * scale), height: 12)
                        .offset(x: low * scale)
                    if let tape {
                        // Rounded as the range is, so the tick is never
                        // outside a range that holds it.
                        Rectangle().fill(.primary).frame(width: 2, height: 20).offset(x: tape.rounded() * scale - 1)
                    }
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 20)
            .accessibilityHidden(true)
            HStack {
                Text("0%")
                Spacer()
                Text(ProgressCheckText.percent(end))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
            if let tape {
                Label {
                    Text("Tape \(ProgressCheckText.percent(tape))")
                } icon: {
                    Rectangle().fill(.primary).frame(width: 2, height: 12)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("result-tape")
            }
        }
    }
}

private struct CompositionSection: View {
    let composition: BodyComposition
    let units: TrainingStatsUnits

    var body: some View {
        Section {
            if let bmi = composition.bmi {
                row("BMI", ProgressCheckText.tenths(bmi), note: ProgressCheckText.bmiBand(composition.bmiBand).map { "\($0)*" })
            }
            if let ratio = composition.waistToHeight {
                row("Waist to height", ProgressCheckText.hundredths(ratio), note: ProgressCheckText.waistBand(ratio))
            }
            if let lean = composition.leanKg {
                row("Lean mass", ProgressCheckText.massRange(lean.low...lean.high, units),
                    note: String(localized: "Worked out from the range"))
            }
            if let ffmi = composition.ffmi {
                row("Fat-free mass index", "\(ProgressCheckText.tenths(ffmi.low))–\(ProgressCheckText.tenths(ffmi.high))",
                    note: String(localized: "Adjusted to a height of 1.8 m"))
            }
        } footer: {
            if composition.bmiBand != nil {
                Text("*BMI cannot tell muscle from fat. Waist to height and the trend say more.")
            }
        }
    }

    private func row(_ title: LocalizedStringKey, _ value: String, note: String?) -> some View {
        LabeledContent {
            Text(value).foregroundStyle(.primary).monospacedDigit()
        } label: {
            Text(title)
            if let note { Text(note) }
        }
    }
}

/// "What would I weigh at": the same lean mass with a different share of fat.
/// It starts at the middle of the person's own range, so it never opens on a
/// goal the app picked for them.
private struct TargetSection: View {
    let lean: ClosedRange<Double>
    let usual: ClosedRange<Double>
    let bounds: ClosedRange<Double>
    let units: TrainingStatsUnits
    @State private var percent: Double

    init(fat: Components.Schemas.BodyFatRange, lean: ClosedRange<Double>, usual: ClosedRange<Double>, units: TrainingStatsUnits) {
        let start = ((fat.low + fat.high) / 2).rounded()
        self.lean = lean
        self.usual = usual
        self.units = units
        // Someone outside the usual bounds still starts where they are.
        bounds = min(usual.lowerBound, start)...max(usual.upperBound, start)
        _percent = State(initialValue: start)
    }

    var body: some View {
        let weight = ProgressCheckText.massRange(LiveComposition.weight(leanKg: lean, atPercent: percent), units)
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text("Weight at \(ProgressCheckText.percent(percent)) body fat")
                Text(weight).font(.title3.weight(.medium)).monospacedDigit().accessibilityIdentifier("target-weight")
                Slider(value: $percent, in: bounds, step: 1) {
                    Text("Body fat")
                } minimumValueLabel: {
                    Text(ProgressCheckText.percent(bounds.lowerBound)).font(.caption)
                } maximumValueLabel: {
                    Text(ProgressCheckText.percent(bounds.upperBound)).font(.caption)
                }
                .accessibilityValue("\(ProgressCheckText.percent(percent)), \(weight)")
                .accessibilityIdentifier("target-slider")
            }
            .padding(.vertical, 4)
        } footer: {
            if percent <= usual.lowerBound + 2 {
                Text("Low for most people. Talk to a professional before aiming here.")
            } else {
                Text("Your lean mass kept the same. A what-if, not a goal.")
            }
        }
    }
}

private struct PhotoCuesSection: View {
    let photo: Components.Schemas.PhotoEstimate

    var body: some View {
        Section {
            DisclosureGroup("What the photos showed") {
                ForEach(Array(photo.visualCues.enumerated()), id: \.offset) { Text($0.element) }
                if !photo.uncertaintyFactors.isEmpty {
                    Text("What makes this less certain").font(.subheadline.weight(.medium))
                    ForEach(Array(photo.uncertaintyFactors.enumerated()), id: \.offset) { Text($0.element) }
                }
                if let light = ProgressCheckText.light(photo.lighting) { Text(light) }
                Text("Read by \(photo.providerLabel), which gave \(ProgressCheckText.percentRange(photo.low, photo.high)) from the photos alone.")
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline)
        }
    }
}
