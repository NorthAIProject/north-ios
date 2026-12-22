import Foundation
import NorthAPI

typealias PlanImportDrafts = Components.Schemas.PlanImportDrafts
typealias WorkoutImportDraft = Components.Schemas.WorkoutImportDraft
typealias WorkoutImportDay = Components.Schemas.WorkoutImportDay
typealias WorkoutImportExercise = Components.Schemas.WorkoutImportExercise
typealias MealImportDraft = Components.Schemas.MealImportDraft
typealias MealImportDay = Components.Schemas.MealImportDay
typealias MealImportMeal = Components.Schemas.MealImportMeal
typealias MealImportOption = Components.Schemas.MealImportOption
typealias MealImportFood = Components.Schemas.MealImportFood
typealias ImportMacros = Components.Schemas.ImportMacros
typealias MealPlanIntake = Components.Schemas.MealPlanIntake
typealias MealPlanIntakeState = Components.Schemas.MealPlanIntakeState

/// Reading a plan out of a file, and saving it once the person has checked it.
///
/// The server reads; this only carries bytes and drafts. Nothing is stored
/// until `commitWorkout`, so dropping a draft is all cancelling takes.
protocol PlanImportServicing: Sendable {
    /// The server picks the reader from the filename's extension and checks
    /// the bytes agree, so the name matters.
    ///
    /// The server finds whichever plans the file holds; `expecting` is the kind
    /// it tries first. A meal plan comes measured against the macro target.
    func parse(filename: String, data: Data, expecting: PlanKind) async throws -> PlanImportDrafts
    /// Saves the reviewed draft as a new plan and returns its id.
    func commitWorkout(_ draft: WorkoutImportDraft) async throws -> String

    /// Recomputes an edited draft: ingredients, grams, each day's target and
    /// overage. Writes nothing.
    func previewMeal(_ draft: MealImportDraft) async throws -> MealImportDraft
    /// Saves the reviewed draft as a new plan, or reports the days over their
    /// target exactly as any other meal plan change would.
    func commitMeal(_ draft: MealImportDraft, confirm: Bool) async throws -> PlanWrite<String>

    /// The answers last given for building a meal plan, and whether there is
    /// a macro target to build one to.
    func mealIntake() async throws -> MealPlanIntakeState
    /// Has the coach draft a meal plan from the answers. Returns a draft in
    /// the same shape as an imported one, reviewed and saved the same way.
    func generateMeal(_ intake: MealPlanIntake) async throws -> MealImportDraft
}
