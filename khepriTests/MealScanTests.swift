import Foundation
@testable import khepri
import NorthAPI
import Testing

struct MealScanTests {
    private let plate = MealEstimate(
        name: "Salmon bowl",
        items: [
            .init(name: "Salmon", grams: 140, calories: 287, proteinG: 29, carbG: 0, fatG: 19),
            .init(name: "Rice, cooked", grams: 180.4, calories: 228.5, proteinG: 5, carbG: 51, fatG: 0.5),
            .init(name: "Oil", grams: 0.4, calories: 3.6, proteinG: 0, carbG: 0, fatG: 0.4)
        ],
        totals: .init(calories: 519.1, proteinG: 34, fatG: 19.9, carbG: 51),
        confidence: "medium"
    )

    @Test func anUntouchedPlateGoesBackAsItCame() throws {
        let draft = MealScanDraft(plate)
        let request = try #require(draft.request)
        #expect(request.items == plate.items)
        #expect(abs(draft.totals.calories - plate.totals.calories) < 0.01)
    }

    @Test func aNewWeightScalesThatFoodAlone() throws {
        var draft = MealScanDraft(plate)
        draft.lines[0].gramsText = "70"
        let items = try #require(draft.request).items
        #expect(items[0].grams == 70 && items[0].proteinG == 14.5 && items[0].fatG == 9.5 && items[0].calories == 143.5)
        #expect(items[1] == plate.items[1])
        #expect(abs(draft.totals.calories - (143.5 + 228.5 + 3.6)) < 0.01)
    }

    /// Scaled from what was read, not from the last weight typed, so typing
    /// "200" by way of "2" and "20" loses nothing.
    @Test func typingAWeightDigitByDigitDoesNotDrift() throws {
        var draft = MealScanDraft(plate)
        for text in ["", "2", "28", "280"] { draft.lines[0].gramsText = text }
        #expect(try #require(draft.request).items[0].proteinG == 58)
    }

    @Test(arguments: ["", "0", "2001", "abc"])
    func aPlateWithNoUsableWeightCannotBeAdded(text: String) {
        var draft = MealScanDraft(plate)
        draft.lines[1].gramsText = text
        #expect(draft.request == nil)
    }

    @Test func foodsCanBeTakenOffUntilNoneIsLeft() throws {
        var draft = MealScanDraft(plate)
        draft.lines.remove(at: 2)
        #expect(try #require(draft.request).items.map(\.name) == ["Salmon", "Rice, cooked"])
        draft.lines.removeAll()
        #expect(draft.request == nil)
    }

    /// The server drops a second plate with an id it has, so a retry must send
    /// the first one's and a new scan must not.
    @Test func aRetryKeepsItsIDAndANewScanDoesNot() {
        var draft = MealScanDraft(plate)
        let first = draft.request?.id
        draft.lines[0].gramsText = "150"
        #expect(first != nil && draft.request?.id == first)
        #expect(MealScanDraft(plate).id != draft.id)
    }

    @Test func lowConfidenceIsCalledARoughEstimate() {
        #expect(MealEstimateText.provenance("low") != MealEstimateText.provenance("medium"))
        #expect(MealEstimateText.provenance("medium").contains(ProgressCheckText.confidence("medium")))
    }
}
