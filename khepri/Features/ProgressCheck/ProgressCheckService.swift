import Foundation
import NorthAPI
import OpenAPIRuntime

typealias ProgressCheck = Components.Schemas.ProgressCheck
typealias ProgressChecks = Components.Schemas.ProgressChecks
typealias ProgressCheckInput = Components.Schemas.ProgressCheckInput
typealias ProgressComparison = Components.Schemas.ProgressComparison
typealias ProgressAssist = Components.Schemas.ProgressAssist
typealias ProgressSchedule = Components.Schemas.ProgressSchedule
typealias BodyComposition = Components.Schemas.BodyComposition
typealias BodyFatSetup = Components.Schemas.BodyFatSetup
typealias BodyFatResult = Components.Schemas.BodyFatResult
typealias BodyScan = Components.Schemas.BodyScan

/// The three photos a check can carry, in the order the form shows them.
/// Front and side make a complete check; back is optional.
enum ProgressPose: String, CaseIterable, Identifiable, Sendable {
    case front, side, back
    var id: Self { self }

    var isRequired: Bool { self != .back }

    var title: String {
        switch self {
        case .front: String(localized: "Front")
        case .side: String(localized: "Side")
        // Its own key: "Back" alone is the way back in every other language.
        case .back: String(localized: "Back (pose)", defaultValue: "Back")
        }
    }
}

/// The photos of a check, as JPEGs ready to send.
typealias ProgressPhotos = [ProgressPose: Data]

protocol ProgressCheckServicing: Sendable {
    func checks() async throws -> ProgressChecks
    func assist() async throws -> ProgressAssist
    /// The measurements on file. Nothing recorded also means no birth date.
    func person() async throws -> ProgressPerson
    func units() async throws -> TrainingStatsUnits
    func save(_ input: ProgressCheckInput, photos: ProgressPhotos) async throws -> ProgressCheck
    /// Reads a body fat range off the photos, which the server does not store.
    func bodyFat(_ setup: BodyFatSetup, photos: ProgressPhotos) async throws -> BodyFatResult
    /// Compares the first and latest checks with photos, replacing the last
    /// comparison.
    func compare() async throws -> ProgressComparison
    func delete(_ id: String) async throws -> ProgressChecks
    /// Deletes every kept photo and what was written about them. Numbers stay.
    func deletePhotos() async throws -> ProgressChecks
    /// weekly, biweekly or monthly; empty turns the reminder off.
    func setCadence(_ cadence: String) async throws -> ProgressSchedule
    func scans() async throws -> [BodyScan]
    func addScan(on day: String, method: String, percent: Double) async throws -> [BodyScan]
    func deleteScan(_ id: String) async throws -> [BodyScan]
}

struct ProgressCheckService: ProgressCheckServicing {
    var api: Client = API.shared
    /// Estimates and comparisons wait on a model reading photos.
    var generationAPI: Client = API.generation

    /// As many as the server gives, so trends reach back a year of weeks.
    func checks() async throws -> ProgressChecks {
        try await NorthAPI.call { try await api.listProgressChecks(query: .init(limit: 52)).ok.body.json }
    }

    func assist() async throws -> ProgressAssist {
        try await NorthAPI.call { try await api.getProgressAssist().ok.body.json }
    }

    func person() async throws -> ProgressPerson {
        let calculator = try await NorthAPI.call { try await api.getCalculator().ok.body.json }
        guard let known = calculator.biometrics else { return ProgressPerson() }
        return ProgressPerson(
            ageGate: known.ageYears < 18 ? "under_18" : nil,
            weightKg: known.weightKg, heightCm: known.heightCm, sex: known.sex
        )
    }

    func units() async throws -> TrainingStatsUnits {
        let preferences = try await NorthAPI.call { try await api.getPreferences().ok.body.json }
        return TrainingStatsUnits(preferences.unitsSystem == .imperial ? "imperial" : "metric")
    }

    func save(_ input: ProgressCheckInput, photos: ProgressPhotos) async throws -> ProgressCheck {
        typealias Part = Operations.CreateProgressCheck.Input.Body.MultipartFormPayload
        let json = try JSONEncoder().encode(input)
        let check: Part = .check(.init(payload: .init(body: HTTPBody(json))))
        let form: [Part] = [check] + photoParts(photos) { pose, body, name in
            switch pose {
            case .front: .front(.init(payload: .init(body: body), filename: name))
            case .side: .side(.init(payload: .init(body: body), filename: name))
            case .back: .back(.init(payload: .init(body: body), filename: name))
            }
        }
        return try await BackgroundActivity.run("Progress check") {
            try await NorthAPI.call {
                try await api.createProgressCheck(body: .multipartForm(.init(form))).created.body.json.check
            }
        }
    }

    func bodyFat(_ setup: BodyFatSetup, photos: ProgressPhotos) async throws -> BodyFatResult {
        typealias Part = Operations.EstimateBodyFat.Input.Body.MultipartFormPayload
        let known: Part = .setup(.init(payload: .init(body: setup)))
        let form: [Part] = [known] + photoParts(photos) { pose, body, name in
            switch pose {
            case .front: .front(.init(payload: .init(body: body), filename: name))
            case .side: .side(.init(payload: .init(body: body), filename: name))
            case .back: .back(.init(payload: .init(body: body), filename: name))
            }
        }
        return try await NorthAPI.call {
            try await generationAPI.estimateBodyFat(body: .multipartForm(.init(form))).ok.body.json
        }
    }

    func compare() async throws -> ProgressComparison {
        try await NorthAPI.call { try await generationAPI.compareProgressChecks().ok.body.json }
    }

    func delete(_ id: String) async throws -> ProgressChecks {
        try await NorthAPI.call { try await api.deleteProgressCheck(path: .init(checkID: id)).ok.body.json }
    }

    func deletePhotos() async throws -> ProgressChecks {
        try await NorthAPI.call { try await api.deleteProgressPhotos().ok.body.json }
    }

    func setCadence(_ cadence: String) async throws -> ProgressSchedule {
        try await NorthAPI.call { try await api.setProgressSchedule(body: .json(.init(cadence: cadence))).ok.body.json }
    }

    func scans() async throws -> [BodyScan] {
        try await NorthAPI.call { try await api.listBodyScans().ok.body.json.scans }
    }

    func addScan(on day: String, method: String, percent: Double) async throws -> [BodyScan] {
        try await NorthAPI.call {
            try await api.addBodyScan(
                body: .json(.init(scannedOn: day, method: method, bodyFatPct: percent))
            ).created.body.json.scans
        }
    }

    func deleteScan(_ id: String) async throws -> [BodyScan] {
        try await NorthAPI.call { try await api.deleteBodyScan(path: .init(scanID: id)).ok.body.json.scans }
    }

    /// One part per photo, in pose order; each operation names its own part
    /// types, so the caller makes the part.
    private func photoParts<Part>(
        _ photos: ProgressPhotos, _ make: (ProgressPose, HTTPBody, String) -> Part
    ) -> [Part] {
        ProgressPose.allCases.compactMap { pose in
            photos[pose].map { make(pose, HTTPBody($0), "\(pose.rawValue).jpg") }
        }
    }
}
