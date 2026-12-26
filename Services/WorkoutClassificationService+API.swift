import Foundation

// 【可靠性 03｜修正】一次请求返回类型、器械、肌群与腕部风险，避免重复请求覆盖新输入。
extension WorkoutClassificationService {
    /// 从后端获取完整动作分类信息，失败时返回 nil
    func classifyFromAPI(actionName: String) async -> WorkoutClassifyResponse? {
        do {
            let req = WorkoutClassifyRequest(action_name: actionName)
            let resp: WorkoutClassifyResponse = try await APIClient.shared.post(
                "/api/workout/classify", body: req
            )
            return resp
        } catch {
            return nil
        }
    }
}
