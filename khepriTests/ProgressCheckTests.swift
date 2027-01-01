import Foundation
import NorthAPI
import Testing
import UIKit
@testable import khepri

struct LiveCompositionTests {
    private struct Vector: Decodable {
        struct Want: Decodable {
            var bmi, waistToHeight, tapePct: Double?
            var unavailable: String?
            var bodyFat: Range?
        }
        struct Range: Decodable { var low, high: Double; var source: String }

        var name: String
        var weightKg, heightCm, waistCm, waistNarrowCm, hipsCm, neckCm: Double?
        var equationProfile: String?
        var want: Want
    }

    private final class Marker {}

    /// The phone's arithmetic gives the server's answers: this is the
    /// server's own file of cases.
    @Test func matchesTheServersVectors() throws {
        let url = try #require(Bundle(for: Marker.self).url(forResource: "composition_vectors", withExtension: "json"))
        let vectors = try JSONDecoder().decode([Vector].self, from: Data(contentsOf: url))
        #expect(vectors.count > 5)
        for vector in vectors {
            let equation = vector.equationProfile.flatMap(TapeEquation.init)
            let got = LiveComposition(.init(
                weightKg: vector.weightKg, heightCm: vector.heightCm, equation: equation,
                waistCm: vector.waistCm, waistNarrowCm: vector.waistNarrowCm, hipsCm: vector.hipsCm,
                neckCm: vector.neckCm, adult: vector.want.unavailable == nil
            ))
            #expect(rounded(got.bmi, 1) == vector.want.bmi, "\(vector.name)")
            #expect(rounded(got.waistToHeight, 2) == vector.want.waistToHeight, "\(vector.name)")
            #expect(rounded(got.tapePercent, 1) == vector.want.tapePct, "\(vector.name)")
            if let want = vector.want.bodyFat, want.source == "tape", let tape = got.tapePercent {
                let range = LiveComposition.tapeRange(tape, equation: equation)
                #expect(range.lowerBound.rounded() == want.low && range.upperBound.rounded() == want.high, "\(vector.name)")
            }
        }
    }

    @Test func weightKeepsTheLeanMass() {
        let weight = LiveComposition.weight(leanKg: 76...80, atPercent: 20)
        #expect(weight.lowerBound == 95 && weight.upperBound == 100)
    }

    private func rounded(_ value: Double?, _ places: Int) -> Double? {
        value.map { ($0 * pow(10, Double(places))).rounded() / pow(10, Double(places)) }
    }
}

struct ProgressCheckDraftTests {
    /// Either decimal mark reads, as on the web; blank is not measured.
    @Test func readsBothDecimalMarksAndFlagsWhatIsNotANumber() {
        var draft = ProgressCheckDraft()
        draft.values = [.waist: "82,5", .hips: " 98.4 ", .chest: "", .arm: "abc"]
        #expect(draft.number(.waist) == 82.5)
        #expect(draft.number(.hips) == 98.4)
        #expect(draft.number(.chest) == nil)
        #expect(ProgressCheckDraft.number("1e2") == nil && ProgressCheckDraft.number("80,") == 80)
        #expect(Array(draft.problems.keys) == [.arm])
        #expect(draft.hasMeasurement)
        #expect(!ProgressCheckDraft().hasMeasurement)
    }

    /// The bounds named are ones the server takes, and one step past them is
    /// refused, in either unit.
    @Test(arguments: ["metric", "imperial"]) func refusesWhatTheServerWould(units: String) {
        for field in ProgressCheckDraft.Field.allCases {
            var draft = ProgressCheckDraft()
            draft.units = .init(units)
            draft.equation = .female
            let bounds = draft.shownBounds(field)
            for (value, sound) in [
                (bounds.lowerBound, true), (bounds.upperBound, true), (bounds.lowerBound - 2, false), (bounds.upperBound + 2, false)
            ] {
                draft.values = [field: "\(value)"]
                #expect((draft.problem(field) == nil) == sound, "\(field) \(value) \(units)")
            }
        }
    }

