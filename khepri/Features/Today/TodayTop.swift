import NorthAPI
import NorthKit
import SwiftUI

typealias DaySnapshot = Components.Schemas.DaySnapshot

/// The day's name, how recovered the person is, and where the day stands in
/// two sentences. The server writes the sentences from the same numbers the
/// tiles show, so the two cannot disagree.
struct TodayHeader: View {
    let title: String
    let live: DaySnapshot
    let onRecovery: () -> Void
    let onBriefing: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 12) {
                    name
                    Spacer(minLength: 0)
                    if live.isToday { RecoveryPill(recovery: live.recovery, action: onRecovery) }
                }
                VStack(alignment: .leading, spacing: 8) {
                    name
                    if live.isToday { RecoveryPill(recovery: live.recovery, action: onRecovery) }
                }
            }
            if !live.summary.isEmpty {
                Text(live.summary)
                    .font(.north(.subheadline))
                    .foregroundStyle(NorthColor.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("today-summary")
            }
            if let briefing = live.briefing {
                Button("Read full briefing") { onBriefing(briefing.reportId) }
                    .font(.north(.subheadline).weight(.medium))
                    .accessibilityIdentifier("today-briefing")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }

    private var name: some View {
        Text(title)
            .font(.north(.largeTitle).weight(.bold))
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("today-title")
    }
}

/// Today's recovery in one number. A dash means no readings, which the
/// breakdown behind it explains.
private struct RecoveryPill: View {
    let recovery: Components.Schemas.DaySnapshotRecovery?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text("Recovery").foregroundStyle(NorthColor.mutedForeground)
                Text(verbatim: recovery.map { String($0.points) } ?? "—")
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .foregroundStyle(recovery?.low == true ? NorthColor.warning : .primary)
            }
            .font(.north(.footnote))
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(minHeight: 32)
            .background(Color(.secondarySystemBackground), in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Recovery")
        .accessibilityValue(recovery.map { "\($0.points), \($0.label)" } ?? String(localized: "No readings yet"))
        .accessibilityIdentifier("today-recovery")
    }
}

/// What gets logged most, one tap from the top. Today only: the server dates
/// sleep and food by today.
struct QuickLogStrip: View {
    enum Kind: String, CaseIterable { case meal, water, sleep, weight, more }

    let waterMl: Int
    let onTap: (Kind) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(Kind.allCases, id: \.self) { kind in
                    Button { onTap(kind) } label: {
                        Label { title(kind) } icon: { Image(systemName: symbol(kind)) }
                            .font(.north(.subheadline).weight(.medium))
                            .lineLimit(1)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .background(Color(.secondarySystemBackground), in: .capsule)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("quick-\(kind.rawValue)")
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    private func title(_ kind: Kind) -> Text {
        switch kind {
        case .meal: Text("Meal")
        case .water: Text("+\(waterMl) ml")
        case .sleep: Text("Sleep")
        case .weight: Text("Weight")
        case .more: Text("More", comment: "Quick log: everything else that can be logged")
        }
    }

    private func symbol(_ kind: Kind) -> String {
        switch kind {
        case .meal: "fork.knife"
        case .water: "drop"
        case .sleep: "moon"
        case .weight: "scalemass"
        case .more: "plus"
        }
    }
}

/// The plan's session on the day and what became of it.
struct TodayWorkoutCard: View {
    let live: DaySnapshot
    @Environment(AppRouter.self) private var router

    private var workout: Components.Schemas.DaySnapshotWorkout { live.workout }

    var body: some View {
        // No plan and nothing trained on another day is nothing to say.
        if workout.status != "none" || trained || live.isToday {
            HStack(alignment: .center, spacing: 12) {
                // The words are the card's button, so VoiceOver can open it;
                // a touch anywhere else on the card does the same.
                Button(action: open) { words }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                Spacer(minLength: 0)
                button
            }
            .contentShape(.rect)
            .onTapGesture(perform: open)
            .northSurfaceCard(padding: 16)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("today-workout")
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(eyebrow).northEyebrow(tint)
            Text(headline)
                .font(.north(.title3).weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            if !detail.isEmpty {
                Text(detail)
                    .font(.north(.subheadline))
                    .foregroundStyle(NorthColor.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func open() { router.open(hasSession ? .nextWorkout(start: false) : .plan(.training)) }

    @ViewBuilder
    private var button: some View {
        switch workout.status {
        case "completed":
            Image(systemName: "checkmark.circle.fill")
                .font(.title2)
                .foregroundStyle(NorthColor.success)
                .accessibilityHidden(true)
        case "none" where live.isToday && !trained:
            Button("Make a plan") { router.open(.plan(.training)) }
                .buttonStyle(.bordered)
        case _ where live.isToday && canStart:
            Button("Start") { router.open(.nextWorkout(start: true)) }
                .northProminentButton()
                .buttonBorderShape(.capsule)
                .accessibilityIdentifier("today-start-workout")
        default:
            EmptyView()
        }
    }

    /// Still to do on its day. An unknown status is read as planned.
    private var canStart: Bool {
        !["active", "missed", "skipped", "moved", "rest", "none"].contains(workout.status)
    }

    private var hasSession: Bool { live.isToday && (canStart || workout.status == "active") }

    private var tint: Color { SessionState(workout.status).tint }

    private var eyebrow: String {
        switch workout.status {
        case "rest": String(localized: "Rest", comment: "A day without a planned session")
        case "none": String(localized: "Workout")
        default:
            // Today's session is not only planned, it is up.
            live.isToday && SessionState(workout.status) == .planned
                ? String(localized: "Workout today") : SessionState(workout.status).title
        }
    }

    private var headline: String {
        if let label = workout.label, !label.isEmpty { return label }
        if trained { return live.finished.labels.formatted(.list(type: .and)) }
        return workout.status == "none" ? String(localized: "No training plan yet") : String(localized: "Rest day")
    }

    private var detail: String {
        switch workout.status {
        case "completed":
            return workout.receipt?.summary ?? minutes(live.finished.minutes)
        case "moved":
            guard let day = workout.movedTo else { return "" }
            return String(localized: "To \(WeekdayName.display(day))", comment: "Where a training session was moved, e.g. To Saturday")
        case "rest", "none":
            return trained ? minutes(live.finished.minutes) : ""
        default:
            return join([
                String(localized: "\(workout.exerciseCount) exercises"),
                workout.minutes.map { String(localized: "about \($0) min") } ?? "",
                workout.startTime.map { ClockTime.date(from: $0).formatted(date: .omitted, time: .shortened) } ?? "",
                workout.lighter ? String(localized: "lighter today") : "",
            ])
        }
    }

    /// Something was finished that day, planned or not.
    private var trained: Bool {
        // swiftlint:disable:next empty_count - `count` is the number of workouts the server counted, not a collection
        live.finished.count > 0
    }

    private func minutes(_ count: Int) -> String { count > 0 ? String(localized: "\(count) min") : "" }
    private func join(_ parts: [String]) -> String { parts.filter { !$0.isEmpty }.joined(separator: " · ") }
}
