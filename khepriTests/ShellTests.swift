import Foundation
import NorthAPI
import Testing
import UserNotifications
@testable import khepri

@MainActor
struct WizardTests {
    @Test func eachStepWaitsForItsAnswer() async {
        let model = WizardModel(user: .fixture, auth: FakeAuth(), defaults: .ephemeral())
        _ = await model.advance()                       // welcome
        #expect(model.step == .focusAreas)
        #expect(!model.canContinue)

        model.toggle(.fitness)
        _ = await model.advance()
        #expect(model.step == .coachingStyle)

        model.choose(.custom)
        model.setCustomStyle("short")                   // server wants 8+ characters
        #expect(!model.canContinue)
        model.setCustomStyle("blunt, but ask first")
        #expect(model.canContinue)
    }

    @Test func leavingTheGoalStepSendsTheAnswersOnce() async {
        let auth = FakeAuth()
        let model = await WizardModel.atGoal(auth: auth)

        _ = await model.advance()
        #expect(model.step == .health)
        #expect(auth.onboardingCalls.count == 1)
        #expect(auth.onboardingCalls.first?.focusAreas == ["fitness"])
        #expect(auth.onboardingCalls.first?.nearTermGoal == "Run a half marathon")
        #expect(!model.canGoBack, "answers are with the server; going back would imply they can still change here")

        _ = await model.advance()                       // health
        let user = await model.advance()                // notifications, the last step
        #expect(user?.needsOnboarding == false)
        #expect(auth.onboardingCalls.count == 1)
    }

    @Test func aServerFieldErrorReturnsToItsStep() async {
        let auth = FakeAuth(onboardingError: .fieldValidation(message: "Check the fields.", fields: ["focus_areas": "Pick at least one focus area."]))
        let model = await WizardModel.atGoal(auth: auth)

        _ = await model.advance()

        #expect(model.step == .focusAreas)
        #expect(model.fieldErrors["focus_areas"] == "Pick at least one focus area.")
    }

    @Test func quittingHalfwayResumesWhereItStopped() async {
        let defaults = UserDefaults.ephemeral()
        let first = WizardModel(user: .fixture, auth: FakeAuth(), defaults: defaults)
        _ = await first.advance()
        first.toggle(.learning)
        _ = await first.advance()

        let relaunched = WizardModel(user: .fixture, auth: FakeAuth(), defaults: defaults)
        #expect(relaunched.step == .coachingStyle)
        #expect(relaunched.draft.focusAreas == [.learning])
    }
}

@MainActor
struct GuidedTourTests {
    @Test func runsThreeStepsThenStaysFinished() {
        let defaults = UserDefaults.ephemeral()
        let tour = GuidedTour(defaults: defaults)
        tour.startIfNeeded()
        #expect(tour.current == .today)
        #expect(tour.progressLabel == "1 of 3")

        tour.advance(); tour.advance(); tour.advance()
        #expect(tour.current == nil)

        let nextLaunch = GuidedTour(defaults: defaults)
        nextLaunch.startIfNeeded()
        #expect(nextLaunch.current == nil)
    }

    @Test func skippingEndsItAndSettingsBringsItBack() async {
        let tour = GuidedTour(defaults: .ephemeral())
        tour.startIfNeeded()
        tour.skip()
        #expect(tour.isFinished)

        await tour.restart()
        #expect(tour.current == .today)
    }
}

