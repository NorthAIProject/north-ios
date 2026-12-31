import Observation
import UserNotifications

/// Whether iOS lets this install show notifications, and whether to ask.
///
/// The permission belongs to the install and the onboarding answers to the
/// account, so finishing onboarding says nothing about it: somebody who signed
/// up on the web, reinstalled or changed phones has never been asked here, and
/// no reminder can reach them.
@MainActor
@Observable
final class NotificationAccess {
    enum State: Equatable {
        /// Not read yet.
        case unknown
        case notAsked
        /// Refused, or turned off later. Only the Settings app can change it.
        case off
        case on
    }

    private(set) var state: State = .unknown
    private(set) var isAsking = false
    /// iOS can fail to show the prompt and leave the state at `notAsked`. One
    /// try per launch, so that never keeps anybody out of the app.
    private var askedThisLaunch = false

    private let status: () async -> UNAuthorizationStatus
    private let request: () async -> Void
    private let register: () async -> Void

    init(
        status: @escaping () async -> UNAuthorizationStatus = {
            await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        },
        request: @escaping () async -> Void = { _ = await Permissions.requestNotifications() },
        register: @escaping () async -> Void = { await PushRegistration.registerIfAllowed() }
    ) {
        self.status = status
        self.request = request
        self.register = register
    }

    var needsAsking: Bool { state == .notAsked && !askedThisLaunch }

    /// Reads the permission again. Turned on in the Settings app since the last
    /// look, this install registers now rather than at its next launch.
    func refresh() async {
        // Answering the prompt brings the app forward; `ask` reads the answer.
        guard !isAsking else { return }
        let before = state
        await read()
        if state == .on, before == .off || before == .notAsked { await register() }
    }

    /// Shows the iOS prompt, which registers the install when allowed.
    func ask() async {
        guard !isAsking else { return }
        isAsking = true
        defer { isAsking = false }
        await request()
        askedThisLaunch = true
        await read()
    }

    private func read() async {
        state = switch await status() {
        case .notDetermined: .notAsked
        case .denied: .off
        case .authorized, .provisional, .ephemeral: .on
        @unknown default: .unknown
        }
    }
}
