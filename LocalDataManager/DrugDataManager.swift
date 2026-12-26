
import Foundation
// 【可靠性 03｜修正】健康记录改用按账号隔离的受保护文件。
import Combine

// 【可靠性 03｜修正】首次登录不写入演示用药。切换账号先清空内存与队列。
final class DrugDataManager: ObservableObject {
    static let shared = DrugDataManager()
    private init() { reloadForCurrentAccount() }

    private var clearKey: String { AccountScopedStore.scopedKey("drugClearPending_v1") }
    private var dirtyKey: String { AccountScopedStore.scopedKey("drugSyncPending_v1") }
    private var activeSession: String?
    private(set) var revision = UUID()
    var needsSync: Bool {
        UserDefaults.standard.bool(forKey: dirtyKey) || clearAllPending || !pendingDeletes.isEmpty
    }

    // MARK: - Published

    @Published var records: [DrugRecordModel] = []
    /// 【删除同步修复】墓碑：本地已删除、待同步到后端删除的记录（同步成功后清空）
    @Published var pendingDeletes: [DrugRecordModel] = []
    /// 【删除同步修复】一键删除所有药物标志：置位后下次同步向后端传 clear_all_drugs=true，
    /// 后端无条件清空该用户全部用药记录（墓碑按 id 删除对历史膨胀数据可能失效，需要显式清空兜底）
    private(set) var clearAllPending = false
    /// 最近一次云端同步失败信息（供 UI 提示，nil 表示无失败）
    @Published var lastSyncError: String?

    // MARK: - Computed

    /// 是否存在活跃的 B 类药品记录
    var hasActiveTypeBDrug: Bool {
        records.contains { record in
            record.category == .typeB && record.status == .viewing
        }
    }

    // MARK: - CRUD
    // 【删除同步修复】删除改为墓碑式：本地移除 + 移入 pendingDeletes 并落盘，
    // 待 syncToBackend() 成功后清空墓碑；同步失败时墓碑保留，下次同步重试删除。

    func add(_ record: DrugRecordModel) {
        records.append(record)
        saveToStorage()
    }

    func addRecord(_ record: DrugRecordModel) {
        records.append(record)
        saveToStorage()
    }

    func update(_ record: DrugRecordModel) {
        guard let index = records.firstIndex(where: { $0.id == record.id }) else { return }
        records[index] = record
        saveToStorage()
    }

    func updateRecord(_ record: DrugRecordModel) {
        guard let index = records.firstIndex(where: { $0.id == record.id }) else { return }
        records[index] = record
        saveToStorage()
    }

    func delete(_ record: DrugRecordModel) {
        records.removeAll { $0.id == record.id }
        pendingDeletes.append(record)
        saveToStorage()
        savePendingDeletes()
    }

    func deleteRecord(_ record: DrugRecordModel) {
        records.removeAll { $0.id == record.id }
        pendingDeletes.append(record)
        saveToStorage()
        savePendingDeletes()
    }

    func delete(at indexSet: IndexSet) {
        let targets = indexSet.map { records[$0] }
        for index in indexSet.reversed() { records.remove(at: index) }
        pendingDeletes.append(contentsOf: targets)
        saveToStorage()
        savePendingDeletes()
    }

    // 【本次更新】一键删除全部用药记录（本地清空 + 全部移入墓碑 + 落盘，供「删除所有药物」按钮调用）
    // 【删除同步修复】置位 clearAllPending，同步时向后端传 clear_all_drugs=true 强制清空云端
    func clearAll() {
        pendingDeletes.append(contentsOf: records)
        records.removeAll()
        clearAllPending = true
        UserDefaults.standard.set(true, forKey: clearKey)
        saveToStorage()
        savePendingDeletes()
    }

    func records(for status: DrugStatus?) -> [DrugRecordModel] {
        guard let status else { return records }
        return records.filter { $0.status == status }
    }

    // MARK: - 批量同步到后端

