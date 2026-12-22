import Foundation

/// What a person needs to connect an AI assistant to Rumosol over MCP: the
/// connector URL, and the message for an assistant that builds the connector
/// itself.
///
/// The message never holds a key, real or placeholder. The assistant asks for
/// the key through its own secure credential prompt, which is the only place a
/// key is safe to paste, so the message is safe to share off the phone.
struct AssistantSetup: Equatable {
    let connectorURL: String
    let message: String

    /// Prefers the server's `museMessage` and falls back to the same template
    /// for a server that predates it.
    init(connectorURL: String, serverMessage: String?) {
        self.connectorURL = connectorURL
        if let serverMessage, !serverMessage.isEmpty {
            message = serverMessage
        } else {
            message = Self.message(connectorURL: connectorURL)
        }
    }

    /// The shared connector template, word for word, as north-client's
    /// `connections.museMessage` writes it. English in every language: the
    /// assistant is its reader.
    static func message(connectorURL: String) -> String {
        [
            "Create a custom connector named Rumosol. "
                + "It is a remote MCP server using streamable HTTP at \(connectorURL).",
            "It needs the header \"Authorization: Bearer <key>\".",
            "Ask me for the key through your secure credential prompt, not in this chat.",
            "Then list its tools to check that it works."
        ].joined(separator: " ")
    }

    /// What "Send setup to my computer" shares: the message alone, never a key.
    var shareText: String { message }
}