    @Test func inputIsMetricAndNeverClaimsAPhotoFilledAnythingIn() throws {
        var draft = ProgressCheckDraft()
        draft.units = .init("imperial")
        draft.equation = .male
        draft.measuredOn = try #require(CalendarDay.date(from: "2026-10-12"))
        draft.values = [.weight: "213.8", .waist: "35", .neck: "15.6"]
        let input = draft.input(withPhotos: false)
        #expect(input.measuredOn == "2026-10-12")
        #expect(input.weightKg == 97)
        #expect(input.waistCm == 88.9)
        #expect(input.neckCm == 39.6)
        #expect(input.heightCm == nil, "the height on file is the server's to fill in")
        #expect(input.equationProfile == "male")
        #expect(input.estimatedFields == [])
        #expect(input.poseState == nil, "a pose belongs to photos")
        #expect(draft.input(withPhotos: true).poseState == "relaxed")
        #expect(draft.input(today: draft.measuredOn, withPhotos: false).measuredOn == nil, "the account's today is the server's to say")
    }

    /// A number typed for one equation and hidden by another is not sent.
    @Test func hiddenFieldsAreNotSent() {
        var draft = ProgressCheckDraft()
        draft.equation = .female
        draft.values = [.waistNarrow: "70", .neck: "33", .waist: "76"]
        #expect(draft.input(withPhotos: false).waistNarrowCm == 70)
        draft.equation = .skip
        #expect(draft.input(withPhotos: false).waistNarrowCm == nil)
        #expect(draft.input(withPhotos: false).neckCm == nil)
        #expect(draft.input(withPhotos: false).waistCm == 76)
    }

    /// The model that reads the photos never learns what the tape said.
    @Test func theReaderIsToldNoTapeNumbers() throws {
        var draft = ProgressCheckDraft()
        draft.equation = .male
        draft.values = [.waist: "89", .neck: "39.5", .hips: "101"]
        let setup = draft.setup(ProgressPerson(ageGate: nil, weightKg: 97, heightCm: 182, sex: "male"))
        let sent = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(setup)) as? [String: Any])
        #expect(Set(sent.keys) == ["heightCm", "weightKg", "equationProfile", "poseState"])
    }

    @Test func noTapeEstimateWithoutABirthDate() {
        var draft = ProgressCheckDraft()
        draft.equation = .male
        draft.values = [.waist: "89", .neck: "39.5"]
        var person = ProgressPerson(ageGate: "birth_date", weightKg: 97, heightCm: 182)
        #expect(draft.live(person).tapePercent == nil && draft.live(person).bmi != nil)
        person.ageGate = nil
        #expect(draft.live(person).tapePercent != nil)
    }
}

struct FaceBoxTests {
    @Test func staysOnThePhotoHoweverItIsMovedOrSized() {
        for size in [CGSize(width: 600, height: 800), .init(width: 1600, height: 900), .init(width: 300, height: 3000)] {
            var box = FaceBox.usual(for: size)
            #expect(isInside(box))
            for change in [(-2.0, -2.0), (2, 2), (0.1, -0.3)] {
                box = box.moved(x: change.0, y: change.1)
                #expect(isInside(box))
            }
            for factor in [100, 0.001, 1.15] {
                box = box.scaled(by: factor)
                #expect(isInside(box) && box.width > 0.01)
            }
        }
    }

    @Test func aFoundFaceIsCoveredWithRoomForHairAndBeard() {
        let face = CGRect(x: 0.4, y: 0.2, width: 0.2, height: 0.15)
        let box = FaceBox.around(face)
        let covered = CGRect(x: box.x, y: box.y, width: box.width, height: box.height)
        #expect(covered.contains(face) && covered.height > face.height * 1.5)
        #expect(isInside(FaceBox.around(CGRect(x: 0, y: 0, width: 0.3, height: 0.3))))
    }

    /// The box is in the bytes that are sent, and a hidden face is not.
    @Test func theFaceIsPaintedOverInTheSentPhoto() async throws {
        let photo = CheckPhoto(
            image: solid(.orange, CGSize(width: 1200, height: 1600)),
            box: FaceBox(x: 0.4, y: 0.1, width: 0.2, height: 0.2), foundFace: true
        )
        let hidden = try #require(await photo.jpeg(hidingFace: true, longestSide: CheckPhoto.readSide))
        let image = try #require(UIImage(data: hidden))
        #expect(image.size == CGSize(width: 768, height: 1024))
        #expect(try red(image, x: 0.5, y: 0.2) < 120)
        #expect(try red(image, x: 0.5, y: 0.6) > 200)
        let shown = try #require(await photo.jpeg(hidingFace: false, longestSide: CheckPhoto.readSide))
        #expect(try red(#require(UIImage(data: shown)), x: 0.5, y: 0.2) > 200)
    }

