import Foundation
import NorthAPI
import Observation

typealias NutritionToday = Components.Schemas.NutritionToday
typealias MealSlot = Components.Schemas.MealSlot
typealias FoodLogEntry = Components.Schemas.FoodLogEntry

/// Plan → Meals: today's planned meals beside what was eaten, from one answer.
@MainActor
@Observable
final class MealsStore {
    private(set) var today: NutritionToday?
    private(set) var error: String?
    /// Plan meals with a log on its way.
    private(set) var logging: Set<String> = []
    /// The entry id each unconfirmed log was sent under. A retry sends the
    /// same one, so a meal the server did get is not counted twice.
    private var entryIDs: [String: String] = [:]

    let service: NutritionServicing

    init(service: NutritionServicing = NutritionService()) { self.service = service }

    func load() async {
        do {
            today = try await service.today()
            error = nil
        } catch {
            // Replaced by a newer load, which has the answer.
            guard !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
    }

    /// Logs one of a slot's meals. True when the day changed.
    func log(_ mealID: String) async -> Bool {
        guard logging.insert(mealID).inserted else { return false }
        defer { logging.remove(mealID) }
        let entryID = entryIDs[mealID] ?? UUID().uuidString.lowercased()
        entryIDs[mealID] = entryID
        return await change {
            _ = try await self.service.logMeal(mealID, entryID: entryID)
            self.entryIDs[mealID] = nil
        }
    }

    func delete(_ entryID: String) async -> Bool {
        await change { _ = try await self.service.deleteEntry(entryID) }
    }

    private func change(_ run: () async throws -> Void) async -> Bool {
        do {
            try await run()
            await load()
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }
}
