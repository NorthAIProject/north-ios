import Foundation
import NorthAPI
import Observation

extension Notification.Name {
    /// Posted on the main actor when something outside the view tree, such
    /// as a Siri shortcut, wrote to the day. The root view turns it into
    /// `AppRouter.dataChanged()`.
    static let dayDataDidChange = Notification.Name("khepri.dayDataDidChange")
}

/// The five homes: the live day, what is planned, the coach, how it is going,
/// and everything kept for now and then.
enum AppTab: String, CaseIterable, Hashable {
    case today, plan, coach, progress, more
}

/// What the Plan tab shows. The last one chosen is remembered.
enum PlanSegment: String, CaseIterable, Identifiable {
    case training, meals, week
    var id: String { rawValue }
}

/// Screens the Progress tab opens, by the name the web uses for them.
enum ProgressSection: String, CaseIterable, Hashable {
    case goals, reports, awards
    case progressCheck = "progress-check"
    case checkIns = "check-ins"
}

/// What the coach knows, in a sheet over the Coach tab.
enum CoachContextPage: String, CaseIterable, Identifiable {
    case memories, knowledge
    var id: String { rawValue }
}

/// A place in the app something can link to: a notification, a widget, a
/// `khepri://` URL, or a web path the server sent (`/app/check-ins`).
enum AppDestination: Equatable {
    case tab(AppTab)
    /// The Plan tab on one of its segments.
    case plan(PlanSegment)
    /// A screen of the Progress tab.
    case progress(ProgressSection)
    /// Memories or Knowledge.
    case coachContext(CoachContextPage)
    case settings
    /// A day of a plan, e.g. from a workout reminder.
    case trainingDay(Int)
    /// A day of a plan with its workout started: the reminder's Start button.
    case startWorkout(Int)
    /// The plan's next session, from today: a widget or the Start Today's
    /// Workout shortcut, which cannot know the plan's day index.
    case nextWorkout(start: Bool)
    /// One of More's sections by its web name, e.g. `care`, `friends`.
    case section(String)
    /// One decision, opened over the Decisions list: where a nudge asking
    /// how a choice turned out leads.
    case decision(String)
    /// Today's check-in with its mood already chosen: a button under a
    /// check-in nudge.
    case checkIn(mood: Int)
    /// The check-in flow, as a sheet over the current tab.
    case checkInFlow
    /// Somebody's invite link (`/i/<code>`): kept, then redeemed as soon as
    /// there is a session, and Friends opens to show the new connection.
    case invite(String)
    /// A crew's join link (`/i/c/<code>`): kept, joined once there is a
    /// session, and the crew opens.
    case crewJoin(String)
    /// One crew's space (`/app/crews/<crew>[/c/<channel>]`): a crew push, or
    /// the web's link to a crew. No channel opens the crew's default one.
    case crewChannel(crewID: String, channelID: String?)
    /// One exercise, shown as a sheet over whatever is open: Spotlight, or
    /// "Show push-up in Rumosol".
    case exercise(String)
    /// The exercises that train one muscle region, as a sheet over whatever
    /// is open: where a tap on the body figure leads.
    case muscle(String)
    /// One goal, opened over the Goals list.
    case goal(String)
    /// The weekly review, as a sheet over whatever is open: where the Sunday
    /// nudge leads.
    case weeklyReview
    /// The forecast, over whatever tab is showing.
    case horizon
    /// The first week's day-7 review, as a sheet: where the day-7 coach
    /// message and the Today card lead. Opening it closes the week.
    case firstWeekReview
    /// A new conversation with this text waiting in the composer, unsent:
    /// the daily post's "Ask the coach about this".
    case askCoach(String)
    /// A conversation that already exists, opened in the Coach tab: where the
    /// quick coach's "Open in chat" leads.
    case conversation(ConversationSummary)
}

