import NorthAPI
import NorthKit
import SwiftUI

/// Plan → Training: this week's sessions as they stand, then the programme
/// they come from.
struct TrainingScreen: View {
    let store: TrainingStore
    @State private var sheet: Sheet?

    private enum Sheet: Identifiable, Hashable {
        case create, importPlan, details
        var id: Self { self }
    }

    var body: some View {
        content
            .toolbar { ToolbarItem(placement: .primaryAction) { manage } }
            .refreshable { await store.load() }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .create:
                    IntakeSheet(service: store.service) { plan in
                        Task { await store.show(plan) }
                    }
                case .importPlan:
                    PlanImportSheet(expecting: .workout)
                case .details:
                    if let plan = store.plan { PlanDetailsSheet(store: store, plan: plan) }
                }
            }
    }

    private var manage: some View {
        Menu("Manage") {
            if store.plan != nil {
                Button("Edit details", systemImage: "pencil") { sheet = .details }
            }
            if !store.otherPlans.isEmpty {
                Menu("Follow Another Plan", systemImage: "arrow.triangle.swap") {
                    ForEach(store.otherPlans, id: \.id) { other in
                        Button(other.name) { Task { await store.follow(other.id) } }
                    }
                }
            }
            Button("New Plan", systemImage: "plus") { sheet = .create }
            Button("Import Plan", systemImage: "doc.badge.plus") { sheet = .importPlan }
            Divider()
            NavigationLink(value: DayRoute.library) {
                Label("Exercise Library", systemImage: "books.vertical")
            }
            NavigationLink(value: DayRoute.muscles) {
                Label("Muscles This Week", systemImage: "figure.stand")
            }
            NavigationLink(value: DayRoute.history) {
                Label("Activity History", systemImage: "clock.arrow.circlepath")
            }
        }
        .accessibilityIdentifier("manage-training")
    }

    @ViewBuilder
    private var content: some View {
        switch store.phase {
        case .loading:
            ProgressView()
        case .failed(let message):
            ContentUnavailableView {
                Label("Training did not load", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("Try Again") { Task { await store.load() } }
            }
        case .empty:
            ContentUnavailableView {
                Label("No plan yet", systemImage: "figure.strengthtraining.traditional")
            } description: {
                Text("Tell your coach what you're training for, how often, and with what. You'll get a plan to follow and adjust.")
            } actions: {
                Button("Create a Plan") { sheet = .create }
                    .northProminentButton()
                Button("Import a Plan") { sheet = .importPlan }
            }
            .anchorGuidedTour(.plan)
        case .ready:
            if let plan = store.plan {
                PlanOverview(plan: plan, week: store.week, notice: store.notice)
            }
        }
    }
}

enum DayRoute: Hashable {
    case day(Int)
    /// A session of the week: a day of any saved plan, trained on weekday.
    case session(planID: String, dayIndex: Int, weekday: String)
    case library
    case muscles
    case formCheck
    case history
}

/// This week, then the programme: how far in, what it asks, and its days.
private struct PlanOverview: View {
    let plan: PlanDetail
    let week: TrainingWeek?
    let notice: String?
    @State private var showsNotes = false
    /// Open when there is no week to show instead.
    @State private var showsTemplates = false
    @Environment(AppRouter.self) private var router

    var body: some View {
        List {
            if let notice {
                Section { Label(notice, systemImage: "arrow.triangle.2.circlepath").font(.subheadline) }
            }
            if let week { thisWeek(WeekBoard(week: week, timeZone: AppTimeZone.current)) }
            programme
            if week == nil {
                Section("Days") { templates }
            } else {
                Section { DisclosureGroup("Program templates", isExpanded: $showsTemplates) { templates } }
            }
        }
        .sheet(isPresented: $showsNotes) { PlanNotesSheet(plan: plan) }
    }

