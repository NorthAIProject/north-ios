import Foundation
import NorthAPI
import Observation

protocol DayServicing: Sendable {
    /// The date's numbers as they stand now, small enough to ask after every log.
    func live(_ date: String?) async throws -> DaySnapshot
    /// One local date; nil is today on the server's clock.
    func day(_ date: String?) async throws -> DayResponse
    func trends() async throws -> DayTrends
    /// What the last `days` days of training heated, for the body figure.
    func bodyMap(days: Int) async throws -> BodyMap
    /// The figure's shape, from the latest progress check.
    func bodyShape() async throws -> BodyShape
    /// Each soreness region's muscles on the figure; nil from a server that
    /// does not say.
    func sorenessFigure() async throws -> [String: [String]]?
    /// The sore regions of the last `days` days.
    func sorenessHistory(days: Int) async throws -> SorenessHistory
}

struct DayService: DayServicing {
    var api: Client = API.shared

    func live(_ date: String?) async throws -> DaySnapshot {
        try await NorthAPI.call { try await api.getDaySnapshot(query: .init(date: date)).ok.body.json }
    }

    func day(_ date: String?) async throws -> DayResponse {
        try await NorthAPI.call { try await api.getDay(query: .init(date: date)).ok.body.json }
    }

    func trends() async throws -> DayTrends {
        try await NorthAPI.call { try await api.getDayTrends().ok.body.json }
    }

    func bodyMap(days: Int) async throws -> BodyMap {
        try await NorthAPI.call { try await api.getBodyMap(query: .init(days: days)).ok.body.json }
    }

    func bodyShape() async throws -> BodyShape {
        try await NorthAPI.call { BodyShape(try await api.getBodyCurrent().ok.body.json.morph) }
    }

    func sorenessFigure() async throws -> [String: [String]]? {
        try await NorthAPI.call { try await api.getSoreness().ok.body.json.figure?.additionalProperties }
    }

    func sorenessHistory(days: Int) async throws -> SorenessHistory {
        try await NorthAPI.call { try await api.getSorenessHistory(query: .init(days: days)).ok.body.json }
    }
}

/// My Day's state: which date is on screen and what the server said about it.
@MainActor @Observable
final class DayStore {
    private(set) var day: DayResponse?
    /// The top of Today: the date as it stands now.
    private(set) var live: DaySnapshot?
    /// The Overview's trend cards. Loaded beside the day; a failure leaves
    /// the section out rather than failing the screen.
    private(set) var trends: DayTrends?
    /// The body figure's heat. Loaded beside the day like the trends; a
    /// failure keeps the last one, or leaves the figure untrained.
    private(set) var bodyMap: BodyMap?
    /// The figure's shape. A failure keeps the last one, or the figure as
    /// modelled.
    private(set) var bodyShape: BodyShape = .modelled
    /// Each soreness region's muscles on the figure. Nil until the server
    /// says, which leaves the figure showing training only.
    private(set) var sorenessMuscles: [String: [String]]?
    /// The last two weeks of reported soreness, for the strip under the figure.
    private(set) var sorenessHistory: SorenessHistory?
    private(set) var error: String?
    /// nil means today, so a store left open past midnight follows the day.
    private(set) var date: Date?

    /// The last write's failure, shown until the next one succeeds.
    private(set) var actionError: String?

    private let service: DayServicing
    let actions: DayActing
    /// Dates here are only names for days, kept in the phone's calendar.
    private let calendar = Calendar.current
    /// The account's zone, which decides what today is, as on the server.
    private let timeZone: () -> TimeZone

    init(
        service: DayServicing = DayService(), actions: DayActing = DayActions(),
        timeZone: @escaping () -> TimeZone = { .current }
    ) {
        self.service = service
        self.actions = actions
        self.timeZone = timeZone
    }

    /// Counts writes that succeeded. The day reloads itself; the screen
    /// owning the store watches this to refresh what else shows the write,
    /// such as Today's water tile.
    private(set) var writes = 0

    /// Runs one write and reloads the day, so every card reflects it.
    func perform(_ action: @Sendable (DayActing) async throws -> Void) async {
        do {
            try await action(actions)
            actionError = nil
            writes += 1
            // Whatever was asked before this write does not count it.
            shownLoad = loads
        } catch {
            actionError = error.localizedDescription
        }
        await load()
    }

    /// Water tapped in that `live` does not count yet.
    private var pendingWaterMl = 0
    private var unsentWater: [Int] = []
    private var sendingWater = false

