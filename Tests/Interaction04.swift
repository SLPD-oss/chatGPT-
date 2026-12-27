// 【交互 04｜验证】独立编译的回归检查。用内存模拟存储失败，绝不接触应用账号或真实文件。
import Foundation

enum AccountScopedStore {
    static var values = [String: Data]()
    static var failWrites = false
    static func scopedKey(_ base: String) -> String { base }
    static func data(forKey key: String) -> Data? { values[key] }
    @discardableResult
    static func set(_ data: Data, forKey key: String) -> Bool {
        guard !failWrites else { return false }
        values[key] = data
        return true
    }
}

@main
enum Interaction04 {
    static func main() {
        names()
        meals()
        training()
        history()
        print("交互 04 通过名称、分餐、训练存储和体重趋势检查")
    }

    static func names() {
        for field in ["食物名称", "动作名称"] {
            precondition(EntryName(" \n　", field: field).error?.contains(field) == true)
            precondition(EntryName(" 自定义\n", field: field).value == "自定义")
            precondition(EntryName(String(repeating: "字", count: 100), field: field).error == nil)
            precondition(EntryName(String(repeating: "字", count: 101), field: field).error != nil)
        }
    }

    static func meals() {
        var d = MealDrafts()
        precondition(d.summaryIssue != nil && d.current.foodName.error != nil)
        d.current.name = " 鸡胸肉 "
        d.current.protein = 30
        d.current.fat = 5
        d.current.servingAmount = 125
        d.current.servingUnit = "g"
        d.current.source = "name_example"
        let chicken = d.current
        d.select(.lunch)
        precondition(d.current == MealDraft() && d.moveSource == .breakfast)
        d.movePrevious()
        precondition(d.current == chicken && d.totals.protein == 30 && d.summaryIssue == nil)
        d.select(.breakfast)
        precondition(d.current == MealDraft())
        d.current.name = "燕麦"
        d.current.carbs = 20
        d.movePrevious()
        precondition(d.current.name == "燕麦" && d.totals.protein == 30 && d.totals.carbs == 20)
        d.select(.lunch)
        precondition(d.current.foodName.value == "鸡胸肉" && d.moveSource == nil)
        d.current.sugar = 1
        precondition(d.current.nutrientIssue?.field == "添加糖")
        d.select(.dinner)
        precondition(d.summaryIssue?.contains("午餐") == true)
        d.select(.lunch)
        d.clearCurrent()
        precondition(d.totals.protein == 0 && d.totals.carbs == 20)
        for invalid in [-1.0, .infinity, .nan, 1_000_001] {
            d.current.water = invalid
            precondition(d.current.nutrientIssue?.field == "饮水量")
        }
        d.clearAll()
        precondition(d.totals == MealDraft() && d.moveSource == nil && d.summaryIssue != nil)
        d.select(.supplement)
        precondition(d.selected == .lunch)
    }

    static func training() {
        let first = TrainingRecordModel(exerciseName: "深蹲", sets: 4, reps: 10, durationMinutes: 8)
        let second = TrainingRecordModel(exerciseName: "慢跑", trainingType: .cardio, durationMinutes: 25)
        precondition(TrainingRecordRepository.saveAll([first]))
        AccountScopedStore.failWrites = true
        precondition(!TrainingRecordRepository.saveAll([second, first]))
        precondition(TrainingRecordRepository.loadAll().map(\.id) == [first.id])
        AccountScopedStore.failWrites = false
        precondition(TrainingRecordRepository.saveAll([second, first]))
        precondition(TrainingRecordRepository.loadAll().map(\.id) == [second.id, first.id])
        AccountScopedStore.values["trainingLog_v1"] = Data([0xff])
        precondition(!TrainingRecordRepository.saveAll([first]))
        precondition(AccountScopedStore.values["trainingLog_v1"] == Data([0xff]))
    }

    static func history() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        func time(_ day: Int, _ hour: Int) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour))!
        }
        precondition(WeightHistoryStore.parse(" 80，6 ") == 80.6)
        precondition(WeightHistoryStore.parse("19.9") == nil && WeightHistoryStore.parse("301") == nil)
        precondition(WeightHistoryStore.read()?.isEmpty == true)
        let one = WeightHistoryStore.add(weightKg: 80.6, at: time(15, 8))!
        precondition(WeeklyWeightChange(one, calendar: calendar) == nil)
        let two = WeightHistoryStore.add(weightKg: 81.3, at: time(9, 20))!
        precondition(WeeklyWeightChange(two, calendar: calendar) == nil)
        let seven = WeightHistoryStore.update(id: two[0].id, weightKg: 81.3, date: time(8, 20))!
        precondition(WeeklyWeightChange(seven, calendar: calendar)?.days == 7)
        let all = WeightHistoryStore.add(weightKg: 82, at: time(1, 22))!
        let rate = WeeklyWeightChange(all, calendar: calendar)!
        precondition(rate.days == 14 && abs(rate.kgPerWeek + 0.7) < 0.000001)
        AccountScopedStore.failWrites = true
        precondition(WeightHistoryStore.add(weightKg: 70) == nil && WeightHistoryStore.read()?.count == 3)
        AccountScopedStore.failWrites = false
        for record in all { precondition(WeightHistoryStore.delete(id: record.id) != nil) }
        precondition(WeightHistoryStore.read()?.isEmpty == true)
        AccountScopedStore.values["weightHistory_v1"] = Data([0xff])
        precondition(WeightHistoryStore.add(weightKg: 71) == nil)
        precondition(AccountScopedStore.values["weightHistory_v1"] == Data([0xff]))
    }
}