    @ViewBuilder
    private func thisWeek(_ board: WeekBoard) -> some View {
        Section {
            let held = board.days.filter { !$0.sessions.isEmpty }
            if held.isEmpty {
                Text("A rest week: nothing is scheduled.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(held) { day in
                ForEach(Array(day.sessions.enumerated()), id: \.offset) { index, session in
                    NavigationLink(value: DayRoute.session(planID: session.planId, dayIndex: session.dayIndex, weekday: session.weekday)) {
                        WeekDayRow(day: day, showsDay: index == 0, session: session, followedPlanID: plan.id)
                    }
                    .accessibilityIdentifier("training-\(day.weekday.lowercased())")
                    if day.isToday, session.sessionState == .planned { start }
                }
            }
        } header: {
            HStack {
                Text("This Week")
                Spacer()
                Button("Change") { router.planSegment = .week }
                    .font(.subheadline)
                    .textCase(nil)
                    .accessibilityLabel("Change this week")
            }
        }
    }

    private var start: some View {
        Button { router.open(.nextWorkout(start: true)) } label: {
            Label("Start Workout", systemImage: "play.fill")
                .frame(maxWidth: .infinity)
                .padding(.vertical, 2)
        }
        .northProminentButton()
        .accessibilityIdentifier("training-start")
    }

    private var programme: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Text(plan.name).font(.north(.title2).weight(.semibold))
                WrappingStack(spacing: 6) {
                    ForEach(facts, id: \.self) { fact in
                        Text(verbatim: fact)
                            .font(.footnote.weight(.medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color(.tertiarySystemFill), in: .capsule)
                    }
                }
            }
            .padding(.vertical, 4)
            .anchorGuidedTour(.plan)
            if !plan.rationale.isEmpty || !plan.problems.isEmpty {
                Button { showsNotes = true } label: {
                    HStack {
                        Label("Rules & notes", systemImage: "text.alignleft")
                        Spacer()
                        if !plan.problems.isEmpty {
                            Text("\(plan.problems.count) worth a look")
                                .font(.subheadline)
                                .foregroundStyle(NorthColor.warning)
                        }
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                }
                .foregroundStyle(.primary)
                .accessibilityIdentifier("plan-notes")
            }
        } header: {
            Text("Program")
        }
    }

    /// What the server knows about the plan, and nothing it does not: an
    /// imported plan has no session length, and a mixed one no single scheme.
    private var facts: [String] {
        var facts: [String] = []
        if let number = plan.weekNumber {
            facts.append(number > plan.weeksTotal ? String(localized: "Week \(number)") : String(localized: "Week \(number) of \(plan.weeksTotal)"))
        } else {
            facts.append(String(localized: "\(plan.weeksTotal) weeks"))
        }
        facts.append(String(localized: "\(plan.days.count) days a week"))
        if let scheme = plan.setsReps { facts.append(scheme) }
        if let minutes = plan.minutesPerSession { facts.append(String(localized: "\(minutes) min")) }
        return facts
    }

    private var templates: some View {
        ForEach(Array(plan.days.enumerated()), id: \.offset) { index, day in
            NavigationLink(value: DayRoute.day(index)) {
                TrainingSessionRow(
                    weekday: day.weekday,
                    status: week == nil ? day.status : nil,
                    detail: day.displayName,
                    startTime: day.startTime,
                    exerciseCount: day.exercises.count
                )
            }
        }
    }
}

/// Where a plan day stands this week. The server decides both, from the
/// sessions it has recorded, so the phone and the web always agree.
enum DayStatus: Equatable {
    case completed
    case next
}

extension TrainingDay {
    var status: DayStatus? {
        if completedThisWeek { return .completed }
        if isNext { return .next }
        return nil
    }
}

extension PlanDetail {
    /// The day to train next: the first one not yet done this week, or next
    /// week's first once everything is.
    var nextDayIndex: Int? { days.firstIndex(where: \.isNext) }
}

/// The account's time zone, for scheduling. Kept here rather than read from
/// the device, because plans and reminders follow the account.
enum AppTimeZone {
    @MainActor static var current: TimeZone = .current
}
