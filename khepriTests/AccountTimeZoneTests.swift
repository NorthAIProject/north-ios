import Foundation
import NorthAPI
import Testing
@testable import khepri

/// Accounts made with Apple or Google start on UTC. The morning reminder goes
/// out at six in the account's zone, so the app replaces that placeholder.
@MainActor
struct AccountTimeZoneTests {
    @Test func theUTCPlaceholderBecomesThisIPhonesZone() async throws {
        let (model, settings) = try makeModel(account: "UTC", iPhone: "America/Sao_Paulo")
        await model.syncFromAccount()

        #expect(settings.savedProfiles.map(\.timezone) == ["America/Sao_Paulo"])
        #expect(settings.savedProfiles.first?.displayName == "Ana")
    }

    @Test func aZoneSomebodyHasIsKeptWhenTheyTravel() async throws {
        let (model, settings) = try makeModel(account: "Europe/Lisbon", iPhone: "Asia/Tokyo")
        await model.syncFromAccount()

        #expect(settings.savedProfiles.isEmpty)
    }

    @Test func anIPhoneOnUTCSavesNothing() async throws {
        for zone in ["UTC", "GMT"] {
            let (model, settings) = try makeModel(account: "UTC", iPhone: zone)
            await model.syncFromAccount()

            #expect(settings.savedProfiles.isEmpty)
        }
    }

    @Test func aFailedSaveIsTriedAgainNextTime() async throws {
        let (model, settings) = try makeModel(account: "UTC", iPhone: "Europe/Madrid")
        settings.failSaves = true
        await model.syncFromAccount()
        #expect(settings.savedProfiles.isEmpty)

        settings.failSaves = false
        await model.syncFromAccount()
        await model.syncFromAccount()
        #expect(settings.savedProfiles.map(\.timezone) == ["Europe/Madrid"])
    }

    private func makeModel(account: String, iPhone: String) throws -> (AppModel, FakeProfileSettings) {
        let defaults = try #require(UserDefaults(suiteName: "AccountTimeZoneTests.\(UUID().uuidString)"))
        let settings = FakeProfileSettings()
        settings.profileTimeZone = account
        let zone = try #require(TimeZone(identifier: iPhone))
        let model = AppModel(auth: FakeAuth(), sessions: AuthSessionManager(secureStore: MemoryStore()),
                             notifications: NotificationCenter(), settings: settings, defaults: defaults,
                             deviceTimeZone: { zone })
        return (model, settings)
    }
}
