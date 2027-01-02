import Foundation

/// How the coach is, for the header's dot and the ring on the quick coach.
enum CoachMood: Equatable {
    case idle
    /// It asked something, or something went wrong: the next move is theirs.
    case waiting
    case listening
    case working
    case celebrating
}

/// The header's dot and status line, derived from a conversation.
///
/// `resolve` is pure so every state can be tested without a screen. The state
/// that lasts only a moment after a reply ends comes in as a `Flash` the
/// screen holds and clears on a timer.
struct CoachActivity: Equatable {
    var mood: CoachMood
    var status: String

    /// A short-lived state after a reply ends.
    enum Flash: Equatable {
        case done

        var duration: Duration { .milliseconds(1200) }
    }

    static let ready = CoachActivity(mood: .idle, status: String(localized: "Ready", comment: "Coach status, under the chat's title"))
    static let catchingUp = CoachActivity(mood: .working, status: String(localized: "Catching up", comment: "Coach status, under the chat's title"))

    /// Precedence: loading, a reply being written, an answered question still
    /// running, a reply the app lost track of, a question for the person, a
    /// flash, the composer, a failed reply, an ended reflection, then Ready.
    static func resolve(
        phase: ConversationStore.Phase,
        hasReplyText: Bool = false,
        awaitingApproval: Bool = false,
        isDeciding: Bool = false,
        isStillThinking: Bool = false,
        replyFailed: Bool = false,
        ended: Bool = false,
        flash: Flash? = nil,
        isListening: Bool = false
    ) -> CoachActivity {
        switch phase {
        case .loading:
            return .catchingUp
        case .failed:
            return CoachActivity(mood: .waiting, status: String(localized: "Hit a snag", comment: "Coach status, under the chat's title"))
        case .replying:
            let status = hasReplyText
                ? String(localized: "Writing", comment: "Coach status, under the chat's title")
                : String(localized: "Thinking", comment: "Coach status, under the chat's title")
            return CoachActivity(mood: .working, status: status)
        case .ready:
            break
        }
        // Said yes: the write is running, so stop asking for the OK.
        if isDeciding { return CoachActivity(mood: .working, status: String(localized: "On it", comment: "Coach status, under the chat's title")) }
        // The connection dropped mid-reply; the server is still writing it.
        if isStillThinking { return CoachActivity(mood: .working, status: String(localized: "Still thinking", comment: "Coach status, under the chat's title")) }
        if awaitingApproval { return CoachActivity(mood: .waiting, status: String(localized: "Needs your OK", comment: "Coach status, under the chat's title")) }
        if flash == .done { return CoachActivity(mood: .celebrating, status: String(localized: "Finished", comment: "Coach status, under the chat's title")) }
        if isListening { return CoachActivity(mood: .listening, status: String(localized: "Listening", comment: "Coach status, under the chat's title")) }
        if replyFailed { return CoachActivity(mood: .waiting, status: String(localized: "Hit a snag", comment: "Coach status, under the chat's title")) }
        if ended { return CoachActivity(mood: .idle, status: String(localized: "Reflection finished", comment: "Coach status, under the chat's title")) }
        return .ready
    }

    /// The header for a conversation as the store has it now.
    static func resolve(_ store: ConversationStore, flash: Flash?, isListening: Bool) -> CoachActivity {
        let reply = store.messages.last.flatMap { $0.role == .coach && $0.isStreaming ? $0 : nil }
        return resolve(
            phase: store.phase,
            hasReplyText: !(reply?.text.isEmpty ?? true),
            awaitingApproval: store.pendingApproval != nil,
            isDeciding: store.isDeciding,
            isStillThinking: store.isAwaitingReply,
            replyFailed: store.replyError != nil,
            ended: store.ended,
            flash: flash,
            isListening: isListening
        )
    }

    /// The flash a reply earns when it ends: done, unless it failed, stopped
    /// to ask, or the person stopped it.
    static func flash(
        from old: ConversationStore.Phase,
        to new: ConversationStore.Phase,
        replyFailed: Bool,
        awaitingApproval: Bool,
        stopped: Bool
    ) -> Flash? {
        guard old == .replying, new == .ready, !replyFailed, !awaitingApproval, !stopped else { return nil }
        return .done
    }
}
