import NorthAPI
import OpenAPIRuntime

protocol MealScanServicing: Sendable {
    /// Who would read the photo, to be named before one is sent.
    func provider() async throws -> ProgressAssist
    /// Reads one plate. Nothing is stored.
    func scan(_ photo: ImportFile) async throws -> MealScan
    func add(_ plate: LogEstimateRequest) async throws -> FoodLog
}

struct MealScanService: MealScanServicing {
    var api: Client = API.shared
    /// A scan waits on a model looking at the photo.
    var generationAPI: Client = API.generation

    func provider() async throws -> ProgressAssist {
        try await NorthAPI.call { try await api.getProgressAssist().ok.body.json }
    }

    func scan(_ photo: ImportFile) async throws -> MealScan {
        try await NorthAPI.call {
            try await generationAPI.scanMeal(
                body: .multipartForm([.photo(.init(payload: .init(body: HTTPBody(photo.data)), filename: photo.filename))])
            ).ok.body.json
        }
    }

    func add(_ plate: LogEstimateRequest) async throws -> FoodLog {
        try await NorthAPI.call { try await api.logMealEstimate(body: .json(plate)).created.body.json }
    }
}