    private func isInside(_ box: FaceBox) -> Bool {
        box.x >= 0 && box.y >= 0 && box.x + box.width <= 1.0001 && box.y + box.height <= 1.0001
    }

    private func red(_ image: UIImage, x: Double, y: Double) throws -> Int {
        let source = try #require(image.cgImage)
        let pixel = try #require(source.cropping(to: CGRect(
            x: Double(source.width) * x, y: Double(source.height) * y, width: 1, height: 1
        )))
        var bytes = [UInt8](repeating: 0, count: 4)
        let context = try #require(CGContext(
            data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return Int(bytes[0])
    }
}

struct ProgressTrendTests {
    private let metric = TrainingStatsUnits("metric")

    /// A new method breaks the line, so it is never read as a change in the
    /// body.
    @Test func theLineBreaksWhereTheMethodChanges() {
        let checks = [
            check("d", on: "2026-10-22", fat: (18, 21, "photo"), model: "two"),
            check("c", on: "2026-10-15", fat: (18, 21, "photo"), model: "one"),
            check("b", on: "2026-10-08", fat: (14, 21, "tape")),
            check("a", on: "2026-10-01", fat: (15, 22, "tape"))
        ]
        let trend = ProgressTrend(checks, metric: .fat, pose: .relaxed, units: metric)
        #expect(trend.points.map(\.id) == ["a", "b", "c", "d"])
        #expect(trend.points.map(\.stretch) == [0, 0, 1, 2])
        #expect(trend.breaks.count == 2)
    }

    @Test func flexedChecksHaveTheirOwnTrend() {
        var flexed = check("b", on: "2026-10-08", waist: 84, fat: (14, 18, "photo"))
        flexed.poseState = "flexed"
        let checks = [flexed, check("a", on: "2026-10-01", waist: 86, fat: (18, 21, "photo"))]
        #expect(ProgressTrend(checks, metric: .fat, pose: .relaxed, units: metric).points.map(\.id) == ["a"])
        #expect(ProgressTrend(checks, metric: .fat, pose: .flexed, units: metric).points.map(\.id) == ["b"])
        #expect(ProgressTrend(checks, metric: .waist, pose: .relaxed, units: metric).points.count == 2)
    }

    @Test func aCarriedWeightIsNoPoint() {
        let checks = [check("b", on: "2026-10-08", weight: 80, carried: true), check("a", on: "2026-10-01", weight: 81)]
        #expect(ProgressTrend(checks, metric: .weight, pose: .relaxed, units: metric).points.map(\.low) == [81])
    }
}

struct ProgressCheckHistoryTests {
    /// Each number against the check before; no change shows nothing, and a
    /// carried weight is neither a change nor a base for one.
    @Test func chipsCompareWithTheCheckBefore() {
        let older = check("a", on: "2026-10-01", weight: 81, carried: true, waist: 86, hips: 99)
        let newer = check("b", on: "2026-10-08", weight: 80.2, waist: 84.9, hips: 99)
        let chips = newer.chips(since: older)
        #expect(chips.map(\.field) == [.weight, .waist, .hips])
        #expect(chips[0].delta == nil, "the earlier weight was carried")
        #expect(chips[1].delta == -1.1)
        #expect(chips[2].delta == nil, "no change is not shown")

        let carried = check("c", on: "2026-10-15", weight: 80.2, carried: true)
        #expect(carried.chips(since: newer) == [ProgressChip(field: .weight, value: 80.2, delta: nil, carried: true)])
    }

    /// Each pose's newest photo, from whichever check has one.
    @Test func lastPhotosTakeTheNewestPerPose() {
        let list = ProgressChecks(
            checks: [
                check("new", on: "2026-10-08", photos: [.init(pose: "front", url: "https://x/new-front", mediaId: "new-front")]),
                check("old", on: "2026-10-01", photos: [
                    .init(pose: "front", url: "https://x/old-front", mediaId: "old-front"), .init(pose: "side", url: "https://x/old-side", mediaId: "old-side")
                ])
            ],
            schedule: .init(due: false),
            canCompare: true
        )
        #expect(list.lastPhotos[.front]?.url == "https://x/new-front")
        #expect(list.lastPhotos[.side]?.url == "https://x/old-side")
        #expect(list.lastPhotos[.back] == nil)
    }

