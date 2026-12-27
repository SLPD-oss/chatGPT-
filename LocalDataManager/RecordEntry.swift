import Foundation

// 【交互 04｜更新】餐次保留原始编码，便于独立验证分餐草稿。图标和颜色仍在 Records 中定义。
enum MealType: String, Codable, CaseIterable, Identifiable {
    case breakfast = "早餐"
    case lunch = "午餐"
    case dinner = "晚餐"
    case snack = "加餐"
    case supplement = "补剂"

    var id: String { rawValue }
    var displayName: String { rawValue }
}

// 【交互 04｜修正】提示和实际提交使用同一份去空白名称，长度与服务端的 100 字符字段一致。
struct EntryName {
    let value: String
    let error: String?

    init(_ raw: String, field: String) {
        value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty {
            error = "请填写\(field)。"
        } else if value.unicodeScalars.count > 100 {
            error = "\(field)不能超过 100 个字符。"
        } else {
            error = nil
        }
    }
}

// 【交互 04｜更新】名称、份量、来源和营养值随整份草稿一起移动，避免只保留部分字段。
struct MealDraft: Equatable {
    var protein = 0.0
    var fat = 0.0
    var carbs = 0.0
    var fiber = 0.0
    var sodium = 0.0
    var caffeine = 0.0
    var water = 0.0
    var sugar = 0.0
    var name = ""
    var source: String?
    var servingAmount = 1.0
    var servingUnit = "份"

    var foodName: EntryName { EntryName(name, field: "食物名称") }
    var hasNutrients: Bool { nutrients.contains { $0.value > 0 } }
    private var nutrients: [(field: String, value: Double)] {
        [("蛋白质", protein), ("脂肪", fat), ("碳水", carbs), ("膳食纤维", fiber),
         ("钠", sodium), ("咖啡因", caffeine), ("饮水量", water), ("添加糖", sugar)]
    }

    var nutrientIssue: (field: String, message: String)? {
        if let bad = nutrients.first(where: { !$0.value.isFinite || !(0...1_000_000).contains($0.value) }) {
            return (bad.field, "\(bad.field)应在 0 到 1,000,000 之间。")
        }
        if sugar > carbs { return ("添加糖", "添加糖不能超过碳水，请核对这两项。") }
        return nil
    }
}

// 【交互 04｜修正】每个餐次只维护一份草稿。切换后可把上一餐移到空餐次，禁止覆盖或重复汇总。
struct MealDrafts {
    private(set) var selected: MealType = .breakfast
    private var entries: [MealType: MealDraft] = [:]
    private var previous: MealType?

    var current: MealDraft {
        get { entries[selected] ?? MealDraft() }
        set { entries[selected] = newValue }
    }

    var moveSource: MealType? {
        guard current == MealDraft(), let previous, let draft = entries[previous],
              draft != MealDraft() else { return nil }
        return previous
    }

    mutating func select(_ meal: MealType) {
        guard meal != selected, meal != .supplement else { return }
        previous = selected
        selected = meal
    }

    mutating func movePrevious() {
        guard let source = moveSource, let draft = entries.removeValue(forKey: source) else { return }
        current = draft
        previous = nil
    }

    mutating func clearCurrent() {
        entries.removeValue(forKey: selected)
        previous = nil
    }

    mutating func clearAll() {
        entries.removeAll()
        previous = nil
    }

    var summaryIssue: String? {
        for meal in MealType.allCases {
            if let issue = entries[meal]?.nutrientIssue {
                return "请检查\(meal.displayName)草稿。\(issue.message)"
            }
        }
        return entries.values.contains(where: { $0.hasNutrients }) ? nil : "请先输入至少一项营养或饮水数值。"
    }

    var totals: MealDraft {
        entries.values.reduce(into: MealDraft()) { total, item in
            total.protein += item.protein
            total.fat += item.fat
            total.carbs += item.carbs
            total.fiber += item.fiber
            total.sodium += item.sodium
            total.caffeine += item.caffeine
            total.water += item.water
            total.sugar += item.sugar
        }
    }
}
