import NorthAPI
import NorthKit
import SwiftUI

/// Progress checks: numbers, a tape and photos on a cadence the person picks,
/// and the body fat range they work out to. A tracking tool, not a medical
/// one: always a range, and no judgement in the words.
struct ProgressCheckScreen: View {
    private enum Route: Hashable {
        case result(String)
        case trends
    }

    @State private var store: ProgressCheckStore
    @State private var lock = ProgressPhotoLock()
    @State private var addingCheck = false
    @State private var saved: String?
    @State private var route: Route?
    @State private var deleting: ProgressCheck?
    @State private var deletingPhotos = false

    init(service: ProgressCheckServicing = ProgressCheckService()) {
        _store = State(initialValue: ProgressCheckStore(service: service))
    }

    var body: some View {
        List {
            summary
            if let error = store.error {
                ErrorRow(error)
            }
            if let list = store.list, list.comparison != nil || list.canCompare {
                ProgressComparisonSection(store: store)
            }
            ProgressReminderSection(store: store)
            history
            if !store.checks.isEmpty {
                PhotoPrivacySection(lock: lock) { deletingPhotos = true }
            }
        }
        .navigationTitle("Progress check")
        .task { await store.load() }
        .refreshable { await store.load() }
        .keepsPhotoLinksFresh(store, lock)
        .onDisappear { if route == nil { lock.close() } }
        .sheet(isPresented: $addingCheck, onDismiss: showSaved) {
            NewProgressCheckSheet(store: store, lock: lock) { saved = $0 }
        }
        .navigationDestination(item: $route) { route in
            switch route {
            case .result(let id): ProgressResultScreen(store: store, lock: lock, id: id)
            case .trends: ProgressTrendsScreen(store: store)
            }
        }
        .confirmationDialog(
            "Delete this check?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible,
            presenting: deleting
        ) { check in
            Button("Delete", role: .destructive) { Task { await store.delete(check) } }
        } message: { _ in
            Text("Its photos are deleted too. This cannot be undone.")
        }
        .confirmationDialog(
            "Delete all progress photos?", isPresented: $deletingPhotos, titleVisibility: .visible
        ) {
            Button("Delete all photos", role: .destructive) { Task { await store.deletePhotos() } }
        } message: {
            Text("Every photo kept with your checks is deleted, with the comparison and the notes written about them. Your numbers stay. This cannot be undone.")
        }
    }

    /// The result opens once the form is out of the way.
    private func showSaved() {
        guard let saved else { return }
        route = .result(saved)
        self.saved = nil
    }

    private var summary: some View {
        Section {
            if store.schedule?.due == true {
                Label("A progress check is due. Whenever suits you today.", systemImage: "calendar.badge.clock")
                    .accessibilityIdentifier("progress-due")
            }
            if let latest = store.checks.first {
                Button { route = .result(latest.id) } label: {
                    LatestCheck(check: latest, trend: trend(like: latest), units: store.units).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the result")
                .accessibilityIdentifier("progress-latest")
            }
            Button { addingCheck = true } label: {
                Label("New check", systemImage: "plus.circle.fill")
            }
            .disabled(!store.isReady)
            .accessibilityIdentifier("progress-new")
            if !store.checks.isEmpty {
                Button { route = .trends } label: {
                    Label("Trends", systemImage: "chart.xyaxis.line")
                }
                .accessibilityIdentifier("progress-trends")
            }
        } footer: {
            Text("Your weight, a tape and photos if you want them, on a schedule you choose. You get a body fat range, never a single number. The figure on Today takes its shape from your latest check.")
        }
    }

    /// The range over time, for the pose of the latest check.
    private func trend(like check: ProgressCheck) -> ProgressTrend {
        ProgressTrend(store.checks, metric: .fat, pose: check.wasFlexed ? .flexed : .relaxed, units: store.units)
    }

    private var history: some View {
        Section("Your checks") {
            if store.list != nil, store.checks.isEmpty {
                ContentUnavailableView(
                    "No checks yet",
                    systemImage: "ruler",
                    description: Text("Your first one sets the starting point; each one after shows how things moved.")
                )
            }
            ForEach(store.checks, id: \.id) { check in
                Button { route = .result(check.id) } label: {
                    ProgressCheckRow(check: check, older: store.older(than: check), units: store.units, lock: lock)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .swipeActions {
                    Button("Delete", systemImage: "trash", role: .destructive) { deleting = check }
                }
                .contextMenu {
                    Button("Delete", systemImage: "trash", role: .destructive) { deleting = check }
                }
            }
        }
    }
}

/// The latest check in short.
private struct LatestCheck: View {
    let check: ProgressCheck
    let trend: ProgressTrend
    let units: TrainingStatsUnits

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Latest check").font(.headline)
                Text(ProgressCheckText.date(check.measuredOn)).font(.subheadline).foregroundStyle(.secondary)
            }
            let composition = check.composition
            WrappingStack(spacing: 20) {
                if let fat = composition?.bodyFat {
                    figure("Estimated body fat", ProgressCheckText.percentRange(fat.low, fat.high))
                        .accessibilityIdentifier("summary-fat")
                }
                if let bmi = composition?.bmi { figure("BMI", ProgressCheckText.tenths(bmi)) }
                if let ratio = composition?.waistToHeight {
                    figure("Waist to height", ProgressCheckText.hundredths(ratio))
                }
            }
            if let fat = composition?.bodyFat { FatConfidence(fat: fat) }
            if trend.points.count > 1 {
                ProgressTrendChart(trend: trend, scans: [], metric: .fat, units: units, compact: true)
            }
        }
        .padding(.vertical, 4)
    }

    private func figure(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title2.weight(.medium)).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