    /// A half rounds up, as the server rounds the range.
    @Test func rangesAreWholePoints() {
        #expect(ProgressCheckText.percentRange(14.5, 20.5) == "15–21%")
        #expect(ProgressCheckText.fatConfidence("something new") == nil)
        #expect(!ProgressCheckText.rejection("something new").isEmpty)
    }
}

@MainActor
struct ProgressPhotoLockTests {
    private func defaults() throws -> UserDefaults {
        let defaults = try #require(UserDefaults(suiteName: "lock-\(UUID().uuidString)"))
        return defaults
    }

    @Test func isOnFromTheStartAndOpensOnlyWithProof() async throws {
        var passes = false
        let lock = ProgressPhotoLock(defaults: try defaults(), hasPasscode: { true }, authenticate: { _ in passes })
        #expect(lock.isOn && !lock.showsPhotos)
        await lock.open()
        #expect(!lock.showsPhotos)
        passes = true
        await lock.open()
        #expect(lock.showsPhotos)
        lock.close()
        #expect(!lock.showsPhotos)
    }

    @Test func turningItOffTakesTheSameProofAndIsRemembered() async throws {
        let store = try defaults()
        var passes = false
        let lock = ProgressPhotoLock(defaults: store, hasPasscode: { true }, authenticate: { _ in passes })
        await lock.set(on: false)
        #expect(lock.isOn)
        passes = true
        await lock.set(on: false)
        #expect(!lock.isOn && lock.showsPhotos)
        #expect(!ProgressPhotoLock(defaults: store, hasPasscode: { true }, authenticate: { _ in false }).isOn)
    }

    @Test func closesWhenTheAppGoesToTheBackground() async throws {
        let lock = ProgressPhotoLock(defaults: try defaults(), hasPasscode: { true }, authenticate: { _ in true })
        await lock.open()
        #expect(lock.showsPhotos)
        NotificationCenter.default.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        #expect(!lock.showsPhotos)
    }

    /// Without a passcode there is nothing to ask for; the photos must not be
    /// lost behind a lock that cannot open.
    @Test func withoutAPasscodeThePhotosStayReachable() throws {
        let lock = ProgressPhotoLock(defaults: try defaults(), hasPasscode: { false }, authenticate: { _ in false })
        #expect(lock.showsPhotos && !lock.isGuarding && !lock.isAvailable)
    }
}

@MainActor
struct NewCheckModelTests {
    private func model(
        _ service: FakeProgressService, draft: (inout ProgressCheckDraft) -> Void = { _ in }
    ) async -> NewCheckModel {
        let store = ProgressCheckStore(service: service)
        await store.load()
        let model = NewCheckModel(store: store)
        draft(&model.draft)
        return model
    }

    private func photo() -> CheckPhoto {
        let image = solid(.orange, CGSize(width: 300, height: 400))
        return CheckPhoto(image: image, box: .usual(for: image.size), foundFace: false)
    }

    @Test func startsOnTheEquationForTheSexOnFile() async {
        let model = await model(FakeProgressService())
        #expect(model.draft.equation == .male && model.reader == "Anthropic")
    }

    @Test func droppedPhotosAreReadButNeverSaved() async throws {
        let service = FakeProgressService()
        let model = await model(service)
        model.setPhoto(photo(), for: .front)
        model.setPhoto(photo(), for: .back)
        #expect(await model.save(.estimate) != nil)
        #expect(await service.read == [[.front, .back]])
        let saved = try #require(await service.saved.first)
        #expect(saved.input.photoEstimateId == "estimate-1" && saved.input.poseState == "relaxed")
        #expect(saved.poses.isEmpty)
    }

    @Test func keptPhotosAreSavedWhenAsked() async throws {
        let service = FakeProgressService()
        let model = await model(service)
        model.setPhoto(photo(), for: .front)
        model.keepsPhotos = true
        _ = await model.save(.estimate)
        #expect(await service.saved.first?.poses == [.front])
    }

    /// The same photos and numbers are not read twice; a moved box is
    /// another photo.
    @Test func aFailedSaveDoesNotPayForTheReadingTwice() async {
        let service = FakeProgressService()
        await service.failSaves(2)
        let model = await model(service)
        model.setPhoto(photo(), for: .front)
        #expect(await model.save(.estimate) == nil)
        #expect(model.message != nil && !model.isBusy)
        #expect(await model.save(.estimate) == nil)
        #expect(await service.read.count == 1)
        model.setBox(FaceBox(x: 0, y: 0, width: 0.2, height: 0.2), for: .front)
        #expect(await model.save(.estimate) != nil)
        #expect(await service.read.count == 2)
    }

