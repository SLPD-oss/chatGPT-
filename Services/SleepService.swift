import Foundation

// 【可靠性 03｜修正】按设备本地的公历醒来日判断时效，旧记录只供回看。
// 界面只采信新接口确认的完整测量和个人基线，不把缺失值换成 0。
extension SleepItemResponse {
    static func localDay(_ date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    var missingMeasurements: [String] {
        var missing = [String]()
        if core_sleep_hours == nil || deep_sleep_hours == nil || rem_sleep_hours == nil {
            missing.append("完整睡眠分期")
        }
        if awake_hours == nil { missing.append("清醒时长") }
        if (resting_heart_rate ?? 0) <= 0 { missing.append("静息心率") }
        if (avg_hrv ?? 0) <= 0 { missing.append("HRV") }
        return missing
    }

    var assessmentUnavailableReason: String? {
        if source == "demo" { return nil }
        guard sleep_date == Self.localDay() else {
            return "最近一条记录的醒来日为 \(sleep_date)。仅供回顾，不用于今天的评估。"
        }
        if !missingMeasurements.isEmpty {
            return "缺少" + missingMeasurements.joined(separator: "、") + "，暂不评分。"
        }
        guard baseline_nights >= 3 else {
            return "此前 7 天有 \(baseline_nights) 晚同来源的完整记录。至少需要 3 晚才能计算个人基线。"
        }
        guard let score = recovery_score, (0...100).contains(score),
              ["good", "mild", "severe"].contains(recovery_status) else {
            return "测量数据暂时无法用于评估。"
        }
        return nil
    }
}

final class SleepService {
    static let shared = SleepService()
    private init() {}

    // 【可靠性 03｜修正】不读写可能混入演示记录的旧缓存，保留空响应与失败之间的区别。
    func fetchLatest(userId: String) async throws -> SleepItemResponse? {
        guard !userId.isEmpty, userId == LoginUserStorage.userId,
              let session = APIClient.shared.sessionID else { throw APIError.unauthorized }
        let today = SleepItemResponse.localDay()
        let response: SleepLatestResponse = try await APIClient.shared.get(
            "/api/sleep/latest?user_id=\(userId)&through_date=\(today)"
        )
        try Task.checkCancellation()
        guard userId == LoginUserStorage.userId, session == APIClient.shared.sessionID else {
            throw APIError.unauthorized
        }
        guard let record = response.record else { return nil }
        guard ["manual", "healthkit"].contains(record.source),
              record.algorithm_version == "sleep-v2",
              ISO8601DateFormatter().date(from: record.recorded_at) != nil else {
            throw APIError.decodeFailed
        }
        return record
    }

    // 【可靠性 03｜修正】上传必须向调用方传递写入失败或版本冲突。
    func upload(_ record: SleepRecordUploadRequest) async throws {
        guard record.user_id == LoginUserStorage.userId, let session = APIClient.shared.sessionID else {
            throw APIError.unauthorized
        }
        let _: SleepRecordUploadResponse = try await APIClient.shared.post("/api/sleep/records", body: record)
        guard record.user_id == LoginUserStorage.userId, session == APIClient.shared.sessionID else {
            throw APIError.unauthorized
        }
    }
}
