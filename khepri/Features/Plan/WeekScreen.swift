import NorthAPI
import NorthKit
import SwiftUI

/// Plan → Week: Monday to Sunday as it is going. A missed session stays where
/// it was until it is moved, let go or marked done.
struct WeekScreen: View {
    let store: TrainingStore
    @Environment(AppRouter.self) private var router
    @State private var showsNext = false
    @State private var editing = false
    @State private var moving: WeekSession?
    @State private var markingDone: WeekSession?

    var body: some View {
        List {
            if let notice = store.notice {
                Section { Label(notice, systemImage: "exclamationmark.circle").font(.subheadline) }
            }
            if let board {
                Section {
                    WeekStepper(board: board, showsNext: $showsNext, hasNext: store.nextWeek != nil)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())

                if !showsNext, !board.missed.isEmpty { rebalance(board.missed) }

                Section {
                    ForEach(board.days) { day in rows(day, board) }
                } footer: {
                    if week?.custom == true {
                        Text("Changed from your usual week. Next week goes back to it, carrying on from where this one stops.")
                    }
                }
            } else if store.phase == .loading {
                ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
            } else {
                Section {
                    Text("Follow a training plan and its week shows here.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                if board != nil {
                    Button { editing = true } label: {
                        SubtitledLabel(
                            "Change training days", "Pick the days, and what each one trains",
                            systemImage: "calendar.badge.plus", opensSheet: true
                        )
                    }
                    .foregroundStyle(.primary)
                    .accessibilityIdentifier("change-training-days")
                }
                // A sheet rather than a pushed screen: the Sunday nudge opens
                // the same flow over whatever tab is showing.
                Button { router.open(.weeklyReview) } label: {
                    SubtitledLabel(
                        "Plan the week", "Look back, pick priorities, set the load",
                        systemImage: "calendar.badge.checkmark", opensSheet: true
                    )
                }
                .foregroundStyle(.primary)
                .accessibilityIdentifier("plan-the-week")
            }
        }
        .refreshable { await store.load() }
        .disabled(store.isEditing)
        .sheet(isPresented: $editing) { WeekEditorSheet(store: store, nextWeek: showsNext) }
        .sheet(item: $markingDone) { session in
            MarkDoneSheet(session: session) { router.dataChanged() }
        }
        .confirmationDialog(
            moving.map { String(localized: "Move \($0.displayName) to") } ?? "",
            isPresented: Binding(get: { moving != nil }, set: { if !$0 { moving = nil } }),
            titleVisibility: .visible, presenting: moving
        ) { session in
            ForEach(board?.openDays ?? []) { day in
                Button(WeekdayName.display(day.weekday)) { change { await store.move(session.weekday, to: day.weekday) } }
            }
        } message: { _ in
            Text("Only this week changes. Your plan stays as it is.")
        }
    }

    private var week: TrainingWeek? { showsNext ? store.nextWeek : store.week }

    private var board: WeekBoard? {
        week.map { WeekBoard(week: $0, activities: store.recentActivities, timeZone: AppTimeZone.current) }
    }

    /// Runs a change to the week, then has every screen showing it reload.
    private func change(_ run: @escaping () async -> Bool) {
        Task { if await run() { router.dataChanged() } }
    }

    // MARK: Rows

    /// The coach's way to fix the week, offered only when something slipped.
    private func rebalance(_ missed: [WeekSession]) -> some View {
        Section {
            Button {
                let names = missed.map(\.displayName).formatted(.list(type: .and))
                router.open(.askCoach(String(localized: "I missed \(names) this week. Help me rebalance the days I have left.")))
            } label: {
                HStack(spacing: 12) {
                    CoachMark()
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Rebalance with Coach")
                        Text("\(missed.count) missed this week")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(.primary)
            .accessibilityIdentifier("rebalance-week")
        }
    }

    @ViewBuilder
    private func rows(_ day: WeekBoard.Day, _ board: WeekBoard) -> some View {
        ForEach(Array(day.sessions.enumerated()), id: \.offset) { index, session in
            NavigationLink(value: DayRoute.session(planID: session.planId, dayIndex: session.dayIndex, weekday: session.weekday)) {
                WeekDayRow(day: day, showsDay: index == 0, session: session, followedPlanID: store.plan?.id)
            }
            .accessibilityIdentifier("week-\(day.weekday.lowercased())")
            .contextMenu { if !showsNext { menu(session, board) } }
            .swipeActions { if !showsNext { menu(session, board) } }
            .listRowSeparator(hasActions(session) ? .hidden : .automatic, edges: .bottom)
            if hasActions(session) { actions(session, board) }
        }
        if showsFreeRow(day, board) {
            WeekDayRow(day: day, showsDay: day.sessions.isEmpty, session: nil, followedPlanID: nil) {
                if !showsNext, day.isOpen, !board.missed.isEmpty {
                    Menu("Move here", systemImage: "plus") {
                        ForEach(Array(board.missed.enumerated()), id: \.offset) { _, session in
                            Button(session.displayName) { change { await store.move(session.weekday, to: day.weekday) } }
                        }
                    }
                    .font(.subheadline.weight(.medium))
                    .accessibilityIdentifier("move-here-\(day.weekday.lowercased())")
                }
            }
        }
    }

    /// The row of a day with nothing planned. A day whose session went elsewhere
    /// already has a row, so it gets this one only to offer or show something.
    private func showsFreeRow(_ day: WeekBoard.Day, _ board: WeekBoard) -> Bool {
        guard day.sessions.allSatisfy(\.sessionState.leftItsDay) else { return false }
        return day.sessions.isEmpty || !day.activities.isEmpty || (!showsNext && day.isOpen && !board.missed.isEmpty)
    }

    private func hasActions(_ session: WeekSession) -> Bool {
        !showsNext && (session.sessionState == .missed || session.sessionState.leftItsDay)
    }

    /// What can be done about a session that did not happen on its day, in
    /// plain sight rather than behind a swipe.
    private func actions(_ session: WeekSession, _ board: WeekBoard) -> some View {
        // Side by side while the words fit, one under another when they don't.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { actionButtons(session, board) }
            VStack(alignment: .leading, spacing: 8) { actionButtons(session, board) }
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .controlSize(.small)
        .font(.subheadline)
        .lineLimit(1)
        .padding(.leading, weekDayColumnWidth + 12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(WeekdayName.display(session.weekday))
    }

    @ViewBuilder
    private func actionButtons(_ session: WeekSession, _ board: WeekBoard) -> some View {
        if session.sessionState.leftItsDay {
            Button("Undo") { change { await store.undoChange(session.weekday) } }
        } else {
            if !board.openDays.isEmpty { Button(moveTitle) { moving = session } }
            Button("Skip") { change { await store.skip(session.weekday) } }
            Button("Mark done") { markingDone = session }
        }
    }

    /// Its own key: "Move" alone is the activity ring, a noun in other languages.
    private var moveTitle: String {
        String(localized: "week.move", defaultValue: "Move", comment: "Button: moves a training session to another day")
    }

    /// A session still to come can move or go too, one step further away.
    @ViewBuilder
    private func menu(_ session: WeekSession, _ board: WeekBoard) -> some View {
        if session.sessionState == .planned {
            if !board.openDays.isEmpty { Button(moveTitle, systemImage: "arrow.right") { moving = session } }
            Button("Skip", systemImage: "forward.end") { change { await store.skip(session.weekday) } }
        }
    }
}

/// This week or the next; the server keeps no others.
private struct WeekStepper: View {
    let board: WeekBoard
    @Binding var showsNext: Bool
    let hasNext: Bool

    var body: some View {
        HStack {
            Button("This week", systemImage: "chevron.backward") { showsNext = false }
                .disabled(!showsNext)
            Spacer()
            VStack(spacing: 2) {
                Text(showsNext ? "Next week" : "This week").font(.headline)
                Text(verbatim: range).font(.subheadline).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            Button("Next week", systemImage: "chevron.forward") { showsNext = true }
                .disabled(showsNext || !hasNext)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
    }

    private var range: String {
        guard let first = board.days.first.flatMap({ CalendarDay.date(from: $0.date) }),
              let last = board.days.last.flatMap({ CalendarDay.date(from: $0.date) }) else { return "" }
        return (first..<last).formatted(.interval.day().month(.abbreviated))
    }
}

/// The room every row of a week leaves for the day's name and date.
private let weekDayColumnWidth: CGFloat = 44

/// One day of the week: its name and date, then what it holds.
struct WeekDayRow<Trailing: View>: View {

    let day: WeekBoard.Day
    /// False for a second session on a day already named above.
    var showsDay = true
    let session: WeekSession?
    let followedPlanID: String?
    @ViewBuilder var trailing: Trailing
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            dayColumn
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .foregroundStyle(session == nil || session?.sessionState.leftItsDay == true ? .secondary : .primary)
                    .strikethrough(session?.sessionState == .skipped)
                if !detail.isEmpty {
                    Text(verbatim: detail).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let session, let chip = chip(session) {
                Text(verbatim: chip)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(session.sessionState == .planned ? NorthColor.signal : session.sessionState.tint)
            }
            trailing
        }
        .accessibilityElement(children: session == nil ? .contain : .combine)
    }

    private var dayColumn: some View {
        VStack(spacing: 0) {
            Text(verbatim: String(WeekdayName.display(day.weekday).prefix(3)).uppercased())
                .font(.caption2.weight(.semibold))
                .foregroundStyle(day.isToday ? NorthColor.signal : Color.secondary)
            Text(verbatim: day.date.suffix(2).trimmingPrefix("0").description)
                .font(.title3.weight(day.isToday ? .bold : .regular).monospacedDigit())
                .foregroundStyle(day.isToday ? NorthColor.signal : Color.primary)
        }
        .frame(width: dynamicTypeSize.isAccessibilitySize ? nil : weekDayColumnWidth)
        .opacity(showsDay ? 1 : 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.isToday ? String(localized: "Today") : WeekdayName.display(day.weekday))
    }

    /// An open day names the run or class done on it before it says Rest.
    private var title: String {
        if let session { return session.displayName }
        if let first = day.activities.first { return first.activityName }
        return String(localized: "Rest", comment: "A day without a planned session")
    }

    private var detail: String {
        guard let session else {
            let minutes = day.activities.reduce(0) { $0 + $1.elapsedSeconds } / 60
            return minutes > 0 ? String(localized: "\(minutes) min") : ""
        }
        let plan = session.planId == followedPlanID ? "" : session.planName
        return [session.summary, plan].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func chip(_ session: WeekSession) -> String? {
        guard session.sessionState == .planned else { return session.sessionState.title }
        if day.isToday { return String(localized: "Today") }
        return session.isNext ? String(localized: "Next", comment: "Badge on the next session to train") : nil
    }
}

extension WeekDayRow where Trailing == EmptyView {
    init(day: WeekBoard.Day, showsDay: Bool = true, session: WeekSession?, followedPlanID: String?) {
        self.init(day: day, showsDay: showsDay, session: session, followedPlanID: followedPlanID) { EmptyView() }
    }
}