@MainActor
struct RouterTests {
    @Test(arguments: [
        ("khepri://today", AppDestination.tab(.today)),
        ("khepri://coach", .tab(.coach)),
        ("khepri://settings", .settings),
        ("/app/check-ins", .checkInFlow),
        ("khepri://care", .section("care")),
        ("khepri://more", .tab(.more)),
        ("khepri://training/next", .nextWorkout(start: false)),
        ("khepri://training/next/start", .nextWorkout(start: true)),
        ("/app/chat/33333333-3333-3333-3333-333333333333", .tab(.coach)),
        ("https://kheprios.com/app/training/abc", .plan(.training)),
        ("khepri://training/plan-1/2", .trainingDay(2)),
        ("khepri://training/plan-1/2/start", .startWorkout(2)),
        ("/app/decisions/44444444-4444-4444-4444-444444444444", .decision("44444444-4444-4444-4444-444444444444")),
        ("/app/decisions/not-an-id", .section("decisions")),
        ("https://kheprios.com/i/k7m2p9qx4r", .invite("k7m2p9qx4r")),
        ("khepri://i/K7M2P9QX4R", .invite("k7m2p9qx4r")),
        ("khepri://friends", .section("friends")),
        ("khepri://weekly", .weeklyReview),
        ("/app/weekly", .weeklyReview),
        ("/app/first-week/review", .firstWeekReview),
        ("https://kheprios.com/app/first-week/review", .firstWeekReview),
        ("/app/first-week", .tab(.today)),
        ("https://kheprios.com/i/c/q8w3n5k2ht", .crewJoin("q8w3n5k2ht")),
        ("khepri://crews", .section("crews")),
        ("khepri://exercises/push-up", .exercise("push-up")),
        ("/app/exercises/goblet-squat", .exercise("goblet-squat")),
        ("khepri://exercises", .plan(.training)),
        ("khepri://goals/55555555-5555-5555-5555-555555555555", .goal("55555555-5555-5555-5555-555555555555")),
        ("khepri://goals/not-an-id", .progress(.goals)),
        ("khepri://check-ins?mood=4", .checkIn(mood: 4)),
        ("/app/check-ins?mood=2", .checkIn(mood: 2)),
        ("khepri://check-ins?mood=9", .checkInFlow),
        ("/app/daily", .section("daily")),
        ("khepri://daily", .section("daily")),
        // The web's /app/progress is the progress check, where its reminder
        // leads; khepri://progress is still the Progress tab.
        ("/app/progress", .progress(.progressCheck)),
        ("https://kheprios.com/app/progress", .progress(.progressCheck)),
        ("https://rumosol.com/app/training/abc", .plan(.training)),
        ("https://rumosol.com/i/k7m2p9qx4r", .invite("k7m2p9qx4r")),
        ("https://rumosol.com/i/c/q8w3n5k2ht", .crewJoin("q8w3n5k2ht")),
        ("https://rumosol.com/app/progress", .progress(.progressCheck)),
        ("khepri://progress", .tab(.progress)),
        ("khepri://progress-check", .progress(.progressCheck)),
        ("/app/insights", .tab(.progress)),
        ("khepri://plan", .tab(.plan)),
        ("khepri://training", .plan(.training)),
        ("khepri://workouts", .plan(.training)),
        ("khepri://activity", .plan(.training)),
        ("khepri://nutrition", .plan(.meals)),
        ("/app/nutrition/log", .plan(.meals)),
        ("khepri://reports", .progress(.reports)),
        ("khepri://awards", .progress(.awards)),
        ("khepri://memories", .coachContext(.memories)),
        ("/app/knowledge", .coachContext(.knowledge)),
        ("khepri://mind", .section("mind")),
        ("khepri://inbox", .section("inbox")),
    ])
    func mapsLinksToDestinations(_ link: String, _ expected: AppDestination) throws {
        #expect(AppRouter.destination(for: try #require(URL(string: link))) == expected)
    }

    @Test func leavesForeignLinksAlone() throws {
        #expect(AppRouter.destination(for: try #require(URL(string: "https://example.com/app/chat"))) == nil)
        #expect(AppRouter.destination(for: try #require(URL(string: "https://rumosol.com.example.com/app/chat"))) == nil)
        #expect(AppRouter.destination(for: try #require(URL(string: "khepri://nowhere"))) == nil)
    }

