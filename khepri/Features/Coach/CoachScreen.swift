import NorthAPI
import NorthKit
import SwiftUI

/// The Coach tab: conversations, newest first, and a way to start one.
struct CoachScreen: View {
    @State private var conversations: [ConversationSummary] = []
    @State private var path: [ConversationSummary] = []
    @State private var loadError: String?
    @State private var isLoading = true
    /// Composer text for a conversation started from a link, by its id.
    @State private var drafts: [String: String] = [:]
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppRouter.self) private var router
    @Environment(AIConsentCenter.self) private var aiConsent

    private let coach: CoachServicing

    init(coach: CoachServicing = CoachService()) {
        self.coach = coach
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
                Group {
                    if aiConsent.choice == .declined {
                        AIOffView()
                    } else if isLoading && conversations.isEmpty {
                        ProgressView()
                    } else if conversations.isEmpty {
                        empty
                    } else {
                        list
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.systemGroupedBackground))
                // Rumosol's mark stands where the title was, as in the thread.
                .safeAreaInset(edge: .top, spacing: 0) {
                    CoachHeader(
                        activity: isLoading && conversations.isEmpty ? .catchingUp : .ready,
                        canvas: Color(.systemGroupedBackground),
                        anchorsTour: true,
                        onLeading: {
                            guard let first = conversations.first else { return }
                            withAnimation { proxy.scrollTo(first.id, anchor: .top) }
                        },
                        onNew: { reflection in Task { await start(reflection: reflection) } }
                    )
                }
            }
            .navigationTitle("Coach")
            .toolbarVisibility(.hidden, for: .navigationBar)
            .navigationDestination(for: ConversationSummary.self) { summary in
                ConversationView(summary: summary, coach: coach, draft: drafts[summary.id] ?? "") { reflection in
                    Task { await start(reflection: reflection) }
                }
            }
            .refreshable { await load() }
            .alert("Coach unavailable", isPresented: Binding(get: { loadError != nil }, set: { if !$0 { loadError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(loadError ?? "")
            }
        }
        .task { await load() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await load() } }
        }
        .onChange(of: router.coachDraft, initial: true) { _, draft in
            guard let draft else { return }
            router.coachDraft = nil
            Task { await start(reflection: false, draft: draft) }
        }
        .onChange(of: router.coachConversation, initial: true) { _, conversation in
            guard let conversation else { return }
            router.coachConversation = nil
            if !conversations.contains(where: { $0.id == conversation.id }) {
                conversations.insert(conversation, at: 0)
            }
            path = [conversation]
        }
        // The tab bar keeps this list alive, and the quick coach starts chats
        // from outside it.
        .onChange(of: router.selectedTab) { _, tab in
            if tab == .coach { Task { await load() } }
        }
    }

    private var list: some View {
        List {
            ForEach(conversations, id: \.id) { conversation in
                NavigationLink(value: conversation) {
                    VStack(alignment: .leading, spacing: 4) {
                        Label {
                            Text(conversation.title)
                                .lineLimit(1)
                        } icon: {
                            Image(systemName: conversation.kind == .reflection ? "sparkles" : "bubble.left")
                                .foregroundStyle(NorthColor.agent)
                        }
                        Text(conversation.updatedAt, format: .relative(presentation: .named))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .onDelete { offsets in
                let doomed = offsets.map { conversations[$0] }
                conversations.remove(atOffsets: offsets)
                Task {
                    for conversation in doomed {
                        try? await coach.delete(conversation.id)
                    }
                }
            }
        }
    }

    private var empty: some View {
        // No icon: the header's mark already says who is listening.
        ContentUnavailableView {
            Text("Talk to your coach")
        } description: {
            Text("Ask about training, a goal, or how your week went. The same coach answers on the web and in Telegram.")
        } actions: {
            Button("Start a Conversation") { Task { await start(reflection: false) } }
                .northProminentButton()
        }
    }

    private func load() async {
        defer { isLoading = false }
        do {
            conversations = try await coach.conversations()
        } catch {
            if conversations.isEmpty { loadError = error.localizedDescription }
        }
    }

    private func start(reflection: Bool, draft: String? = nil) async {
        do {
            let conversation = try await coach.start(reflection: reflection)
            if let draft { drafts[conversation.id] = draft }
            conversations.insert(conversation, at: 0)
            path = [conversation]
        } catch {
            loadError = error.localizedDescription
        }
    }
}
