import Foundation
import Testing
@testable import khepri

struct AssistantSetupTests {
    private let url = "https://kheprios.com/mcp"

    @Test func messageNamesTheAppTheURLAndWhereTheKeyGoes() {
        let message = AssistantSetup.message(connectorURL: url)
        #expect(message.contains("custom connector named Rumosol"))
        #expect(message.contains("streamable HTTP at https://kheprios.com/mcp."))
        #expect(message.contains("\"Authorization: Bearer <key>\""))
        #expect(message.contains("secure credential prompt"))
    }

    @Test func messageNeverCarriesAKey() {
        let message = AssistantSetup.message(connectorURL: url)
        #expect(!message.contains("nk_"))
        #expect(!message.contains("PASTE_YOUR_KEY"))
        #expect(!message.contains("\n"))
    }

    @Test func prefersTheServersMessageAndFallsBackToTheTemplate() {
        #expect(AssistantSetup(connectorURL: url, serverMessage: "from server").message == "from server")
        let template = AssistantSetup.message(connectorURL: url)
        #expect(AssistantSetup(connectorURL: url, serverMessage: nil).message == template)
        #expect(AssistantSetup(connectorURL: url, serverMessage: "").message == template)
    }

    @Test func sharesTheMessageOnly() {
        let setup = AssistantSetup(connectorURL: url, serverMessage: nil)
        #expect(setup.shareText == setup.message)
        #expect(!setup.shareText.contains("nk_"))
    }

    /// The guide opened from Settings says it came from the app (App Store 3.1.1).
    @Test func guideLinkSaysItCameFromTheApp() {
        #expect(AppEnvironment.connectGuideURL.absoluteString == "https://kheprios.com/connect?from=app")
    }
}