    // 【可靠性 03｜修正】同一会话只发一个批次。同步期间新增的编辑由下一批接手。
    @MainActor
    func syncToBackend() async {
        guard let uid = LoginUserStorage.userId, !uid.isEmpty,
              let session = APIClient.shared.sessionID, activeSession != session else { return }
        activeSession = session
        defer { if activeSession == session { activeSession = nil } }
        repeat {
            let snapshot = revision
            do {
                let response = try await sendBatch(uid: uid)
                guard uid == LoginUserStorage.userId, session == APIClient.shared.sessionID else { return }
                let obsolete = response.obsoleteIDs("drug")
                if !obsolete.isEmpty {
                    records.removeAll { obsolete.contains($0.id) }
                    saveToStorage(changed: false)
                }
                guard snapshot == revision else { continue }
                let confirmed = response.deletedIDs("drug")
                pendingDeletes.removeAll { confirmed.contains($0.id) }
                savePendingDeletes()
                if response.cleared_drugs {
                    clearAllPending = false
                    UserDefaults.standard.removeObject(forKey: clearKey)
                }
                guard pendingDeletes.isEmpty, !clearAllPending else {
                    lastSyncError = "仍有未确认的删除。"
                    return
                }
                UserDefaults.standard.removeObject(forKey: dirtyKey)
                lastSyncError = nil
            } catch {
                guard uid == LoginUserStorage.userId, session == APIClient.shared.sessionID else { return }
                lastSyncError = "重新打开用药页可重试。"
                return
            }
        } while needsSync
    }

    @MainActor
    private func sendBatch(uid: String) async throws -> SyncBatchResponse {
        let records = self.records
        let pending = self.pendingDeletes
        let shouldClearAll = self.clearAllPending
        let syncRecords = records.map { r -> DrugSyncRecord in
            DrugSyncRecord(
                record_id: r.id.uuidString,
                recorded_at: ISO8601DateFormatter().string(from: r.createdAt),
                drug_name: r.drugName,
                category: r.category.rawValue,
                status: r.status.rawValue,
                dosage: r.dosage,
                unit: r.unit,
                frequency: r.frequency,
                notes: r.notes
            )
        }
        let deletedRecords = pending.map { r -> DeletedDrugSyncRecord in
            DeletedDrugSyncRecord(
                record_id: r.id.uuidString,
                drug_name: r.drugName,
                recorded_at: ISO8601DateFormatter().string(from: r.createdAt)
            )
        }
        let body = SyncBatchRequest(
            sync_mode: "full",
            user_id: uid,
            body_data: [],
            meal_records: [],
            training_records: [],
            drug_records: syncRecords,
            deleted_drug_records: deletedRecords,
            deleted_meal_records: [],
            deleted_training_records: [],
            clear_all_drugs: shouldClearAll,
            supplement_records: [],
            sleep_records: []
        )
        return try await APIClient.shared.post("/api/sync/batch", body: body)
    }

    // MARK: - 持久化（UserDefaults）

    private static var storageKey: String {
        AccountScopedStore.scopedKey("saved_drugRecords")
    }
    private static var pendingDeletesKey: String {
        AccountScopedStore.scopedKey("saved_drugPendingDeletes")
    }
    func reloadForCurrentAccount() {
        records = []
        pendingDeletes = []
        clearAllPending = false
        lastSyncError = nil
        revision = UUID()
        guard let uid = LoginUserStorage.userId, !uid.isEmpty else { return }
        clearAllPending = UserDefaults.standard.bool(forKey: clearKey)
        loadFromStorage()
        loadPendingDeletes()
    }

    /// 从本地持久化读取用药记录
    private func loadFromStorage() {
        guard let data = AccountScopedStore.data(forKey: Self.storageKey),
              let saved = try? JSONDecoder().decode([DrugRecordModel].self, from: data) else {
            return
        }
        records = saved
    }

    /// 将当前用药记录持久化到本地
    func saveToStorage(changed: Bool = true) {
        if changed {
            revision = UUID()
            UserDefaults.standard.set(true, forKey: dirtyKey)
        }
        if let data = try? JSONEncoder().encode(records) {
            AccountScopedStore.set(data, forKey: Self.storageKey)
        }
    }

    /// 从本地持久化读取待删除墓碑记录
    private func loadPendingDeletes() {
        guard let data = AccountScopedStore.data(forKey: Self.pendingDeletesKey),
              let saved = try? JSONDecoder().decode([DrugRecordModel].self, from: data) else {
            return
        }
        pendingDeletes = saved
    }

    /// 将待删除墓碑记录持久化到本地（同步失败时保留，App 重启后继续重试删除）
    private func savePendingDeletes() {
        if let data = try? JSONEncoder().encode(pendingDeletes) {
            AccountScopedStore.set(data, forKey: Self.pendingDeletesKey)
        }
    }
}