    /// A tap while the sheet is closing must not save the check again.
    @Test func aSavedCheckIsNotSavedTwice() async {
        let service = FakeProgressService()
        let model = await model(service) { $0.values = [.waist: "89"] }
        #expect(await model.save(.numbers) != nil)
        #expect(await model.save(.numbers) == nil)
        #expect(await service.saved.count == 1)
    }

    /// The photo that is read has to be the one that is kept, so nothing is
    /// sent while another is on its way.
    @Test func nothingIsReadWhileAPhotoIsOnItsWay() async {
        let service = FakeProgressService()
        let model = await model(service)
        model.setPhoto(photo(), for: .front)
        model.preparing = [.front]
        #expect(await model.save(.estimate) == nil)
        #expect(await service.read.isEmpty)
    }

    @Test func refusedPhotosSaveNothing() async {
        let service = FakeProgressService()
        await service.refusePhotos()
        let model = await model(service) { $0.values = [.waist: "89"] }
        model.setPhoto(photo(), for: .front)
        #expect(await model.save(.estimate) == nil)
        #expect(model.rejection?.rejectionReasons == ["too_dark"])
        #expect(await service.saved.isEmpty)
        // The way on without photos sends no pose and no estimate.
        #expect(await model.save(.numbers) != nil)
        let saved = await service.saved.first
        #expect(saved?.input.poseState == nil && saved?.input.photoEstimateId == nil && saved?.poses.isEmpty == true)
    }

    @Test func photosAreNotReadForAnotherDay() async {
        let service = FakeProgressService()
        let model = await model(service) { $0.measuredOn = .now.addingTimeInterval(-3 * 86400) }
        model.setPhoto(photo(), for: .front)
        #expect(await model.save(.estimate) == nil)
        #expect(model.dateError != nil)
        #expect(await service.read.isEmpty)
    }

    @Test func aWrongNumberIsNeverSent() async {
        let service = FakeProgressService()
        let model = await model(service) { $0.values = [.waist: "5"] }
        #expect(await model.save(.numbers) == nil)
        #expect(model.fieldErrors[.waist] != nil)
        #expect(await service.saved.isEmpty)
    }

    @Test func theServersRefusalLandsOnItsField() async {
        let service = FakeProgressService()
        await service.refuseSaves(["neck_cm": "Too small."])
        let model = await model(service) { $0.values = [.waist: "89"] }
        #expect(await model.save(.numbers) == nil)
        #expect(model.fieldErrors[.neck] == "Too small." && model.message == nil)
    }
}

@MainActor
struct ProgressCheckStoreTests {
    /// Pounds must never be taken for kilograms because a request failed.
    @Test func aCheckWaitsForTheUnits() async {
        let service = FakeProgressService()
        await service.failUnits()
        let store = ProgressCheckStore(service: service)
        #expect(!store.isReady)
        await store.load()
        #expect(!store.isReady && store.error != nil && store.checks.count == 2)
    }

    @Test func aSavedCheckTakesItsPlaceByDate() async {
        let store = ProgressCheckStore(service: FakeProgressService())
        await store.load()
        store.insert(check("old", on: "2026-09-01"))
        store.insert(check("new", on: "2026-10-09"))
        #expect(store.checks.map(\.id) == ["new", "b", "a", "old"])
    }

    @Test func olderIsTheNextCheckBack() async {
        let store = ProgressCheckStore(service: FakeProgressService())
        await store.load()
        #expect(store.checks.map(\.id) == ["b", "a"])
        #expect(store.older(than: store.checks[0])?.id == "a")
        #expect(store.older(than: store.checks[1]) == nil)
    }

    @Test func aFailedComparisonSaysWhyAndKeepsTheList() async {
        let service = FakeProgressService()
        await service.failCompare()
        let store = ProgressCheckStore(service: service)
        await store.load()
        await store.compare()
        #expect(store.compareError != nil)
        #expect(!store.comparing)
        #expect(store.checks.count == 2)
    }
}

