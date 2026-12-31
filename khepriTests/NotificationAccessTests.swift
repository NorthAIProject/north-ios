import Testing
import UserNotifications
@testable import khepri

/// iOS as these tests need it: what it answers, and what the app asked of it.
@MainActor
private final class FakeSystem {
    var status: UNAuthorizationStatus
    /// What the person taps on the prompt; nil when iOS fails to show it.
    var answer: UNAuthorizationStatus?
    private(set) var prompts = 0
    private(set) var registrations = 0

    init(_ status: UNAuthorizationStatus, answer: UNAuthorizationStatus? = nil) {
        self.status = status
        self.answer = answer
    }

    func access() -> NotificationAccess {
        NotificationAccess(
            status: { self.status },
            request: {
                self.prompts += 1
                if let answer = self.answer { self.status = answer }
            },
            register: { self.registrations += 1 }
        )
    }
}

@MainActor
struct NotificationAccessTests {
    @Test func anInstallNeverAskedIsAsked() async {
        let access = FakeSystem(.notDetermined).access()
        #expect(!access.needsAsking, "nothing is asked before iOS has been read")
        await access.refresh()
        #expect(access.needsAsking)
    }

    @Test(arguments: [UNAuthorizationStatus.authorized, .provisional, .denied])
    func anInstallThatAnsweredIsNotAskedAgain(status: UNAuthorizationStatus) async {
        let access = FakeSystem(status).access()
        await access.refresh()
        #expect(!access.needsAsking)
        #expect(access.state == (status == .denied ? .off : .on))
    }

    @Test(arguments: [UNAuthorizationStatus.authorized, .denied])
    func eitherAnswerEndsTheQuestion(answer: UNAuthorizationStatus) async {
        let system = FakeSystem(.notDetermined, answer: answer)
        let access = system.access()
        await access.refresh()
        await access.ask()
        #expect(system.prompts == 1)
        #expect(!access.needsAsking)
        #expect(access.state == (answer == .denied ? .off : .on))
    }

    @Test func aPromptThatNeverShowedLetsThePersonIn() async {
        let access = FakeSystem(.notDetermined).access()
        await access.refresh()
        await access.ask()
        #expect(!access.needsAsking)
        await access.refresh()
        #expect(!access.needsAsking)
    }

    @Test func turningThemOnInSettingsRegistersOnce() async {
        let system = FakeSystem(.denied)
        let access = system.access()
        await access.refresh()
        #expect(system.registrations == 0)
        system.status = .authorized
        await access.refresh()
        await access.refresh()
        #expect(access.state == .on)
        #expect(system.registrations == 1)
    }
}