/// Who can see the photos, the lock, and the way to delete them all. The
/// delete is offered whenever there are checks: the list holds the newest
/// ones, and older ones may still have photos.
private struct PhotoPrivacySection: View {
    let lock: ProgressPhotoLock
    let onDelete: () -> Void

    var body: some View {
        Section {
            if !lock.showsPhotos {
                Button { Task { await lock.open() } } label: {
                    Label("Show photos", systemImage: "lock.open")
                }
                .accessibilityIdentifier("progress-unlock")
            }
            Toggle("Lock photos on this iPhone", isOn: Binding(
                get: { lock.isGuarding }, set: { on in Task { await lock.set(on: on) } }
            ))
            .disabled(!lock.isAvailable)
            .accessibilityIdentifier("progress-lock")
            if !lock.isAvailable {
                Text("Set a passcode on this iPhone to use the photo lock.").font(.caption).foregroundStyle(.secondary)
            }
            if let problem = lock.problem { ErrorRow(problem) }
            Button("Delete all photos", role: .destructive, action: onDelete)
                .accessibilityIdentifier("progress-wipe")
        } header: {
            Text("Photos")
        } footer: {
            Text("Your photos are private. Only you can see them. The lock asks for Face ID, Touch ID or your passcode before this app shows them.")
        }
    }
}

/// The reminder's cadence. Saved as soon as it changes, like the web's
/// radios; "Off" turns the reminder off.
private struct ProgressReminderSection: View {
    let store: ProgressCheckStore

    private static let cadences: [(value: String, title: LocalizedStringKey)] = [
        ("weekly", "Weekly"), ("biweekly", "Every 2 weeks"), ("monthly", "Monthly"), ("", "Off")
    ]

    var body: some View {
        Section {
            Picker("Reminder", selection: Binding(
                get: { store.schedule?.cadence ?? "" },
                set: { cadence in Task { await store.setCadence(cadence) } }
            )) {
                ForEach(Self.cadences, id: \.value) { cadence in
                    Text(cadence.title).tag(cadence.value)
                }
            }
            .accessibilityIdentifier("progress-cadence")
        } footer: {
            if let next = store.schedule?.nextDueOn.flatMap({ CalendarDay.date(from: $0) }) {
                Text("Next check: \(next.formatted(.dateTime.day().month(.wide))).")
            } else {
                Text("No reminder set.")
            }
        }
    }
}

/// One saved check: its date, its range, its numbers against the check
/// before, and its photos.
private struct ProgressCheckRow: View {
    let check: ProgressCheck
    let older: ProgressCheck?
    let units: TrainingStatsUnits
    let lock: ProgressPhotoLock

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(ProgressCheckText.date(check.measuredOn)).font(.headline)
                Spacer()
                if check.isAssisted {
                    Text("Estimated, then confirmed")
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .overlay(Capsule().stroke(.secondary.opacity(0.5)))
                }
            }
            let chips = check.chips(since: older, units: units)
            if !chips.isEmpty || check.composition?.bodyFat != nil {
                WrappingStack(spacing: 6) {
                    if let fat = check.composition?.bodyFat {
                        Chip(title: String(localized: "Body fat"), value: ProgressCheckText.percentRange(fat.low, fat.high))
                    }
                    ForEach(chips) { chip in
                        Chip(
                            title: chip.field.title,
                            value: "\(ProgressCheckText.number(chip.value)) \(chip.field.isMass ? units.weightUnit : units.lengthUnit)",
                            delta: chip.delta.map { ProgressCheckText.delta($0) }, carried: chip.carried
                        )
                    }
                }
            }
            if !check.photos.isEmpty {
                HStack(spacing: 8) {
                    ForEach(check.photos, id: \.pose) { photo in
                        PrivateProgressPhoto(url: photo.url, lock: lock)
                            .frame(width: 60, height: 80)
                            .accessibilityLabel(ProgressPose(rawValue: photo.pose)?.title ?? photo.pose)
                    }
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("progress-check")
    }

    private struct Chip: View {
        let title: String
        let value: String
        var delta: String?
        var carried = false

        var body: some View {
            HStack(spacing: 4) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value).monospacedDigit()
                if let delta {
                    Text(delta).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                if carried {
                    Text("· last known").font(.caption).foregroundStyle(.secondary)
                }
            }
            .font(.subheadline)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(NorthColor.surface, in: .rect(cornerRadius: NorthRadius.small))
        }
    }
}
