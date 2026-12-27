import Foundation
// 【可靠性 03｜修正】健康记录改用按账号隔离的受保护文件。

// MARK: - WeightRecord
// 【体重追踪】单条体重记录：记录日期 + 体重数值
// 每次用户「更新体重」时追加一条，用于体重趋势线性图展示
struct WeightRecord: Identifiable, Codable {
    let id: UUID
    var date: Date       // 记录日期
    var weightKg: Double // 体重（kg）

    init(id: UUID = UUID(), date: Date = Date(), weightKg: Double) {
        self.id = id
        self.date = date
        self.weightKg = weightKg
    }
}

// 【交互 04｜修正】首页和历程共用首尾称重。按本地日期计算，补录的具体时刻不应让第七天少算一天。
struct WeeklyWeightChange {
    let days: Int
    let kgPerWeek: Double

    init?(_ records: [WeightRecord], calendar: Calendar = .current) {
        guard records.count >= 2, let first = records.first, let last = records.last,
              let span = calendar.dateComponents([.day], from: calendar.startOfDay(for: first.date),
                                                 to: calendar.startOfDay(for: last.date)).day,
              span >= 7 else { return nil }
        days = span
        kgPerWeek = (last.weightKg - first.weightKg) / Double(span) * 7
    }

    var summary: String {
        if kgPerWeek == 0 { return "覆盖 \(days) 天 · 体重持平" }
        let direction = kgPerWeek < 0 ? "下降" : "上升"
        return "覆盖 \(days) 天 · 平均每周\(direction) \(String(format: "%.2f", abs(kgPerWeek))) kg"
    }
}

// 【交互 04｜修正】无记录与原文件无法解码分别处理，失败时不覆盖历史或报告保存成功。
struct WeightHistoryStore {
    private static var storageKey: String {
        AccountScopedStore.scopedKey("weightHistory_v1")
    }

    static func read() -> [WeightRecord]? {
        guard let data = AccountScopedStore.data(forKey: storageKey) else { return [] }
        return (try? JSONDecoder().decode([WeightRecord].self, from: data))?.sorted { $0.date < $1.date }
    }

    private static func save(_ records: [WeightRecord]) -> [WeightRecord]? {
        let ordered = records.sorted { $0.date < $1.date }
        guard let data = try? JSONEncoder().encode(ordered),
              AccountScopedStore.set(data, forKey: storageKey) else { return nil }
        return ordered
    }

    static func add(weightKg: Double, at date: Date = Date()) -> [WeightRecord]? {
        guard var records = read(), (20...300).contains(weightKg) else { return nil }
        records.append(WeightRecord(date: date, weightKg: weightKg))
        return save(records)
    }

    static func delete(id: UUID) -> [WeightRecord]? {
        guard var records = read() else { return nil }
        records.removeAll { $0.id == id }
        return save(records)
    }

    static func update(id: UUID, weightKg: Double, date: Date) -> [WeightRecord]? {
        guard var records = read(), (20...300).contains(weightKg),
              let idx = records.firstIndex(where: { $0.id == id }) else { return nil }
        records[idx].weightKg = weightKg
        records[idx].date = date
        return save(records)
    }

    static func parse(_ text: String) -> Double? {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "，", with: ".").replacingOccurrences(of: ",", with: ".")
        guard let value = Double(raw), (20...300).contains(value) else { return nil }
        return value
    }
}