private actor FakeProgressService: ProgressCheckServicing {
    struct Saved {
        let input: ProgressCheckInput
        let poses: Set<ProgressPose>
    }

    private(set) var saved: [Saved] = []
    private(set) var read: [Set<ProgressPose>] = []
    private var compareFails = false
    private var unitsFail = false
    private var refusesPhotos = false
    private var savesToFail = 0
    private var refusal: [String: String] = [:]

    func failCompare() { compareFails = true }
    func failUnits() { unitsFail = true }
    func refusePhotos() { refusesPhotos = true }
    func failSaves(_ count: Int) { savesToFail = count }
    func refuseSaves(_ fields: [String: String]) { refusal = fields }

    func checks() async throws -> ProgressChecks {
        ProgressChecks(
            checks: [check("b", on: "2026-10-08", waist: 85), check("a", on: "2026-10-01", waist: 86)],
            schedule: .init(cadence: "weekly", nextDueOn: "2026-10-15", due: false),
            canCompare: false
        )
    }

    func assist() async throws -> ProgressAssist {
        ProgressAssist(available: true, providerLabel: "Anthropic", ownProvider: false, bodyFat: true)
    }

    func person() async throws -> ProgressPerson {
        ProgressPerson(ageGate: nil, weightKg: 97, heightCm: 182, sex: "male")
    }

    func units() async throws -> TrainingStatsUnits {
        if unitsFail { throw APIError.server("Something went wrong.") }
        return await TrainingStatsUnits("metric")
    }

    func save(_ input: ProgressCheckInput, photos: ProgressPhotos) async throws -> ProgressCheck {
        if savesToFail > 0 {
            savesToFail -= 1
            throw APIError.server("Something went wrong.")
        }
        guard refusal.isEmpty else { throw APIError.fieldValidation(message: "Check the numbers.", fields: refusal) }
        saved.append(Saved(input: input, poses: Set(photos.keys)))
        return check("c", on: input.measuredOn ?? "2026-10-15")
    }

    func bodyFat(_ setup: BodyFatSetup, photos: ProgressPhotos) async throws -> BodyFatResult {
        read.append(Set(photos.keys))
        guard !refusesPhotos else {
            return BodyFatResult(
                status: "rejected", rejectionReasons: ["too_dark"], retakeTips: ["Face a window."],
                providerLabel: "Anthropic", ownProvider: false
            )
        }
        return BodyFatResult(
            status: "usable",
            estimate: .init(
                id: "estimate-\(read.count)", low: 18, high: 21, quality: "usable", lighting: "neutral",
                photoCount: photos.count, visualCues: [], uncertaintyFactors: [], providerLabel: "Anthropic"
            ),
            rejectionReasons: [], retakeTips: [], providerLabel: "Anthropic", ownProvider: false
        )
    }

    func compare() async throws -> ProgressComparison {
        if compareFails { throw APIError.server("The photos couldn't be compared right now. Try again later.") }
        throw APIError.invalidResponse
    }

    func delete(_ id: String) async throws -> ProgressChecks { try await checks() }
    func deletePhotos() async throws -> ProgressChecks { try await checks() }

    func setCadence(_ cadence: String) async throws -> ProgressSchedule {
        ProgressSchedule(cadence: cadence.isEmpty ? nil : cadence, due: false)
    }

    func scans() async throws -> [BodyScan] { [] }
    func addScan(on day: String, method: String, percent: Double) async throws -> [BodyScan] { [] }
    func deleteScan(_ id: String) async throws -> [BodyScan] { [] }
}

nonisolated private func solid(_ color: UIColor, _ size: CGSize) -> UIImage {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    return UIGraphicsImageRenderer(size: size, format: format).image { context in
        color.setFill()
        context.fill(CGRect(origin: .zero, size: size))
    }
}

nonisolated private func check(
    _ id: String,
    on day: String,
    weight: Double? = nil,
    carried: Bool = false,
    waist: Double? = nil,
    hips: Double? = nil,
    fat: (low: Double, high: Double, source: String)? = nil,
    model: String? = nil,
    photos: [Components.Schemas.ProgressPhoto] = []
) -> ProgressCheck {
    ProgressCheck(
        id: id, measuredOn: day, weightKg: weight, weightCarried: carried, waistCm: waist, hipsCm: hips,
        source: "manual", complete: false, photos: photos, createdAt: .now,
        composition: fat.map {
            .init(bodyFat: .init(low: $0.low, high: $0.high, source: $0.source, confidence: "low"))
        },
        photoEstimate: model.map {
            .init(
                id: id, low: 18, high: 21, quality: "usable", lighting: "neutral", photoCount: 1,
                visualCues: [], uncertaintyFactors: [], providerLabel: "Anthropic", model: $0
            )
        }
    )
}