    /// Today's water, a tap included from the moment it is made.
    var waterMl: Int { (live?.water.totalMl ?? 0) + pendingWaterMl }

    /// One glass. The tile moves at once and goes back if the server refuses.
    /// Taps are sent one after another and the day is read once they are all
    /// in, so a slow answer never takes a later tap off the tile.
    func drinkWater() async {
        guard let ml = live?.water.incrementMl else { return }
        pendingWaterMl += ml
        unsentWater.append(ml)
        guard !sendingWater else { return }
        sendingWater = true
        var wrote = false
        while !unsentWater.isEmpty {
            let next = unsentWater.removeFirst()
            do {
                try await actions.logWater(next)
                actionError = nil
                wrote = true
            } catch {
                pendingWaterMl -= next
                actionError = error.localizedDescription
            }
        }
        sendingWater = false
        if wrote {
            writes += 1
            shownLoad = loads
        }
        await load()
    }

    var isToday: Bool { live?.isToday ?? day?.isToday ?? (date == nil) }

    /// Counts loads, so a slow one cannot put old numbers over newer ones.
    private var loads = 0
    private var shownLoad = 0

    /// Whether an answer is for the day asked about; nil asks about today.
    private static func isAbout(_ asked: String?, _ date: String, _ isToday: Bool) -> Bool {
        asked.map { $0 == date } ?? isToday
    }

    func load() async {
        let asked = date
        let askedKey = asked.map(CalendarDay.string(from:))
        loads += 1
        let number = loads
        async let loadedLive = service.live(askedKey)
        async let loadedTrends = try? service.trends()
        async let loadedBodyMap = try? service.bodyMap(days: 7)
        async let loadedShape = try? service.bodyShape()
        async let loadedMuscles = try? service.sorenessFigure()
        async let loadedHistory = try? service.sorenessHistory(days: 14)
        async let loadedDay = try? service.day(askedKey)
        do {
            let fresh = try await loadedLive
            // Stepped to another date meanwhile, or a glass is on its way:
            // that load has the answer.
            if asked == date, !sendingWater, number > shownLoad {
                shownLoad = number
                live = fresh
                pendingWaterMl = 0
                error = nil
            }
        } catch {
            // Keep what is on screen if a refresh fails, but never another
            // day's numbers under this one's name.
            if asked == date, number > shownLoad, !Task.isCancelled,
               !(live.map { Self.isAbout(askedKey, $0.date, $0.isToday) } ?? false) {
                live = nil
                self.error = error.localizedDescription
            }
        }
        let freshDay = await loadedDay
        if asked == date, number >= shownLoad {
            if let freshDay {
                day = freshDay
            } else if let shown = day, !Self.isAbout(askedKey, shown.date, shown.isToday) {
                day = nil
            }
        }
        if let fresh = await loadedTrends { trends = fresh }
        if let fresh = await loadedBodyMap { bodyMap = fresh }
        if let fresh = await loadedShape { bodyShape = fresh }
        if let fresh = await loadedMuscles { sorenessMuscles = fresh }
        if let fresh = await loadedHistory { sorenessHistory = fresh }
    }

    /// The day's soreness as the figure draws it; nil when the server has not
    /// said which muscles a region covers.
    var sorenessFigure: SorenessFigure? {
        guard let day, let sorenessMuscles else { return nil }
        return SorenessFigure(entries: day.body.soreness, figure: sorenessMuscles, history: sorenessHistory)
    }

    /// The account's today, which near midnight is not always the phone's.
    var today: Date {
        var account = Calendar(identifier: .gregorian)
        account.timeZone = timeZone()
        let parts = account.dateComponents([.year, .month, .day], from: .now)
        return calendar.date(from: parts).map(calendar.startOfDay(for:)) ?? calendar.startOfDay(for: .now)
    }

    var isYesterday: Bool {
        guard let date else { return false }
        return calendar.date(byAdding: .day, value: -1, to: today) == date
    }

    /// Moves a day back or forward. Stepping onto today goes back to "today"
    /// rather than pinning the date.
    func step(_ days: Int) async {
        let base = date ?? today
        await go(to: calendar.date(byAdding: .day, value: days, to: base) ?? base)
    }

    func goToToday() async {
        date = nil
        await load()
    }

    func go(to day: Date) async {
        let day = calendar.startOfDay(for: day)
        date = day == today ? nil : day
        await load()
    }
}