    @Test func settingsOpensFromTheMoreTab() throws {
        let router = AppRouter()
        router.open(url: try #require(URL(string: "khepri://settings")))
        #expect(router.selectedTab == .more)
        #expect(router.showsSettings)
    }

    /// A link reaches its screen through the tab that now holds it.
    @Test func movedScreensOpenInTheirNewHomes() {
        let router = AppRouter(defaults: .ephemeral())
        router.open(.plan(.meals))
        #expect(router.selectedTab == .plan)
        #expect(router.planSegment == .meals)
        router.open(.startWorkout(1))
        #expect(router.planSegment == .training)
        #expect(router.openTrainingDay == 1)
        router.open(.goal("55555555-5555-5555-5555-555555555555"))
        #expect(router.selectedTab == .progress)
        #expect(router.openProgress == .goals)
        #expect(router.openGoal != nil)
        router.open(.coachContext(.knowledge))
        #expect(router.selectedTab == .coach)
        #expect(router.coachContext == .knowledge)
    }

    /// Plan leaves an open workout for a link to a segment, but not for a link
    /// to a workout, which opens its own.
    @Test func onlyALinkToASegmentClearsWhatPlanHasOpen() {
        let router = AppRouter(defaults: .ephemeral())
        router.open(.trainingDay(0))
        router.open(.startWorkout(1))
        #expect(router.planLinks == 0)
        router.open(.plan(.meals))
        #expect(router.planLinks == 1)
        router.open(.plan(.meals))
        #expect(router.planLinks == 2, "the same link again still lands")
    }

    @Test func planComesBackOnTheSegmentLastChosen() {
        let defaults = UserDefaults.ephemeral()
        #expect(AppRouter(defaults: defaults).planSegment == .training)
        AppRouter(defaults: defaults).open(.plan(.week))
        #expect(AppRouter(defaults: defaults).planSegment == .week)
    }

    /// A nudge's mood starts the check-in where the person is.
    @Test func aMoodLinkOpensTheCheckInOverTheTab() {
        let router = AppRouter()
        router.open(.checkIn(mood: 4))
        #expect(router.selectedTab == .today)
        #expect(router.showsCheckInFlow)
        #expect(router.checkInMood == 4)
    }

    @Test func askingTheCoachOpensTheCoachTabWithADraft() {
        let router = AppRouter()
        router.open(.askCoach("About today's post: "))
        #expect(router.selectedTab == .coach)
        #expect(router.coachDraft == "About today's post: ")
    }

    /// A crew push's link: More → Crews → that crew, on that channel.
    @Test func crewChannelLinkRoutes() throws {
        let crew = "66666666-6666-6666-6666-666666666666"
        let channel = "77777777-7777-7777-7777-777777777777"
        let url = try #require(URL(string: "/app/crews/\(crew)/c/\(channel)"))
        #expect(AppRouter.destination(for: url) == .crewChannel(crewID: crew, channelID: channel))
        #expect(
            AppRouter.destination(for: try #require(URL(string: "khepri://crews/\(crew)/c/\(channel)")))
                == .crewChannel(crewID: crew, channelID: channel)
        )

        let router = AppRouter()
        router.open(url: url)
        #expect(router.selectedTab == .more)
        #expect(router.openSection == "crews")
        #expect(router.openCrew?.crewID == crew)
        #expect(router.openCrew?.channelID == channel)
    }

    /// Tapping the same push twice is two requests: the second must still
    /// land, e.g. after switching to another channel in between.
    @Test func eachCrewLinkTapIsDistinct() throws {
        let link = "/app/crews/66666666-6666-6666-6666-666666666666/c/77777777-7777-7777-7777-777777777777"
        let url = try #require(URL(string: link))
        let router = AppRouter()
        router.open(url: url)
        let first = router.openCrew
        router.open(url: url)
        #expect(first != nil)
        #expect(router.openCrew != first)
        #expect(router.openCrew?.channelID == first?.channelID)
    }

    /// A link for the crew already open moves it to the channel; any other
    /// replaces the open space.
    @Test func crewLinkLandsInTheOpenSpaceOrReplacesIt() {
        let route = CrewRoute(crewID: "66666666-6666-6666-6666-666666666666", channelID: nil)
        #expect(CrewLinkLanding(route, openCrewID: "66666666-6666-6666-6666-666666666666") == .switchChannel)
        #expect(CrewLinkLanding(route, openCrewID: "66666666-6666-6666-6666-66666666666A".lowercased()) == .openSpace)
        #expect(CrewLinkLanding(route, openCrewID: nil) == .openSpace)
        let upper = CrewRoute(crewID: "6666666a-6666-6666-6666-666666666666", channelID: nil)
        #expect(CrewLinkLanding(upper, openCrewID: "6666666A-6666-6666-6666-666666666666") == .switchChannel)
    }

    /// A crew's own link opens its default channel; a malformed one, the list.
    @Test func crewLinkRoutes() throws {
        let crew = "66666666-6666-6666-6666-666666666666"
        #expect(
            AppRouter.destination(for: try #require(URL(string: "https://kheprios.com/app/crews/\(crew)")))
                == .crewChannel(crewID: crew, channelID: nil)
        )
        #expect(AppRouter.destination(for: try #require(URL(string: "/app/crews/not-an-id"))) == .section("crews"))
        #expect(AppRouter.destination(for: try #require(URL(string: "/app/crews/\(crew)/c/nope"))) == .section("crews"))
    }

    @Test func checkInFlowPresentsWithoutLeavingTab() {
        let router = AppRouter()
        router.open(.checkInFlow)
        #expect(router.selectedTab == .today)
        #expect(router.showsCheckInFlow)
    }
}

// MARK: - Fakes

final class FakeAuth: AuthServicing, @unchecked Sendable {
    private(set) var onboardingCalls: [OnboardingAnswers] = []
    private let onboardingError: APIError?

