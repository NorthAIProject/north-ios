import Foundation
import NorthAPI
import Testing
@testable import khepri

@MainActor
struct ChatListTests {
    private func chat(_ id: String, _ title: String = "Chat", at date: Date = .now) -> ConversationSummary {
        ConversationSummary(id: id, title: title, kind: .chat, ended: false, updatedAt: date, preview: "Said \(id)")
    }

    private func store(_ chats: [ConversationSummary]) -> (ChatListStore, FakeCoach) {
        let coach = FakeCoach()
        coach.chats = chats
        return (ChatListStore(coach: coach), coach)
    }

    @Test func olderPagesFollowWithoutRepeats() async {
        let (list, _) = store((1...5).map { chat("\($0)") })
        await list.load()
        #expect(list.chats.map(\.id) == ["1", "2"])
        #expect(list.hasMore)
        await list.loadMore()
        await list.loadMore()
        #expect(list.chats.map(\.id) == ["1", "2", "3", "4", "5"])
        #expect(!list.hasMore)
        await list.loadMore()
        #expect(list.chats.count == 5)
    }

    /// Coming back from an old chat reloads the list; it must not shrink.
    @Test func aReloadKeepsTheOlderPagesShowing() async {
        let (list, coach) = store((1...80).map { chat("\($0)") })
        coach.pageSize = nil
        await list.load()
        #expect(list.chats.count == 50)
        await list.loadMore()
        #expect(list.chats.count == 80)
        await list.load()
        #expect(list.chats.count == 80)
    }

    @Test func aSearchReplacesTheListAndClearingItBringsItBack() async {
        let (list, _) = store([chat("1", "Shoulder pain"), chat("2", "Dinner")])
        list.query = " Shoulder "
        #expect(list.isSearching)
        await list.load()
        #expect(list.chats.map(\.id) == ["1"])
        list.query = ""
        await list.load()
        #expect(list.chats.count == 2)
    }

    @Test func aRenameKeepsTheLastLineAndIgnoresABlankName() async {
        let (list, _) = store([chat("1")])
        await list.load()
        await list.rename("1", to: "  ")
        #expect(list.chats[0].title == "Chat")
        await list.rename("1", to: " Knee plan ")
        #expect(list.chats[0].title == "Knee plan")
        #expect(list.chats[0].preview == "Said 1")
    }

    @Test func aFailedDeletePutsTheChatBack() async {
        let (list, coach) = store([chat("1"), chat("2")])
        await list.load()
        coach.deleteError = APIError.invalidResponse
        await list.delete("1")
        #expect(list.chats.map(\.id) == ["1", "2"])
        #expect(list.error != nil)
        coach.deleteError = nil
        await list.delete("1")
        #expect(list.chats.map(\.id) == ["2"])
    }

    @Test func chatsAreGroupedByHowLongAgoTheyWere() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Lisbon"))
        func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour)))
        }
        let groups = ChatListStore.groups([
            chat("a", at: try at(2027, 1, 1, 0)), chat("b", at: try at(2026, 12, 31, 23)),
            chat("c", at: try at(2026, 12, 30, 8)), chat("d", at: try at(2026, 12, 25, 8)),
            chat("e", at: try at(2026, 12, 24, 8)), chat("f", at: try at(2026, 11, 2, 8)),
        ], now: try at(2027, 1, 1, 9), calendar: calendar)
        #expect(groups.map { $0.chats.map(\.id) } == [["a"], ["b"], ["c", "d"], ["e"], ["f"]])
        #expect(groups.map(\.age) == [.today, .yesterday, .week, .month(try at(2026, 12, 1, 0)), .month(try at(2026, 11, 1, 0))])
    }
}
