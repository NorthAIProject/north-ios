import Foundation
import HTTPTypes
import Synchronization
import NorthAPI
import OpenAPIRuntime
import Testing
@testable import khepri

@MainActor
struct ConversationStoreTests {
    @Test func aReplyStreamsIntoOneMessageThatBecomesTheStoredOne() async throws {
        let coach = FakeCoach(reply: [.token("Hands under "), .token("shoulders."), .exercises(["push-up"]), .done(messageID: "stored-1")])
        let store = ConversationStore(conversationID: "c1", title: "Push-ups", coach: coach)
        await store.load()

        store.send("How do I do a push-up?")
        try await waitUntilReady(store)

        #expect(store.messages.map(\.role) == [.user, .coach])
        let reply = try #require(store.messages.last)
        #expect(reply.text == "Hands under shoulders.")
        #expect(reply.exercises == ["push-up"])
        #expect(reply.id == "stored-1")
        #expect(reply.isStored && !reply.isStreaming)
        #expect(coach.sent == ["How do I do a push-up?"])
        #expect(store.dataChanges == 0, "a plain reply changes nothing else")
    }

    @Test func aTurnThatStopsToAskLeavesNoEmptyBubble() async throws {
        let approval = ToolApproval(messageId: "m9", calls: [.init(name: "log_check_in", summary: "Log today's check-in: mood 4, energy 3")])
        let coach = FakeCoach(reply: [.approval(approval), .done(messageID: nil)], resume: [.token("Logged."), .done(messageID: "stored-2")])
        let store = ConversationStore(conversationID: "c1", title: "", coach: coach)
        await store.load()

        store.send("Log my check-in")
        try await waitUntilReady(store)
        #expect(store.messages.map(\.role) == [.user])
        #expect(store.pendingApproval == approval)
        #expect(!store.canSend, "the coach is waiting on an answer")

        await store.decide(approve: true)
        try await waitUntilReady(store)
        #expect(coach.decisions == [true])
        #expect(store.pendingApproval == nil)
        #expect(store.messages.last?.text == "Logged.")
        #expect(store.dataChanges == 2, "on approval, and again once the tools' reply ends")
    }

    /// Any other card holds the composer; a plate's is corrected by typing.
    @Test func aPlateIsCorrectedByTypingPastItsCard() async throws {
        let meal = MealEstimate(name: "Rice", items: [.init(name: "Rice", grams: 100, calories: 128, proteinG: 3, carbG: 28, fatG: 0)],
                                totals: .init(calories: 128, proteinG: 3, fatG: 0, carbG: 28), confidence: "low")
        let plate = ToolApproval(messageId: "m9", calls: [.init(name: "log_meal_estimate", summary: "Add Rice", meal: meal)])
        let store = ConversationStore(
            conversationID: "c1", title: "", coach: FakeCoach(reply: [.approval(plate), .done(messageID: nil)])
        )
        await store.load()
        store.send("What is this?")
        try await waitUntilReady(store)
        #expect(store.pendingApproval == plate && store.canSendMessage("The rice was 200 g"))

        store.send("The rice was 200 g")
        #expect(store.pendingApproval == nil, "the old plate must not stay on offer")
        try await waitUntilReady(store)

        let write = ToolApproval(messageId: "m9", calls: [.init(name: "create_workout_plan", summary: "Create a 4-day plan")])
        let other = ConversationStore(
            conversationID: "c2", title: "", coach: FakeCoach(reply: [.approval(write), .done(messageID: nil)])
        )
        await other.load()
        other.send("Make me a plan")
        try await waitUntilReady(other)
        #expect(!other.canSendMessage("Make it 3 days"))
    }

    @Test func aSecondTapWhileAllowingSendsNothing() async throws {
        let approval = ToolApproval(messageId: "m9", calls: [.init(name: "create_workout_plan", summary: "Create a 4-day plan")])
        let coach = FakeCoach(reply: [.approval(approval), .done(messageID: nil)], resume: [.token("Done."), .done(messageID: "stored-2")])
        coach.decideDelay = .milliseconds(200)
        let store = ConversationStore(conversationID: "c1", title: "", coach: coach)
        await store.load()
        store.send("Make me a plan")
        try await waitUntilReady(store)

        let first = Task { await store.decide(approve: true) }
        for _ in 0..<100 where !store.isDeciding {
            try await Task.sleep(for: .milliseconds(2))
        }
        #expect(store.isDeciding)
        #expect(CoachActivity.resolve(store, flash: nil, isListening: false) == CoachActivity(mood: .working, status: "On it"))

        await store.decide(approve: true)
        await first.value
        #expect(coach.decisions == [true], "the second tap must not reach the server")
        #expect(!store.isDeciding)
    }

