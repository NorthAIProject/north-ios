import Foundation
import NorthAPI
import Observation

/// The progress-check screens' state: the checks so far, the reminder, the
/// comparison, the scans, and who would read the photos.
@MainActor
@Observable
final class ProgressCheckStore {
    private(set) var list: ProgressChecks?
    /// nil until loaded; a failure leaves the numbers and kept photos only.
    private(set) var assist: ProgressAssist?
    private(set) var person = ProgressPerson()
    private(set) var units = TrainingStatsUnits("metric")
    private(set) var scans: [BodyScan] = []
    private(set) var error: String?
    private(set) var comparing = false
    private(set) var compareError: String?
    private(set) var scanError: String?

    let service: ProgressCheckServicing

    init(service: ProgressCheckServicing = ProgressCheckService()) {
        self.service = service
    }

    var checks: [ProgressCheck] { list?.checks ?? [] }
    var schedule: ProgressSchedule? { list?.schedule }

    /// The provider that would read the photos for a body fat range, or nil
    /// when nobody may: then photos can only be kept.
    var reader: String? { assist?.bodyFat == true ? assist?.providerLabel : nil }

    func load() async {
        async let loadedAssist = try? service.assist()
        async let loadedPerson = try? service.person()
        async let loadedUnits = try? service.units()
        async let loadedScans = try? service.scans()
        do {
            list = try await service.checks()
            error = nil
        } catch {
            if list == nil { self.error = error.localizedDescription }
        }
        if let fresh = await loadedAssist { assist = fresh }
        if let fresh = await loadedPerson { person = fresh }
        if let fresh = await loadedUnits { units = fresh }
        if let fresh = await loadedScans { scans = fresh }
    }

    /// Brings a saved check into the list, even when the list itself can't be
    /// loaded just then.
    func include(_ check: ProgressCheck) async {
        await load()
        if self.check(check.id) == nil { list?.checks.insert(check, at: 0) }
    }

    func compare() async {
        comparing = true
        defer { comparing = false }
        do {
            _ = try await service.compare()
            compareError = nil
            await load()
        } catch {
            compareError = error.localizedDescription
        }
    }

    func delete(_ check: ProgressCheck) async {
        await change { try await service.delete(check.id) }
    }

    func deletePhotos() async {
        await change { try await service.deletePhotos() }
    }

    private func change(_ work: () async throws -> ProgressChecks) async {
        do {
            list = try await work()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    func setCadence(_ cadence: String) async {
        do {
            let schedule = try await service.setCadence(cadence)
            list?.schedule = schedule
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// True when the scan was added.
    func addScan(on day: Date, method: String, percent: Double) async -> Bool {
        await changeScans {
            try await service.addScan(on: CalendarDay.string(from: day), method: method, percent: percent)
        }
    }

    func deleteScan(_ scan: BodyScan) async {
        _ = await changeScans { try await service.deleteScan(scan.id) }
    }

    private func changeScans(_ work: () async throws -> [BodyScan]) async -> Bool {
        do {
            scans = try await work()
            scanError = nil
            return true
        } catch {
            scanError = error.localizedDescription
            return false
        }
    }

    func check(_ id: String) -> ProgressCheck? { checks.first { $0.id == id } }

    /// The check before this one in time, for the changes beside its numbers.
    func older(than check: ProgressCheck) -> ProgressCheck? {
        guard let index = checks.firstIndex(where: { $0.id == check.id }), index + 1 < checks.count else { return nil }
        return checks[index + 1]
    }
}
