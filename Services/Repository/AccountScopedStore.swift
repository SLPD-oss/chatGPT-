import Foundation

// 【可靠性 03｜修正】只按当前账号读取健康档案。没有归属的旧版数据留在原处，
// 不再把它们自动送给这台设备上第一个登录的人。
struct AccountScopedStore {
    static let accountDataBaseKeys = [
        "weightHistory_v1", "saved_bodyData", "trainingLog_v1", "saved_mealRecords_v2",
        "saved_drugRecords", "saved_drugPendingDeletes", "nutritionTargets_v2",
        "todayCreatineGrams_v1", "sleepLatest_v1", "saved_supplementIntake_v1",
        "deficitOverride_v1", "saved_trainingPendingDeletes_v1", "saved_mealPendingDeletes_v1",
        "dailyWaterIntake_v1", "dailyKcalIntake_v1", "dailyIntake_v2", "mealSyncPending_v1",
        "drugClearPending_v1", "drugSyncPending_v1", "trainingSyncPending_v1",
    ]

    static func scopedKey(_ baseKey: String) -> String {
        "\(baseKey)_\(LoginUserStorage.userId ?? "signed_out")"
    }

    // 【可靠性 03｜修正】健康记录使用系统文件保护，排除设备备份。
    // 旧版按账号保存的偏好数据，在受保护文件成功写入后再移除。
    private static let lock = NSRecursiveLock()
    static let storageError = Notification.Name("FitQuantLocalStorageError")

    private static func location(_ key: String) -> URL? {
        guard let uid = LoginUserStorage.userId, !uid.isEmpty, key.hasSuffix("_" + uid),
              !key.contains("/"), let support = FileManager.default.urls(
                for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return support.appendingPathComponent("FitQuantRecords", isDirectory: true)
            .appendingPathComponent(key + ".json")
    }

    static func data(forKey key: String) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        guard let url = location(key) else { return nil }
        if FileManager.default.fileExists(atPath: url.path) {
            do { return try Data(contentsOf: url) }
            catch { reportError(); return Data() }
        }
        guard let old = UserDefaults.standard.data(forKey: key) else { return nil }
        set(old, forKey: key)
        return old
    }

    @discardableResult
    static func set(_ data: Data, forKey key: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let url = location(key) else { return false }
        do {
            var folder = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var flags = URLResourceValues()
            flags.isExcludedFromBackup = true
            try folder.setResourceValues(flags)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            UserDefaults.standard.removeObject(forKey: key)
            return true
        } catch { reportError(); return false }
    }

    static func removeObject(forKey key: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let url = location(key) else { return }
        if FileManager.default.fileExists(atPath: url.path) {
            do { try FileManager.default.removeItem(at: url) }
            catch { reportError() }
        }
        UserDefaults.standard.removeObject(forKey: key)
    }

    private static func reportError() {
        DispatchQueue.main.async { NotificationCenter.default.post(name: storageError, object: nil) }
    }

    static func accountDidChange() {
        // 【可靠性 03｜修正】旧睡眠缓存曾混入演示分数，禁止再次用于个人评分。
        removeObject(forKey: scopedKey("sleepLatest_v1"))
        DrugDataManager.shared.reloadForCurrentAccount()
        GlobalCreatineManager.shared.reloadForCurrentAccount()
    }

    static func removeCurrentAccountData() {
        guard let uid = LoginUserStorage.userId, !uid.isEmpty else { return }
        for base in accountDataBaseKeys { removeObject(forKey: "\(base)_\(uid)") }
    }
}