    @Test func aFailedAllowKeepsTheQuestionToTryAgain() async throws {
        let approval = ToolApproval(messageId: "m9", calls: [.init(name: "create_workout_plan", summary: "Create a 4-day plan")])
        let coach = FakeCoach(reply: [.approval(approval), .done(messageID: nil)])
        coach.decideError = APIError.server("The coach is busy right now.")
        let store = ConversationStore(conversationID: "c1", title: "", coach: coach)
        await store.load()
        store.send("Make me a plan")
        try await waitUntilReady(store)

        await store.decide(approve: true)
        #expect(store.pendingApproval == approval)
        #expect(store.replyError != nil)
        #expect(!store.isDeciding, "the buttons come back so the person can try again")
    }

    @Test func aFailedReplyShowsItsReasonAndKeepsTheQuestion() async throws {
        let coach = FakeCoach(reply: [.failed("The coach is busy right now."), .done(messageID: nil)])
        let store = ConversationStore(conversationID: "c1", title: "", coach: coach)
        await store.load()

        store.send("Hello")
        try await waitUntilReady(store)

        #expect(store.messages.map(\.text) == ["Hello"])
        #expect(store.replyError == "The coach is busy right now.")
    }

    @Test func ratingTheSameWayTwiceClearsIt() async throws {
        let coach = FakeCoach(history: [ChatMessage(id: "r1", role: .coach, text: "Try this.", attachments: [], exercises: [], createdAt: .now)])
        let store = ConversationStore(conversationID: "c1", title: "", coach: coach)
        await store.load()
        let reply = try #require(store.messages.first)

        await store.rate(reply, helpful: true)
        #expect(store.messages.first?.helpful == true)
        await store.rate(try #require(store.messages.first), helpful: true)
        #expect(store.messages.first?.helpful == nil)
        #expect(coach.ratings == [true, nil])
    }

    @Test func aMessageCarriesTheAttachmentThenLetsItGo() async throws {
        let coach = FakeCoach(reply: [.token("Got it."), .done(messageID: "stored-1")])
        let store = ConversationStore(conversationID: "c1", title: "", coach: coach)
        await store.load()

        store.attach(ImportFile(filename: "dieta.pdf", data: Data("%PDF".utf8)))
        #expect(store.isUploading)
        #expect(!store.canSendMessage("hello"), "nothing goes while the file is on its way")
        store.send("hello")
        #expect(coach.sent.isEmpty && store.messages.isEmpty, "sending during the upload sends nothing")
        try await waitUntilUploaded(store)
        #expect(store.attachment == coach.uploaded)
        #expect(store.canSendMessage(""), "a file alone is a message")

        store.send("")
        try await waitUntilReady(store)
        #expect(coach.sentMedia == ["55555555-5555-5555-5555-555555555555"])
        #expect(coach.sent == [""])
        #expect(store.attachment == nil, "the next message starts without it")
        #expect(store.messages.first?.attachments == [coach.uploaded])

        store.send("And one more thing")
        try await waitUntilReady(store)
        #expect(coach.sentMedia == ["55555555-5555-5555-5555-555555555555", nil])
    }

    @Test func aRemovedAttachmentIsNotSent() async throws {
        let coach = FakeCoach(reply: [.token("Hi."), .done(messageID: "stored-1")])
        let store = ConversationStore(conversationID: "c1", title: "", coach: coach)
        await store.load()
        store.attach(ImportFile(filename: "dieta.pdf", data: Data("%PDF".utf8)))
        try await waitUntilUploaded(store)

        store.removeAttachment()
        #expect(!store.canSendMessage(""))
        store.send("Hello")
        try await waitUntilReady(store)
        #expect(coach.sentMedia == [nil])
    }

    @Test func removingAFileStillUploadingDropsIt() async throws {
        let coach = FakeCoach()
        coach.uploadDelay = .milliseconds(100)
        let store = ConversationStore(conversationID: "c1", title: "", coach: coach)
        await store.load()

        store.attach(ImportFile(filename: "dieta.pdf", data: Data("%PDF".utf8)))
        store.removeAttachment()
        #expect(!store.isUploading)
        try await Task.sleep(for: .milliseconds(200))
        #expect(store.attachment == nil && store.attachmentError == nil)
    }

    @Test func aRefusedFileSaysWhyAndSendsNothing() async throws {
        let coach = FakeCoach()
        let refusal = "That file type is not supported."
        coach.uploadError = APIError.fieldValidation(message: "Invalid", fields: ["file": refusal])
        let store = ConversationStore(conversationID: "c1", title: "", coach: coach)
        await store.load()

        store.attach(ImportFile(filename: "notes.xls", data: Data("x".utf8)))
        try await waitUntilUploaded(store)
        #expect(store.attachment == nil)
        #expect(store.attachmentError == refusal)
        #expect(!store.canSendMessage(""))
    }

    @Test func anOldServerWithoutUploadsSaysSoInsteadOfNotFound() async throws {
        for status in [404, 405] {
            let transport = StatusTransport(status: status)
            let client = NorthAPI.client(baseURL: URL(string: "https://example.com")!, token: { nil }, transport: transport)
            let store = ConversationStore(
                conversationID: "c1", title: "", coach: CoachService(api: client, generation: client)
            )

            store.attach(ImportFile(filename: "dieta.pdf", data: Data("%PDF".utf8)))
            try await waitUntilUploaded(store)
            #expect(transport.lastPath?.hasSuffix("/conversations/c1/attachments") == true)
            #expect(store.attachment == nil)
            #expect(store.attachmentError == "Attachments aren't available yet.", "status \(status)")
        }
    }

    @Test func aFileOverTheLimitIsNotUploaded() async throws {
        let coach = FakeCoach()
        let store = ConversationStore(conversationID: "c1", title: "", coach: coach)
        await store.load()

        store.attach(ImportFile(filename: "scan.pdf", data: Data(count: ConversationStore.maxAttachmentBytes + 1)))
        #expect(coach.uploads.isEmpty)
        #expect(store.attachmentError == "That file is larger than 8 MB.")
    }

    @Test func aDocumentGoesUpUnderItsExtensionsType() {
        #expect(ImportFile(filename: "dieta.pdf", data: Data()).mimeType == "application/pdf")
        let docx = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
        #expect(ImportFile(filename: "plano.docx", data: Data()).mimeType == docx)
        #expect(ImportFile(filename: "photo.jpg", data: Data()).mimeType == "image/jpeg")
        #expect(ImportFile(filename: "mystery", data: Data()).mimeType == "application/octet-stream")
    }

    private func waitUntilUploaded(_ store: ConversationStore) async throws {
        for _ in 0..<200 where store.isUploading {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(!store.isUploading)
    }

    private func waitUntilReady(_ store: ConversationStore) async throws {
        for _ in 0..<200 where store.phase != .ready {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(store.phase == .ready)
    }
}

/// The header's ring and status line, as Loci's Muse chat has them.
@MainActor
struct CoachActivityTests {
    @Test func eachStateHasItsMoodAndStatus() {
        #expect(CoachActivity.resolve(phase: .ready) == .ready)
        #expect(CoachActivity.resolve(phase: .loading) == CoachActivity(mood: .working, status: "Catching up"))
        #expect(CoachActivity.resolve(phase: .replying) == CoachActivity(mood: .working, status: "Thinking"))
        #expect(CoachActivity.resolve(phase: .replying, hasReplyText: true) == CoachActivity(mood: .working, status: "Writing"))
        #expect(CoachActivity.resolve(phase: .ready, awaitingApproval: true) == CoachActivity(mood: .waiting, status: "Needs your OK"))
        #expect(CoachActivity.resolve(phase: .ready, awaitingApproval: true, isDeciding: true) == CoachActivity(mood: .working, status: "On it"))
        #expect(CoachActivity.resolve(phase: .ready, flash: .done) == CoachActivity(mood: .celebrating, status: "Finished"))
        #expect(CoachActivity.resolve(phase: .ready, isListening: true) == CoachActivity(mood: .listening, status: "Listening"))
        #expect(CoachActivity.resolve(phase: .ready, replyFailed: true) == CoachActivity(mood: .waiting, status: "Hit a snag"))
        #expect(CoachActivity.resolve(phase: .failed("offline")) == CoachActivity(mood: .waiting, status: "Hit a snag"))
        #expect(CoachActivity.resolve(phase: .ready, ended: true) == CoachActivity(mood: .idle, status: "Reflection finished"))
    }

    @Test func aReplyBeingWrittenOutranksEverythingElse() {
        let activity = CoachActivity.resolve(phase: .replying, awaitingApproval: true, replyFailed: true, flash: .done, isListening: true)
        #expect(activity.status == "Thinking")
        #expect(CoachActivity.resolve(phase: .ready, awaitingApproval: true, isListening: true).status == "Needs your OK")
        #expect(CoachActivity.resolve(phase: .ready, replyFailed: true, isListening: true).mood == .listening)
    }

    @Test func onlyAReplyThatFinishesByItselfEarnsDone() {
        #expect(CoachActivity.flash(from: .replying, to: .ready, replyFailed: false, awaitingApproval: false, stopped: false) == .done)
        #expect(CoachActivity.flash(from: .replying, to: .ready, replyFailed: true, awaitingApproval: false, stopped: false) == nil)
        #expect(CoachActivity.flash(from: .replying, to: .ready, replyFailed: false, awaitingApproval: true, stopped: false) == nil)
        #expect(CoachActivity.flash(from: .replying, to: .ready, replyFailed: false, awaitingApproval: false, stopped: true) == nil)
        #expect(CoachActivity.flash(from: .loading, to: .ready, replyFailed: false, awaitingApproval: false, stopped: false) == nil)
    }

    @Test func theStoreDrivesTheHeaderFromThinkingToWriting() async throws {
        let coach = FakeCoach(reply: [.token("Hands under "), .done(messageID: "stored-1")])
        let store = ConversationStore(conversationID: "c1", title: "", coach: coach)
        #expect(CoachActivity.resolve(store, flash: nil, isListening: false).status == "Catching up")
        await store.load()
        #expect(CoachActivity.resolve(store, flash: nil, isListening: false) == .ready)

        store.send("How do I do a push-up?")
        #expect(CoachActivity.resolve(store, flash: nil, isListening: false).status == "Thinking")
        for _ in 0..<200 where store.phase != .ready {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(CoachActivity.resolve(store, flash: nil, isListening: false) == .ready)
    }
}

struct CoachEventDecodingTests {
    @Test func decodesEachFrameByName() throws {
        #expect(try CoachService.decode(ServerSentEvent(event: "token", data: #"{"text":"Hi"}"#)) == .token("Hi"))
        #expect(try CoachService.decode(ServerSentEvent(event: "exercises", data: #"{"slugs":["push-up"]}"#)) == .exercises(["push-up"]))
        #expect(try CoachService.decode(ServerSentEvent(event: "done", data: "{}")) == .done(messageID: nil))
    }

    @Test func skipsEventsItDoesNotKnow() throws {
        #expect(try CoachService.decode(ServerSentEvent(event: "future-feature", data: "{}")) == nil)
    }
}

// MARK: - Fake

final class FakeCoach: CoachServicing, @unchecked Sendable {
    private let history: [ChatMessage]
    private let replyEvents: [CoachEvent]
    private let resumeEvents: [CoachEvent]
    private(set) var sent: [String] = []
    /// The attachment each reply carried, nil for none.
    private(set) var sentMedia: [String?] = []
    private(set) var uploads: [ImportFile] = []
    var uploaded = ChatAttachment(
        mediaId: "55555555-5555-5555-5555-555555555555", kind: "file", mimeType: "application/pdf", name: "dieta.pdf"
    )
    var uploadError: Error?
    /// How long an upload takes.
    var uploadDelay: Duration?
    private(set) var decisions: [Bool] = []
    private(set) var ratings: [Bool?] = []
    /// How long deciding takes, as a training plan does on the server.
    var decideDelay: Duration?
    var decideError: Error?
    /// Thrown after the reply's events, as a dropped connection would.
    var replyFailure: Error?
    /// Holds the reply open, as a slow model does.
    var replyDelay: Duration?
    /// Each fetch returns the next of these, the last one repeating; empty, `history`.
    var details: [ConversationDetail] = []
    private(set) var fetches = 0
    private(set) var resumes = 0
    /// How many conversations were started.
    private(set) var started = 0
    var startError: Error?

    init(history: [ChatMessage] = [], reply: [CoachEvent] = [], resume: [CoachEvent] = []) {
        self.history = history
        self.replyEvents = reply
        self.resumeEvents = resume
    }

    func conversation(_ id: String) async throws -> ConversationDetail {
        fetches += 1
        if !details.isEmpty {
            return details.count > 1 ? details.removeFirst() : details[0]
        }
        return ConversationDetail(
            conversation: .init(id: id, title: "Test", kind: .chat, ended: false, updatedAt: .now),
            messages: history,
            awaitingResume: false
        )
    }

    func uploadAttachment(in conversationID: String, file: ImportFile) async throws -> ChatAttachment {
        uploads.append(file)
        if let uploadDelay { try await Task.sleep(for: uploadDelay) }
        if let uploadError { throw uploadError }
        return uploaded
    }

    func reply(in id: String, text: String, mediaID: String?) -> AsyncThrowingStream<CoachEvent, Error> {
        sent.append(text)
        sentMedia.append(mediaID)
        return Self.stream(replyEvents, delay: replyDelay, failure: replyFailure)
    }

    func resume(_ id: String) -> AsyncThrowingStream<CoachEvent, Error> {
        resumes += 1
        return Self.stream(resumeEvents)
    }

    func decide(in id: String, messageID: String, approve: Bool) async throws {
        decisions.append(approve)
        if let decideDelay { try await Task.sleep(for: decideDelay) }
        if let decideError { throw decideError }
    }

    func rate(in id: String, messageID: String, helpful: Bool?) async throws -> ChatMessage {
        ratings.append(helpful)
        return history[0]
    }

    /// Chats the list pages through, two at a time, or as many as were asked
    /// for when `pageSize` is nil.
    var chats: [ConversationSummary] = []
    var pageSize: Int? = 2
    var deleteError: Error?
    func conversations(matching query: String, before: String?, limit: Int) async throws -> ConversationPage {
        let found = chats.filter { query.isEmpty || $0.title.contains(query) }
        let start = before.flatMap(Int.init) ?? 0
        let end = min(start + (pageSize ?? limit), found.count)
        return .init(conversations: Array(found[start..<end]), nextBefore: end < found.count ? "\(end)" : nil)
    }
    func rename(_ id: String, to title: String) async throws -> ConversationSummary {
        ConversationSummary(id: id, title: title, kind: .chat, ended: false, updatedAt: .now)
    }
    func start(reflection: Bool) async throws -> ConversationSummary {
        started += 1
        if let startError { throw startError }
        return ConversationSummary(id: "c\(started)", title: "New", kind: .chat, ended: false, updatedAt: .now)
    }
    func delete(_ id: String) async throws {
        if let deleteError { throw deleteError }
        chats.removeAll { $0.id == id }
    }
    func exercise(_ slug: String) async throws -> ExerciseDetail { throw APIError.invalidResponse }

    private static func stream(
        _ events: [CoachEvent], delay: Duration? = nil, failure: Error? = nil
    ) -> AsyncThrowingStream<CoachEvent, Error> {
        AsyncThrowingStream { continuation in
            for event in events { continuation.yield(event) }
            guard let delay else {
                continuation.finish(throwing: failure)
                return
            }
            let task = Task {
                try? await Task.sleep(for: delay)
                continuation.finish(throwing: failure)
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

/// Answers every request with one status and an empty body, and records the path.
final class StatusTransport: ClientTransport, Sendable {
    private let status: Int
    private let path = Mutex<String?>(nil)

    init(status: Int) { self.status = status }

    var lastPath: String? { path.withLock { $0 } }

    func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (HTTPResponse, HTTPBody?) {
        path.withLock { $0 = baseURL.path() + (request.path ?? "") }
        return (HTTPResponse(status: .init(code: status)), nil)
    }
}
