import GoogleSignIn
import NorthAPI
import NorthKit
import SwiftUI

@main
struct KhepriApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var app = AppModel()
    @State private var router = AppRouter()
    @State private var tour = GuidedTour()
    @State private var crewUnread = CrewUnread()
    @State private var awards = AwardsCenter()
    @State private var aiConsent = AIConsentCenter()
    @State private var notifications = NotificationAccess()

    init() {
        NorthFont.register()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .environment(router)
                .environment(tour)
                .environment(crewUnread)
                .environment(awards)
                .environment(aiConsent)
                .environment(notifications)
                .task {
                    delegate.onOpenURL = { router.open(url: $0) }
                    delegate.onCrewPush = {
                        guard case .signedIn = app.phase else { return }
                        Task { await crewUnread.refresh() }
                    }
                    // Beside the start, never before it: iOS usually answers at
                    // once, but just after a restart it may not answer for a
                    // long time, and the app must open regardless.
                    Task { await notifications.refresh() }
                    await app.start()
                }
                // Badges belong to whoever is signed in.
                .onChange(of: app.phase) { _, phase in
                    switch phase {
                    case .signedIn, .onboarding:
                        Task { await aiConsent.load() }
                    case .signedOut:
                        aiConsent.reset()
                    default:
                        break
                    }
                    if case .signedIn = phase { return }
                    crewUnread.reset()
                    awards.reset()
                }
                .onReceive(NotificationCenter.default.publisher(for: .authSessionDidInvalidate)) { _ in
                    app.sessionEnded()
                }
                .onReceive(NotificationCenter.default.publisher(for: .dayDataDidChange)) { _ in
                    router.dataChanged()
                }
                .onOpenURL { url in
                    // Google's sign-in callback, else one of our own links.
                    if !GIDSignIn.sharedInstance.handle(url) {
                        router.open(url: url)
                    }
                }
        }
    }
}

/// Picks the root screen from the app's phase.
struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(AIConsentCenter.self) private var aiConsent
    @Environment(NotificationAccess.self) private var notifications
    @Environment(\.scenePhase) private var scenePhase

    /// Under test the question stays away unless a test asks for it: every
    /// other UI test would otherwise have to answer it first.
    private var asksAIConsent: Bool {
        guard aiConsent.needsAnswer else { return false }
        if UITesting.isLaunchedByTests && !UITesting.asksAIConsent { return false }
        switch app.phase {
        case .signedIn, .onboarding: return true
        default: return false
        }
    }

    /// Onboarding asks once per account; this catches the installs it missed.
    /// Under test it stays away unless a test asks for it, like the question
    /// above.
    private var asksNotifications: Bool {
        if UITesting.isLaunchedByTests && !UITesting.asksNotifications { return false }
        return notifications.needsAsking
    }

    var body: some View {
        Group {
            switch app.phase {
            case .launching:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .waitingForUnlock:
                UnlockWaitingView()
            case .signedOut:
                LoginScreen(onAuthenticated: {
                    Task { await app.didSignIn() }
                })
            case .onboarding(let user):
                WizardView(
                    user: user,
                    onComplete: { app.didCompleteOnboarding($0) },
                    onSignOut: { Task { await app.signOut() } }
                )
            case .signedIn(let user):
                // In place of the app rather than over it: a cover here would
                // compete with the tour, new badges and a resumed workout.
                if asksNotifications {
                    NotificationsStep(next: {})
                } else {
                    MainTabView(user: user)
                }
            case .failed(let message):
                ContentUnavailableView {
                    Label("Could not load your account", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try Again") { Task { await app.retry() } }
                    Button("Sign Out", role: .destructive) { Task { await app.signOut() } }
                }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: app.phase)
        .animation(.easeInOut(duration: 0.25), value: asksNotifications)
        // On the windows rather than `.preferredColorScheme`: it reaches
        // UIKit-presented sheets too, and going back to System undoes cleanly.
        .onAppear { app.appearance.apply() }
        .onChange(of: app.appearance) { _, appearance in appearance.apply() }
        .fullScreenCover(isPresented: .constant(asksAIConsent)) { AIConsentScreen() }
        // A launch with no connection leaves the answer unknown; ask again.
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            // They may have been turned on or off in the Settings app.
            Task { await notifications.refresh() }
            switch app.phase {
            case .signedIn, .onboarding: Task { await aiConsent.load() }
            default: break
            }
        }
    }
}