    init(onboardingError: APIError? = nil) {
        self.onboardingError = onboardingError
    }

    func completeOnboarding(_ answers: OnboardingAnswers) async throws -> APIUser {
        onboardingCalls.append(answers)
        if let onboardingError { throw onboardingError }
        var user = APIUser.fixture
        user.needsOnboarding = false
        return user
    }

    func currentUser() async throws -> APIUser { .fixture }
    func today() async throws -> TodayResponse { throw APIError.invalidResponse }
    func login(email: String, password: String) async throws -> AuthSession { throw APIError.invalidResponse }
    func signup(email: String, password: String, passwordConfirmation: String, displayName: String) async throws -> AuthSession { throw APIError.invalidResponse }
    func forgotPassword(email: String) async throws {}
    func signInWithGoogle() async throws -> AuthSession { throw APIError.invalidResponse }
    func signInWithApple() async throws -> AuthSession { throw APIError.invalidResponse }
    func signInWithPasskey() async throws -> AuthSession { throw APIError.invalidResponse }
    func registerPasskey(email: String, displayName: String) async throws -> AuthSession { throw APIError.invalidResponse }
    func logout() async {}
}

extension APIUser {
    static let fixture = APIUser(
        id: "22222222-2222-2222-2222-222222222222",
        email: "ana@example.com",
        displayName: "Ana",
        timezone: "Europe/Lisbon",
        needsOnboarding: true
    )
}

extension UserDefaults {
    /// A throwaway suite, so tests never see each other's saved state.
    static func ephemeral() -> UserDefaults {
        let name = "test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }
}

extension WizardModel {
    /// A wizard with valid answers, standing on the goal step.
    static func atGoal(auth: FakeAuth) async -> WizardModel {
        let model = WizardModel(user: .fixture, auth: auth, defaults: .ephemeral())
        _ = await model.advance()
        model.toggle(.fitness)
        _ = await model.advance()
        model.choose(.direct)
        _ = await model.advance()
        model.setGoal("Run a half marathon")
        return model
    }
}

@MainActor
struct CheckInActionsTests {
    @Test func eachButtonOpensTodaysCheckInWithItsMood() throws {
        let actions = CheckInActions.category.actions
        #expect(actions.map(\.title) == ["Good", "Okay", "Low"])
        let moods = actions.map { CheckInActions.mood(forAction: $0.identifier) }
        #expect(moods == [4, 3, 2])
        for mood in moods.compactMap({ $0 }) {
            #expect(AppRouter.destination(for: CheckInActions.url(mood: mood)) == .checkIn(mood: mood))
        }
    }

    @Test func aPlainTapPicksNoMood() {
        #expect(CheckInActions.mood(forAction: "com.apple.UNNotificationDefaultActionIdentifier") == nil)
        #expect(CheckInActions.mood(forAction: "CHECKIN_MOOD_7") == nil)
    }

    @Test func matchesTheServersCategoryName() {
        // nudges.CategoryCheckIn in north-web-app.
        #expect(CheckInActions.categoryIdentifier == "CHECKIN")
    }
}

@MainActor
struct CoachActionsTests {
    /// The names must match nudges.CategoryCoachLighter / CategoryCoachMissed
    /// on the server, or the banner arrives without buttons.
    @Test func categoriesMatchTheServer() {
        let names = Set(CoachActions.categories.map(\.identifier))
        #expect(names == ["COACH_LIGHTER", "COACH_MISSED"])
    }

    /// Each button answers with what POST /outreach/{id}/actions expects.
    @Test func eachButtonCarriesItsAnswer() {
        let answers = CoachActions.categories.flatMap(\.actions).map { CoachActions.answer(forAction: $0.identifier) }
        #expect(answers == ["undo", "today", "tomorrow", "let_go"])
        // Answered without opening the app.
        #expect(CoachActions.categories.flatMap(\.actions).allSatisfy { !$0.options.contains(.foreground) })
    }

    @Test func aPlainTapIsNoAnswer() {
        #expect(CoachActions.answer(forAction: "com.apple.UNNotificationDefaultActionIdentifier") == nil)
        #expect(CoachActions.answer(forAction: "CHECKIN_MOOD_4") == nil)
        #expect(CoachActions.answer(forAction: "COACH_ANSWER_") == nil)
    }
}
