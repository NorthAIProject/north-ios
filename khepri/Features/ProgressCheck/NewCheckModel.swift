import Foundation
import NorthAPI
import Observation

/// One new check from the first number to the save, including the reading of
/// its photos.
@MainActor
@Observable
final class NewCheckModel {
    enum Saving {
        /// The numbers alone.
        case numbers
        /// The numbers and the photos to keep.
        case photos
        /// Has the photos read first, and keeps them only if asked to.
        case estimate
    }

    enum Phase { case editing, reading, saving }

    var draft: ProgressCheckDraft
    /// Photos can't change while they are being sent, so the one that is read
    /// is the one that is kept.
    private(set) var photos: [ProgressPose: CheckPhoto] = [:]
    /// The poses whose photo is still being fetched or prepared.
    var preparing: Set<ProgressPose> = []
    var hidesFace = true
    var keepsPhotos = false

    private(set) var phase = Phase.editing
    private(set) var fieldErrors: [ProgressCheckDraft.Field: String] = [:]
    private(set) var dateError: String?
    private(set) var message: String?
    private(set) var rejection: BodyFatResult?

    let person: ProgressPerson
    /// Who would read the photos, or nil when they can only be kept.
    let reader: String?
    let readerIsOwn: Bool

    private let service: ProgressCheckServicing
    private let today: () -> Date
    /// The reading in hand, and what it was of: a save that failed does not
    /// pay for the same photos twice.
    private var reading: (key: ReadingKey, id: String)?

    private struct ReadingKey: Equatable {
        let setup: BodyFatSetup
        let hidesFace: Bool
        let photos: [ProgressPose: CheckPhoto]
    }

    init(store: ProgressCheckStore, today: @escaping () -> Date = { .now }) {
        service = store.service
        person = store.person
        reader = store.reader
        readerIsOwn = store.assist?.ownProvider == true
        self.today = today
        var draft = ProgressCheckDraft()
        draft.measuredOn = today()
        draft.units = store.units
        // Last time's equation, or the one for the sex on file.
        draft.equation = store.checks.lazy.compactMap { $0.equationProfile.flatMap(TapeEquation.init) }.first
            ?? store.person.equation
        self.draft = draft
    }

    var isBusy: Bool { phase != .editing }
    /// Body fat can be read from the front or the side, not the back alone.
    var canRead: Bool { photos[.front] != nil || photos[.side] != nil }
    var hasContent: Bool { !photos.isEmpty || draft.values.values.contains { !$0.isEmpty } }

    func setPhoto(_ photo: CheckPhoto?, for pose: ProgressPose) {
        guard !isBusy else { return }
        photos[pose] = photo
        // Other photos, so what was said about the last ones no longer holds.
        rejection = nil
        message = nil
    }

    func setBox(_ box: FaceBox, for pose: ProgressPose) {
        guard !isBusy else { return }
        photos[pose]?.box = box
    }

    func retake() {
        photos = [:]
        rejection = nil
        reading = nil
    }

    /// A field's problem stays until it is edited.
    func edited(_ field: ProgressCheckDraft.Field) { fieldErrors[field] = nil }

    /// Checks the numbers before the photos step.
    func numbersAreSound() -> Bool {
        fieldErrors = draft.problems
        dateError = nil
        message = nil
        return fieldErrors.isEmpty
    }

    /// The saved check, or nil when something has to be put right first. Once
    /// saved, the model stays busy: a second tap must not save it twice.
    func save(_ what: Saving) async -> ProgressCheck? {
        guard !isBusy, what == .numbers || preparing.isEmpty, numbersAreSound() else { return nil }
        if what == .numbers || (photos.isEmpty && what == .photos), !draft.hasMeasurement {
            message = String(localized: "Enter at least one number, or add a photo.")
            return nil
        }
        // A reading belongs to the day it was made, so it is not paid for
        // when the check is for another. The server takes yesterday too, for
        // a check begun just before midnight.
        let calendar = Calendar.current
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today()) ?? today()
        if what == .estimate, calendar.startOfDay(for: draft.measuredOn) < calendar.startOfDay(for: yesterday) {
            dateError = String(localized: "Photos can only be estimated for today. Use today's date, or save the numbers only.")
            return nil
        }
        rejection = nil
        do {
            if what == .estimate {
                phase = .reading
                guard try await readPhotos() else {
                    phase = .editing
                    return nil
                }
            }
            phase = .saving
            let kept = what == .photos || (what == .estimate && keepsPhotos)
            let input = draft.input(
                today: today(), withPhotos: what != .numbers && !photos.isEmpty,
                estimateID: what == .estimate ? reading?.id : nil
            )
            return try await service.save(input, photos: kept ? try await files(longestSide: CheckPhoto.keepSide) : [:])
        } catch {
            explain(error)
            phase = .editing
            return nil
        }
    }

    /// Reads the photos, unless the reading in hand is still of these photos
    /// and numbers. False when they were refused.
    private func readPhotos() async throws -> Bool {
        let key = ReadingKey(setup: draft.setup(person), hidesFace: hidesFace, photos: photos)
        if reading?.key == key { return true }
        reading = nil
        let result = try await service.bodyFat(key.setup, photos: try await files(longestSide: CheckPhoto.readSide))
        guard let estimate = result.estimate else {
            rejection = result
            return false
        }
        reading = (key, estimate.id)
        return true
    }

    private func files(longestSide: CGFloat) async throws -> ProgressPhotos {
        var out: ProgressPhotos = [:]
        for (pose, photo) in photos {
            guard let data = await photo.jpeg(hidingFace: hidesFace, longestSide: longestSide) else {
                throw APIError.server(String(localized: "That photo couldn't be read."))
            }
            out[pose] = data
        }
        return out
    }

    private func explain(_ error: any Error) {
        guard case .fieldValidation(let text, let fields) = APIError(error), !fields.isEmpty else {
            message = error.localizedDescription
            return
        }
        if fields["photo_estimate_id"] != nil { reading = nil }
        for field in ProgressCheckDraft.Field.allCases { fieldErrors[field] = fields[field.serverKey] }
        dateError = fields["measured_on"]
        let placed = Set(ProgressCheckDraft.Field.allCases.map(\.serverKey) + ["measured_on"])
        let rest = fields.filter { !placed.contains($0.key) }.sorted { $0.key < $1.key }.map(\.value)
        message = rest.isEmpty ? (fieldErrors.isEmpty && dateError == nil ? text : nil) : rest.joined(separator: "\n")
    }
}
