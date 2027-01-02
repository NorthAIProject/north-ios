import Foundation
import NorthAPI
import Observation

/// The Coach tab's chats: newest first, a page at a time, or those matching a
/// search.
@MainActor
@Observable
final class ChatListStore {
    private(set) var chats: [ConversationSummary] = []
    private(set) var isLoading = true
    /// Older chats exist past the ones shown.
    private(set) var hasMore = false
    var error: String?
    /// What the search field says. Tell `queryChanged()` about each edit.
    var query = ""

    private static let pageSize = 50
    private var loadedSearch = ""
    private var nextBefore: String?
    private var isPaging = false
    /// Goes up with every fresh list, so an older page cannot land in it.
    private var generation = 0
    private let coach: CoachServicing

    init(coach: CoachServicing) { self.coach = coach }

    var isSearching: Bool { !search.isEmpty }
    private var search: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    func load() async {
        generation += 1
        let asked = generation
        defer { if asked == generation { isLoading = false } }
        let asking = search
        // As many as are showing, so coming back from an older chat does not
        // cut the list short above it.
        let limit = asking == loadedSearch ? min(max(chats.count, Self.pageSize), 100) : Self.pageSize
        do {
            let page = try await coach.conversations(matching: asking, before: nil, limit: limit)
            guard asked == generation else { return }
            loadedSearch = asking
            chats = page.conversations
            nextBefore = page.nextBefore
            hasMore = nextBefore != nil
        } catch {
            // What is on screen stays; an empty screen says why.
            guard asked == generation, !Task.isCancelled, chats.isEmpty else { return }
            self.error = error.localizedDescription
        }
    }

    /// Searches once the typing pauses.
    func queryChanged() async {
        let asked = query
        try? await Task.sleep(for: .milliseconds(250))
        if asked == query { await load() }
    }

    func loadMore() async {
        guard let before = nextBefore, !isPaging else { return }
        isPaging = true
        defer { isPaging = false }
        let asked = generation
        // A failed page is asked for again the next time its row shows.
        guard let page = try? await coach.conversations(matching: search, before: before, limit: Self.pageSize), asked == generation else { return }
        let known = Set(chats.map(\.id))
        chats += page.conversations.filter { !known.contains($0.id) }
        nextBefore = page.nextBefore
        hasMore = nextBefore != nil
    }

    func start(reflection: Bool) async -> ConversationSummary? {
        do {
            return try await coach.start(reflection: reflection)
        } catch {
            self.error = error.localizedDescription
            return nil
        }
    }

    func rename(_ id: String, to title: String) async {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        do {
            let renamed = try await coach.rename(id, to: title)
            guard let index = chats.firstIndex(where: { $0.id == id }) else { return }
            // Only the title: the answer to a rename carries no preview.
            chats[index].title = renamed.title
        } catch {
            self.error = error.localizedDescription
        }
    }

    func delete(_ id: String) async {
        guard let index = chats.firstIndex(where: { $0.id == id }) else { return }
        let removed = chats.remove(at: index)
        do {
            try await coach.delete(id)
        } catch {
            chats.insert(removed, at: min(index, chats.count))
            self.error = error.localizedDescription
        }
    }

    // MARK: - By date

    struct Group: Identifiable, Equatable {
        enum Age: Hashable { case today, yesterday, week, month(Date) }
        let age: Age
        var chats: [ConversationSummary]
        var id: Age { age }

        var title: String {
            switch age {
            case .today: String(localized: "Today")
            case .yesterday: String(localized: "Yesterday")
            case .week: String(localized: "Previous 7 days")
            case .month(let start): start.formatted(.dateTime.month(.wide).year())
            }
        }
    }

    /// The chats under Today, Yesterday, the week before, then their months.
    static func groups(_ chats: [ConversationSummary], now: Date = .now, calendar: Calendar = .current) -> [Group] {
        let today = calendar.startOfDay(for: now)
        var groups: [Group] = []
        for chat in chats {
            let day = calendar.startOfDay(for: chat.updatedAt)
            let ago = calendar.dateComponents([.day], from: day, to: today).day ?? 0
            let age: Group.Age = switch ago {
            case ...0: .today
            case 1: .yesterday
            case ...7: .week
            default: .month(calendar.dateInterval(of: .month, for: day)?.start ?? day)
            }
            if groups.last?.age == age {
                groups[groups.count - 1].chats.append(chat)
            } else {
                groups.append(Group(age: age, chats: [chat]))
            }
        }
        return groups
    }
}