/// Owns the selected tab and turns links into destinations.
///
/// Every way into the app goes through `open(_:)`, so a notification tap and
/// a URL land in the same place by the same rules.
@MainActor
@Observable
final class AppRouter {
    var selectedTab: AppTab = .today
    var planSegment: PlanSegment {
        didSet { defaults.set(planSegment.rawValue, forKey: Self.planSegmentKey) }
    }
    /// Set when a link asks for one of Progress's screens; the Progress tab
    /// opens it and clears it.
    var openProgress: ProgressSection?
    /// Set when a link asks for Memories or Knowledge; the Coach tab presents
    /// it as a sheet.
    var coachContext: CoachContextPage?
    /// Set when a link asks for Settings; the More tab presents it and clears
    /// it.
    var showsSettings = false
    /// Set when a link asks for a training day; the Plan tab opens it and
    /// clears it.
    var openTrainingDay: Int?
    /// Set with `openTrainingDay` when the workout should start on arrival;
    /// the day clears it.
    var startsWorkout = false
    /// Set when a link asks for the next session; the Plan tab resolves
    /// it once the plan has loaded, and clears it. True starts the workout.
    var opensNextWorkout: Bool?
    /// Goes up with every link to one of Plan's segments, so Plan leaves the
    /// screen it was on and shows the segment itself.
    private(set) var planLinks = 0
    /// Set when a link asks for a More section; the More tab opens it and
    /// clears it.
    var openSection: String?
    /// Set with `openSection` for a single decision; the Decisions screen
    /// opens it and clears it.
    var openDecision: String?
    /// Set with `showsCheckInFlow` when a check-in should start from a mood;
    /// the sheet takes it and clears it.
    var checkInMood: Int?
    /// Set when a check-in should start as a sheet on the current tab,
    /// matching the web's inline check-in flow.
    var showsCheckInFlow = false
    /// Set when a link asks for the weekly review; the tab view presents it.
    var showsWeeklyReview = false
    var showsHorizon = false
    /// Set when a link asks for the first-week review; the tab view presents it.
    var showsFirstWeekReview = false
    /// Counts invite links opened while the app runs. Friends redeems on each
    /// change, which also covers a link opened while Friends is already on
    /// screen, where navigating to it changes nothing.
    var invitesReceived = 0
    /// Counts crew links opened, for Crews to join on each one.
    var crewLinksReceived = 0
    /// Set with `openSection` for one crew's space; More, which owns the
    /// stack, opens it and clears it.
    var openCrew: CrewRoute?
    /// A crew push or link for the crew space already open: that space
    /// moves to its channel, and to Chat. Set by More, which owns the stack.
    var crewChannelRequest: CrewRoute?
    /// Set when a link asks for one exercise; the tab view presents it and
    /// clears it on dismiss.
    var openExercise: String?
    /// Set when a link asks for one muscle's exercises; the tab view presents
    /// the library filtered to it and clears it on dismiss.
    var openMuscle: String?
    /// Set with `openProgress` for a single goal; the Goals screen opens it
    /// and clears it.
    var openGoal: String?
    /// Set when a link asks for a new conversation with a draft; the Coach
    /// tab starts one, puts the draft in its composer, and clears it.
    var coachDraft: String?
    var coachConversation: ConversationSummary?
    /// Counts writes on this device that change the day: a check-in, a quick
    /// add, an approved coach action, a Siri shortcut. Screens that show the
    /// day reload on each change, since a tab kept alive by the tab bar does
    /// not reload by itself. A screen must not bump it from its own load.
    private(set) var dataVersion = 0
    private let defaults: UserDefaults
    private static let planSegmentKey = "plan.segment"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        planSegment = defaults.string(forKey: Self.planSegmentKey).flatMap(PlanSegment.init) ?? .training
    }

    /// Says the day's data changed, so every screen showing it reloads.
    func dataChanged() {
        dataVersion += 1
    }

    /// More's sections, by the path the web uses for them.
    static let sections: Set<String> = ["care", "mind", "decisions", "friends", "crews", "inbox", "daily"]

    /// Plan on Training, for a link that then opens a screen of its own there.
    private func showTraining() {
        planSegment = .training
        selectedTab = .plan
    }

    func open(_ destination: AppDestination) {
        switch destination {
        case .tab(let tab):
            selectedTab = tab
        case .plan(let segment):
            planSegment = segment
            selectedTab = .plan
            planLinks += 1
        case .progress(let section):
            selectedTab = .progress
            openProgress = section
        case .coachContext(let page):
            selectedTab = .coach
            coachContext = page
        case .settings:
            selectedTab = .more
            showsSettings = true
        case .trainingDay(let day):
            showTraining()
            openTrainingDay = day
        case .startWorkout(let day):
            showTraining()
            startsWorkout = true
            openTrainingDay = day
        case .nextWorkout(let start):
            open(.plan(.training))
            opensNextWorkout = start
        case .section(let id):
            selectedTab = .more
            openSection = id
        case .decision(let id):
            selectedTab = .more
            openDecision = id
            openSection = "decisions"
        case .checkIn(let mood):
            checkInMood = mood
            showsCheckInFlow = true
        case .checkInFlow:
            showsCheckInFlow = true
        case .weeklyReview:
            showsWeeklyReview = true
        case .horizon:
            showsHorizon = true
        case .firstWeekReview:
            showsFirstWeekReview = true
        case .crewJoin(let code):
            PendingCrewJoin.store(code)
            crewLinksReceived += 1
            selectedTab = .more
            openSection = "crews"
        case .crewChannel(let crewID, let channelID):
            selectedTab = .more
            openCrew = CrewRoute(crewID: crewID, channelID: channelID)
            openSection = "crews"
        case .invite(let code):
            PendingInvite.store(code)
            invitesReceived += 1
            selectedTab = .more
            openSection = "friends"
        case .exercise(let slug):
            openExercise = slug
        case .muscle(let id):
            openMuscle = id
        case .goal(let id):
            openGoal = id
            open(.progress(.goals))
        case .askCoach(let draft):
            selectedTab = .coach
            coachDraft = draft
        case .conversation(let conversation):
            selectedTab = .coach
            coachConversation = conversation
        }
    }

    /// Opens a `khepri://` URL or a web path. Returns false for links this
    /// build does not understand, so the caller can fall back to the browser.
    @discardableResult
    func open(url: URL) -> Bool {
        guard let destination = Self.destination(for: url) else { return false }
        open(destination)
        return true
    }

    /// The web app's hosts. Links already sent out keep the first one.
    private static let webHosts: Set<String> = ["kheprios.com", "rumosol.com"]

    /// Maps both forms onto a destination:
    ///
    ///     khepri://today           → Today tab
    ///     khepri://settings        → Settings
    ///     khepri://care            → More → Care
    ///     khepri://check-ins?mood=4 → today's check-in, mood set
    ///     khepri://training/next/start → today's workout, started
    ///     khepri://exercises/push-up → the push-up, as a sheet
    ///     khepri://nutrition       → Plan → Meals
    ///     khepri://goals/<id>      → Progress → Goals → that goal
    ///     khepri://memories        → Coach, with Memories over it
    ///     khepri://weekly          → the weekly review, as a sheet
    ///     /app/first-week/review   → the first-week review, as a sheet
    ///     /app/chat/…              → Coach tab (a web path from the server)
    ///     /app/progress            → Progress → Progress check
    static func destination(for url: URL) -> AppDestination? {
        let parts: [String]
        if url.scheme == "khepri" {
            parts = ([url.host()].compactMap { $0 } + url.pathComponents).filter { $0 != "/" }
        } else if url.scheme == nil || webHosts.contains(url.host() ?? "") {
            parts = url.pathComponents.filter { $0 != "/" }.drop { $0 == "app" }.map { $0 }
            // The web's /app/progress is the progress-check page, where its
            // reminder leads; the Progress tab is the web's /app/insights.
            if parts.first == "progress" { return .progress(.progressCheck) }
        } else {
            return nil
        }
        if parts == ["check-ins"], let mood = moodQuery(url), (1...5).contains(mood) {
            return .checkIn(mood: mood)
        }
        return destination(forPath: parts)
    }

    private static func moodQuery(_ url: URL) -> Int? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "mood" }?.value.flatMap(Int.init)
    }

    private static func destination(forPath parts: [String]) -> AppDestination? {
        // khepri://training/<plan>/<day>[/start]: the plan id is
        // informational; the Plan tab always shows the newest version.
        if parts.first == "training", parts.count >= 2, parts[1] == "next" {
            return .nextWorkout(start: parts.count == 3 && parts[2] == "start")
        }
        if parts.first == "training", parts.count >= 3, let day = Int(parts[2]) {
            if parts.count == 4, parts[3] == "start" { return .startWorkout(day) }
            if parts.count == 3 { return .trainingDay(day) }
        }
        if parts.first == "decisions", parts.count == 2, UUID(uuidString: parts[1]) != nil {
            return .decision(parts[1])
        }
        if let crew = crewRoute(parts) {
            return .crewChannel(crewID: crew.crewID, channelID: crew.channelID)
        }
        if parts.first == "i", parts.count == 3, parts[1] == "c", parts[2].count == 10, parts[2].allSatisfy({ $0.isLetter || $0.isNumber }) {
            return .crewJoin(parts[2].lowercased())
        }
        if parts.first == "i", parts.count == 2, parts[1].count == 10, parts[1].allSatisfy({ $0.isLetter || $0.isNumber }) {
            return .invite(parts[1].lowercased())
        }
        if parts.first == "goals", parts.count == 2, UUID(uuidString: parts[1]) != nil {
            return .goal(parts[1])
        }
        // /app/first-week/review, where the day-7 coach message leads. The
        // web's /app/first-week is only the card, which lives on Today.
        if parts.first == "first-week" {
            return parts.count == 2 && parts[1] == "review" ? .firstWeekReview : .tab(.today)
        }
        // /app/exercises/<slug>, the web's own exercise page.
        if parts.first == "exercises", parts.count == 2, !parts[1].isEmpty {
            return .exercise(parts[1])
        }
        return switch parts.first {
        case nil, "today": .tab(.today)
        case "chat", "coach": .tab(.coach)
        case "plan": .tab(.plan)
        case "training", "workouts", "exercises", "activity": .plan(.training)
        case "nutrition": .plan(.meals)
        case "check-ins": .checkInFlow
        case "insights", "fitness", "progress": .tab(.progress)
        case "settings": .settings
        case "weekly": .weeklyReview
        case "horizon": .horizon
        case "more": .tab(.more)
        case let id? where sections.contains(id): .section(id)
        case let id?: ProgressSection(rawValue: id).map(AppDestination.progress)
            ?? CoachContextPage(rawValue: id).map(AppDestination.coachContext)
        }
    }

    /// `crews/<crew>` or `crews/<crew>/c/<channel>`, with real ids: the path
    /// of a crew's space after `/app/`. Anything else under `crews` is not one.
    nonisolated static func crewRoute(_ parts: [String]) -> CrewRoute? {
        guard parts.first == "crews", parts.count == 2 || parts.count == 4,
              UUID(uuidString: parts[1]) != nil else { return nil }
        guard parts.count == 4 else { return CrewRoute(crewID: parts[1].lowercased(), channelID: nil) }
        guard parts[2] == "c", UUID(uuidString: parts[3]) != nil else { return nil }
        return CrewRoute(crewID: parts[1].lowercased(), channelID: parts[3].lowercased())
    }
}

/// A crew's space to open, on one channel or its default one.
nonisolated struct CrewRoute: Equatable, Sendable {
    let crewID: String
    let channelID: String?
    /// New for every tap, so tapping the same push again still lands, say
    /// after moving to another channel in between.
    var token = UUID()
}
