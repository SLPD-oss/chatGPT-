import SwiftUI

// 【可靠性 03｜修正】补剂、肌酸和单独饮水量按账号和自然日保存。
// 旧版无日期的累计值不作为今日摄入。随餐饮水只从餐食明细汇总。
struct DailyIntake: Codable {
    var proteinPowderG: Double = 0
    var creatineG: Double = 0
    var vitaminD3Mcg: Double = 0
    var fishOilMg: Double = 0
    var separateWaterL: Double = 0

    static func dateKey(_ date: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }
}

final class GlobalCreatineManager: ObservableObject {
    static let shared = GlobalCreatineManager()

    @Published private(set) var today = DailyIntake()
    @Published private(set) var mealWaterLiters: Double = 0
    @Published private(set) var mealKcal: Double = 0
    @Published private(set) var mealProtein: Double = 0

    var todayCreatineGrams: Double { today.creatineG }
    var waterTotalLiters: Double { today.separateWaterL + mealWaterLiters }

    private var storageKey: String { AccountScopedStore.scopedKey("dailyIntake_v2") }
    private var loadedDay = ""
    private var loadedAccount: String?

    private init() {
        reloadForCurrentAccount()
    }

    private func loadHistory() -> [String: DailyIntake]? {
        guard let data = AccountScopedStore.data(forKey: storageKey) else { return [:] }
        return try? JSONDecoder().decode([String: DailyIntake].self, from: data)
    }

    func reloadForCurrentAccount() {
        loadedDay = DailyIntake.dateKey(Date())
        loadedAccount = LoginUserStorage.userId
        guard let uid = loadedAccount, !uid.isEmpty else {
            today = DailyIntake()
            refreshMeals([])
            return
        }
        today = loadHistory()?[loadedDay] ?? DailyIntake()
        let key = AccountScopedStore.scopedKey("saved_mealRecords_v2")
        let meals = AccountScopedStore.data(forKey: key).flatMap {
            try? JSONDecoder().decode([MealRecordModel].self, from: $0)
        }
        refreshMeals(meals ?? [])
    }

    func refreshMeals(_ meals: [MealRecordModel]) {
        let rows = meals.filter { Calendar.current.isDateInToday($0.createdAt) }
        mealWaterLiters = rows.reduce(0) { $0 + ($1.details?.water_l ?? 0) }
        mealKcal = rows.reduce(0) { $0 + $1.kcal }
        mealProtein = rows.reduce(0) { $0 + $1.proteinGrams }
    }

    // 【可靠性 03｜修正】过午夜或切换账号时终止旧面板写回，不覆盖无法解码的历史。
    @discardableResult
    func update(_ path: WritableKeyPath<DailyIntake, Double>, to amount: Double) -> Bool {
        guard let uid = loadedAccount, !uid.isEmpty, uid == LoginUserStorage.userId,
              loadedDay == DailyIntake.dateKey(Date()) else {
            reloadForCurrentAccount()
            return false
        }
        guard amount.isFinite, amount >= 0, var history = loadHistory() else { return false }
        var value = today
        value[keyPath: path] = amount
        history[loadedDay] = value
        guard let data = try? JSONEncoder().encode(history) else { return false }
        guard AccountScopedStore.set(data, forKey: storageKey) else { return false }
        today = value
        return true
    }

    // MARK: - 饮水标题动态文字

    /// 补剂页饮水模块标题：根据当日肌酸是否>0决定是否展示"（肌酸适配）"后缀
    var waterTitle: String {
        todayCreatineGrams > 0
            ? "每日推荐饮水量（肌酸适配）"
            : "每日推荐饮水量"
    }

    /// 饮水目标升数（复用全局统一计算函数，三档分档）
    var waterTargetLiters: Double {
        PhysiologyCalcTool.calcCreatineWaterTarget(dailyCreatineGrams: todayCreatineGrams)
    }

    /// 饮食页饮水量卡片底部说明小字（复用全局统一文案函数）
    var waterDescText: String {
        PhysiologyCalcTool.getWaterDescText(creatineGram: todayCreatineGrams)
    }
}
