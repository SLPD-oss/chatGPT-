import Foundation

struct BodyDataRepository {
    private static var storageKey: String { AccountScopedStore.scopedKey("saved_bodyData") }

    // 【可靠性 03｜修正】档案、测量时间、待提交 ID 在同一个受保护文件内原子保存。
    // 断网或服务端已提交但回包丢失时，重试沿用原测量 ID，不能把旧档案标为新测量。
    private struct Snapshot: Codable {
        let model: BodyDataModel
        let measuredAt: Date
        let pendingID: UUID?
    }

    private static func snapshot() -> Snapshot? {
        guard let data = AccountScopedStore.data(forKey: storageKey) else { return nil }
        if let saved = try? JSONDecoder().decode(Snapshot.self, from: data) { return saved }
        // 旧档案缺少测量时间。保留原值，用户重新保存后才参与跨设备时间比较。
        guard let legacy = try? JSONDecoder().decode(BodyDataModel.self, from: data) else { return nil }
        return Snapshot(model: legacy, measuredAt: .distantPast, pendingID: nil)
    }

    static func loadOptional() -> BodyDataModel? { snapshot()?.model }
    static func load() -> BodyDataModel { loadOptional() ?? BodyDataModel() }
    static var pending: Bool { snapshot()?.pendingID != nil }
    static var modified: Date? { snapshot()?.measuredAt }

    static func isBodyFatAboveThreshold(_ threshold: Double = 30) -> Bool {
        guard let body = loadOptional() else { return false }
        return body.bodyFatPercent > threshold
    }

    private static func save(_ value: Snapshot) -> Bool {
        guard let data = try? JSONEncoder().encode(value) else { return false }
        return AccountScopedStore.set(data, forKey: storageKey)
    }

    private static func refreshTargets(_ model: BodyDataModel) {
        if let targets = PhysiologyCalcTool.targets(for: model) {
            NutritionTargetsRepository.save(targets)
        } else { NutritionTargetsRepository.clear() }
    }

    static func acceptRemote(_ model: BodyDataModel, measuredAt: Date) -> Bool {
        if let current = snapshot() {
            guard current.pendingID == nil, current.measuredAt != .distantPast,
                  measuredAt > current.measuredAt else { return false }
        }
        guard save(Snapshot(model: model, measuredAt: measuredAt, pendingID: nil)) else { return false }
        refreshTargets(model)
        return true
    }

    @discardableResult
    static func saveAndSync(_ model: BodyDataModel) -> Bool {
        guard let uid = LoginUserStorage.userId, !uid.isEmpty else { return false }
        let value = Snapshot(model: model, measuredAt: Date(), pendingID: UUID())
        guard save(value) else { return false }
        refreshTargets(model)
        let session = APIClient.shared.sessionID
        Task { @MainActor in
            guard session == APIClient.shared.sessionID, uid == LoginUserStorage.userId else { return }
            await retryPending()
        }
        return true
    }

    // 【可靠性 03｜修正】发出前锁定账号和测量 ID，回包时只确认这一笔。
    @MainActor
    static func retryPending() async {
        guard let value = snapshot(), let id = value.pendingID,
              let uid = LoginUserStorage.userId, let session = APIClient.shared.sessionID else { return }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let model = value.model
        let body = BodyDataUploadRequestWithUser(
            record_id: id.uuidString, height_cm: model.heightCm,
            weight_kg: model.weightKg, age: model.age, sex: model.sex.rawValue,
            chest_cm: model.chestCm, waist_cm: model.waistCm, neck_cm: model.neckCm,
            hip_cm: model.hipCm, body_fat_percent: model.bodyFatPercent,
            activity_level: model.activityLevel.rawValue,
            recorded_at: formatter.string(from: value.measuredAt), user_id: uid
        )
        do {
            let result: BodyDataUploadResponse = try await APIClient.shared.put("/api/body", body: body)
            guard result.success, UUID(uuidString: result.record_id) == id,
                  session == APIClient.shared.sessionID, uid == LoginUserStorage.userId,
                  snapshot()?.pendingID == id else { return }
            _ = save(Snapshot(model: model, measuredAt: value.measuredAt, pendingID: nil))
        } catch {
            // 保留同一个待同步 ID，下次回到前台再试。
        }
    }
}
