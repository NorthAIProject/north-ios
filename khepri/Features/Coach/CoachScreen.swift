import NorthAPI
import NorthKit
import SwiftUI

/// The Coach tab: the chats, newest first, and a way to start one.
struct CoachScreen: View {
    @State private var store: ChatListStore
    @State private var path: [ConversationSummary] = []
    /// Composer text for a conversation started from a link, by its id.
    @State private var drafts: [String: String] = [:]
    @State private var renaming: ConversationSummary?
    @State private var newTitle = ""
    /// The facts the coach keeps, counted for the button that opens them.
    @State private var memories: Int?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppRouter.self) private var router
    @Environment(AIConsentCenter.self) private var aiConsent

    private let coach: CoachServicing

    init(coach: CoachServicing = CoachService()) {
        self.coach = coach
        _store = State(initialValue: ChatListStore(coach: coach))
    }

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $path) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.systemGroupedBackground))
                .anchorGuidedTour(.coach)
                .navigationTitle("Coach")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
                .navigationDestination(for: ConversationSummary.self) { summary in
                    ConversationView(summary: summary, coach: coach, draft: drafts[summary.id] ?? "") { reflection in
                        Task { await start(reflection: reflection) }
                    }
                }
                .refreshable { await load() }
                .alert("Coach unavailable", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(store.error ?? "")
                }
                .alert("Rename chat", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { chat in
                    TextField("Name", text: $newTitle)
                    Button("Cancel", role: .cancel) {}
                    Button("Save") { Task { await store.rename(chat.id, to: newTitle) } }
                }
        }
        .sheet(item: $router.coachContext, onDismiss: { Task { await countMemories() } }) { CoachContextSheet(page: $0) }
        .task { await load() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await load() } }
        }
        // Back from a thread: its name, its last line, and whether anything
        // was said in it at all.
        .onChange(of: path) { _, now in
            if now.isEmpty { Task { await store.load() } }
        }
        .onChange(of: router.coachDraft, initial: true) { _, draft in
            guard let draft else { return }
            router.coachDraft = nil
            Task { await start(reflection: false, draft: draft) }
        }
        .onChange(of: router.coachConversation, initial: true) { _, conversation in
            guard let conversation else { return }
            router.coachConversation = nil
            path = [conversation]
        }
        // The tab bar keeps this list alive, and the quick coach starts chats
        // from outside it.
        .onChange(of: router.selectedTab) { _, tab in
            if tab == .coach { Task { await load() } }
        }
    }

    @ViewBuilder private var content: some View {
        if aiConsent.choice == .declined {
            AIOffView()
        } else if store.isLoading && store.chats.isEmpty && !store.isSearching {
            ProgressView()
        } else if store.chats.isEmpty && !store.isSearching {
            empty
        } else {
            list
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button { router.coachContext = .memories } label: {
                HStack(spacing: 4) {
                    Image(systemName: "brain")
                    if let memories, memories > 0 {
                        Text(memories, format: .number).font(.subheadline.monospacedDigit())
                    }
                }
            }
            .accessibilityLabel("What the coach knows")
            .accessibilityValue(memories.map { String(localized: "\($0) memories") } ?? "")
            .accessibilityIdentifier("coach-context")
        }
        ToolbarItem(placement: .principal) {
            CoachTitle(title: String(localized: "Coach"), activity: store.isLoading && store.chats.isEmpty ? .catchingUp : .ready)
        }
        ToolbarItem(placement: .primaryAction) {
            NewChatButton(identifier: "new-conversation") { reflection in Task { await start(reflection: reflection) } }
        }
    }

    private var list: some View {
        List {
            ForEach(ChatListStore.groups(store.chats)) { group in
                Section {
                    ForEach(group.chats, id: \.id) { row($0, in: group.age) }
                } header: {
                    Text(verbatim: group.title)
                }
            }
            if store.hasMore {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .task(id: store.chats.count) { await store.loadMore() }
            }
        }
        .searchable(text: $store.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search chats")
        .overlay {
            if store.chats.isEmpty, store.isSearching, !store.isLoading { ContentUnavailableView.search(text: store.query) }
        }
        .onChange(of: store.query) { Task { await store.queryChanged() } }
    }

    private func row(_ chat: ConversationSummary, in age: ChatListStore.Group.Age) -> some View {
        NavigationLink(value: chat) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: chat.title).lineLimit(1)
                    Spacer(minLength: 8)
                    when(chat, age)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let preview = chat.preview, !preview.isEmpty {
                    Text(verbatim: preview)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .swipeActions {
            Button("Delete", role: .destructive) { Task { await store.delete(chat.id) } }
            renameButton(chat)
        }
        .contextMenu {
            renameButton(chat)
            Button("Delete", systemImage: "trash", role: .destructive) { Task { await store.delete(chat.id) } }
        }
    }

    private func renameButton(_ chat: ConversationSummary) -> some View {
        Button("Rename", systemImage: "pencil") {
            newTitle = chat.title
            renaming = chat
        }
    }

    /// The time for a recent chat, whose section names the day; the date for
    /// an older one.
    private func when(_ chat: ConversationSummary, _ age: ChatListStore.Group.Age) -> Text {
        switch age {
        case .today, .yesterday: Text(chat.updatedAt, format: .dateTime.hour().minute())
        case .week: Text(chat.updatedAt, format: .dateTime.weekday(.wide))
        case .month: Text(chat.updatedAt, format: .dateTime.day().month())
        }
    }

    private var empty: some View {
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
        async let chats: Void = store.load()
        async let count: Void = countMemories()
        _ = await (chats, count)
    }

    private func countMemories() async {
        if let list = try? await MemoriesService().memories() { memories = list.approved.count }
    }

    private func start(reflection: Bool, draft: String? = nil) async {
        guard let conversation = await store.start(reflection: reflection) else { return }
        if let draft { drafts[conversation.id] = draft }
        path = [conversation]
    }
}
