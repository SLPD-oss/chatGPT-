import Foundation

extension FoodRecognitionService {
    // 【可靠性 03｜修正】仅按名称请求每 100 克的参考值。未匹配及服务异常交给表单处理。
    func recognizeFromAPI(foodName: String) async throws -> FoodRecognitionResponse {
        try await APIClient.shared.post(
            "/api/food/recognize",
            body: FoodRecognitionBody(food_name: foodName)
        )
    }
}

private struct FoodRecognitionBody: Encodable {
    let food_name: String
}
