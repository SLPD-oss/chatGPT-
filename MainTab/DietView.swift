import SwiftUI
import Foundation

// MARK: - DietView
// 【UI 01｜修正】界面说明与已有的本地保存、账号同步行为一致。
// //【合规隔离红线】No medical nutrition therapy or prescribed diet plans.

struct DietView: View {
    @Binding var bodyData: BodyDataModel
    var day = Date()
    @Environment(\.dynamicTypeSize) private var textSize
    // 【修复肌酸饮水单次同步BUG｜改动业务：注入全局响应式肌酸单例，替代页面本地肌酸变量+onAppear刷新】
    @EnvironmentObject var creatineManager: GlobalCreatineManager
    @State private var mealRecords: [MealRecordModel] = []
    // 【网络层对接】饮食记录持久化 Key
    // 【方案A】按当前账号生成作用域 key（{baseKey}_{userId}），未登录回退原始 key
    private var mealRecordsStorageKey: String {
        AccountScopedStore.scopedKey("saved_mealRecords_v2")
    }
    // 【可靠性 03｜修正】记录变更版本。旧响应只确认自己发出的操作，不清空后续队列。
    private var pendingVersionKey: String { AccountScopedStore.scopedKey("mealSyncPending_v1") }
    @State private var syncMessage: String?
    @State private var loadedSession: String?
    @State private var isSyncing = false
    @State private var mealRevision = UUID()
    @State private var cannotDecode = false
    @State private var selectedMealType: MealType? = nil
    // 【本次新增｜饮食记录删除】长按删除的状态：目标记录 + 二次确认弹窗控制
    @State private var pendingDeleteMeal: MealRecordModel? = nil
    // 【删除同步修复】待删除墓碑的存储 key（账号作用域）：本地已删除、待同步到后端删除的记录
    private var mealPendingDeletesKey: String {
        AccountScopedStore.scopedKey("saved_mealPendingDeletes_v1")
    }

    // Food entry fields
    @State private var foodName: String = ""
    @State private var entryMealType: MealType = .breakfast
    // 【拆分四餐独立数据｜修复多餐共用同一录入变量BUG｜改动：拆分各餐营养素状态变量】
    /// 四餐独立营养素数据存储字典，键为餐次类型，值为该餐全部8项营养素
    @State private var allMealsData: [MealType: MealNutrients] = [:]
    /// 当前编辑面板的8项营养素变量（绑定UI控件，切换餐次时自动保存/加载）
    @State private var editingProtein: Double = 0
    @State private var editingFat: Double = 0
    @State private var editingCarbs: Double = 0
    // 新增：膳食纤维独立数值变量
    @State private var editingFiber: Double = 0
    // 【录入面板新增钠(mg)调节控件】录入面板钠毫克输入变量
    @State private var editingSodium: Double = 0
    // 【录入面板新增咖啡因(mg)调节控件】录入面板咖啡因毫克输入变量
    @State private var editingCaffeine: Double = 0
    @State private var editingWater: Double = 0
    @State private var editingSugar: Double = 0
    // 【UI 01｜更新】把长表单移入独立面板，未提交的编辑状态留在本页。
    // 【UI 01｜更新】仅主动添加时触发成功反馈，不把后台同步当成用户操作。
    @State private var entryFeedback = 0
    @State private var showingEntry = false
    @State private var showingNutrition = false
    @State private var confirmDailyEntry = false
    @FocusState private var editingField: String?
    @State private var servingAmount: Double = 1
    @State private var servingUnit: String = "份"

    // 【可靠性 03｜修正】仅在用户确认预览份量后覆盖当前餐次选中的项目。
    @State private var showLookup = false
    @State private var recognitionSource: String?
    @State private var coffeeMlInput: Double = 0

    private var sodiumTotalMg: Double { todayMeals.reduce(0) { $0 + ($1.details?.sodium_mg ?? 0) } }
    private var caffeineTotalMg: Double { todayMeals.reduce(0) { $0 + ($1.details?.caffeine_mg ?? 0) } }
    private var addedSugarTotalG: Double { todayMeals.reduce(0) { $0 + ($1.details?.added_sugar_g ?? 0) } }
    // WHO循证标准：每日添加糖上限25g（约6茶匙）
    private let addedSugarDailyMaxG: Double = 25

    private var filteredRecords: [MealRecordModel] {
        guard let selectedMealType else { return mealRecords }
        return mealRecords.filter { $0.mealType == selectedMealType }
    }

    // 【UI 02｜修正】热量、营养环和小时图用同一份当日数据。餐次筛选只作用于下方的历史清单。
    private var todayMeals: [MealRecordModel] {
        let calendar = Calendar.current
        return mealRecords.filter { calendar.isDate($0.createdAt, inSameDayAs: day) }
    }

    // 【可靠性 03｜修正】身体档案变化后即时重算，不显示旧档案的缓存目标。
    private var nutritionTargets: NutritionTargets? {
        PhysiologyCalcTool.targets(for: bodyData)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    FitHeading(title: "饮食", date: day) {
                        FitIconButton(title: "记录食物", icon: "plus", filled: true) { showingEntry = true }
                    }
                    macroProgressCards
                    Button { showingEntry = true } label: {
                        Label("记录食物", systemImage: "plus")
                    }
                    .buttonStyle(FitPrimaryButtonStyle())
                    if let syncMessage {
                        Text(syncMessage).font(.footnote).foregroundStyle(.secondary)
                        if !isSyncing && !cannotDecode {
                            Button("重试同步") {
                                Task {
                                    if UserDefaults.standard.string(forKey: pendingVersionKey) != nil || !loadMealPendingDeletes().isEmpty {
                                        await syncToBackend()
                                    }
                                    await loadMealsFromAPI()
                                }
                            }
                        }
                    }
                    mealLogList
                    bottomDisclaimer
                }
                .fitPage()
            }
            .scrollDismissesKeyboard(.interactively)
            .background(AppleGlassStyle.groupedBackground)
            .toolbar(.hidden, for: .navigationBar)
            .alert("营养目标", isPresented: $showingNutrition) {
                Button("知道了", role: .cancel) {}
            } message: {
                Text("今日摄入只汇总今天的饮食记录，图表按录入时间分组。目标按身体档案与活动水平估算，资料不全或无法得到一致方案时暂不显示。餐次筛选只影响下方记录。")
            }
            .sensoryFeedback(.success, trigger: entryFeedback)
            .sheet(isPresented: $showingEntry) { entrySheet }
            // 【可靠性 03｜修正】重入页面、跨日或系统时区改变时，重新按当天范围获取。
            .task(id: day) {
                coffeeMlInput = 0
                loadedSession = APIClient.shared.sessionID
                loadLocalMeals()
                guard !cannotDecode else { return }
                if UserDefaults.standard.string(forKey: pendingVersionKey) != nil || !loadMealPendingDeletes().isEmpty {
                    await syncToBackend()
                }
                guard !Task.isCancelled else { return }
                await loadMealsFromAPI()
            }
            // 【本次新增｜饮食记录删除】长按删除二次确认弹窗
            .alert("删除这条饮食记录？", isPresented: Binding(
                get: { pendingDeleteMeal != nil },
                set: { if !$0 { pendingDeleteMeal = nil } }
            )) {
                Button("删除", role: .destructive) { confirmDeleteMeal() }.disabled(cannotDecode)
                Button("取消", role: .cancel) { pendingDeleteMeal = nil }
            } message: {
                Text("删除后该记录将从饮食列表与热量统计中移除，此操作不可撤销。")
            }
        }
    }

    // 【可靠性 03｜修正】不能解码时保留原文件，避免新记录覆盖尚未恢复的历史。
    private func loadLocalMeals() {
        if let data = AccountScopedStore.data(forKey: mealRecordsStorageKey) {
            guard let saved = try? JSONDecoder().decode([MealRecordModel].self, from: data) else {
                mealRecords = []
                cannotDecode = true
                syncMessage = "本机饮食数据暂时无法读取，已暂停写入以保留原记录。"
                return
            }
            mealRecords = saved
        } else {
            mealRecords = []
        }
        if let data = AccountScopedStore.data(forKey: mealPendingDeletesKey),
           (try? JSONDecoder().decode([MealRecordModel].self, from: data)) == nil {
            cannotDecode = true
            syncMessage = "本机待删除队列无法读取，已暂停写入以保留原记录。"
            return
        }
        cannotDecode = false
        creatineManager.refreshMeals(mealRecords)
    }

    // 【可靠性 03｜修正】先持久化，再更新列表与当日统计。失败时保留草稿和原列表。
    @discardableResult
    private func persistMeals(_ records: [MealRecordModel]) -> Bool {
        guard let session = loadedSession, session == APIClient.shared.sessionID, !cannotDecode,
              let data = try? JSONEncoder().encode(records),
              AccountScopedStore.set(data, forKey: mealRecordsStorageKey) else { return false }
        mealRecords = records
        mealRevision = UUID()
        creatineManager.refreshMeals(records)
        return true
    }

    // 【UI 02｜更新】橙色柱图反映各小时记录的摄入，三种营养素的目标和估算规则保持不变。
    private var macroProgressCards: some View {
        let meals = todayMeals
        let totals = MacroSummary.from(meals)
        let targets = nutritionTargets
        let kcal = targets?.dailyKcal ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("今日摄入").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                FitIconButton(title: "营养目标说明", icon: "info.circle") { showingNutrition = true }
            }
            (Text(totals.totalKcal, format: .number.precision(.fractionLength(0)))
                .font(.system(.largeTitle, design: .rounded).bold()).foregroundColor(AppleGlassStyle.amber)
             + Text(kcal > 0 ? " / \(kcal.formatted(.number.precision(.fractionLength(0)))) 千卡" : " 千卡")
                .font(.headline).foregroundColor(AppleGlassStyle.textSecondary))
                .monospacedDigit()
            if kcal > 0 {
                Text("\(totals.totalKcal > kcal ? "超出" : "剩余") \(abs(kcal - totals.totalKcal), specifier: "%.0f") 千卡")
                    .font(.footnote).foregroundStyle(AppleGlassStyle.textSecondary)
            } else {
                Text("当前档案暂时无法估算热量目标").font(.footnote).foregroundStyle(AppleGlassStyle.textSecondary)
            }
            if totals.totalKcal > 0 {
                FitHourlyEnergy(hours: FitHourlyEnergy.buckets(meals.map { ($0.createdAt, $0.kcal) }),
                                color: AppleGlassStyle.amber, label: "摄入")
                    .padding(.vertical, 6)
            } else {
                Divider().padding(.vertical, 4)
            }
            let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: textSize.isAccessibilitySize ? 1 : 3)
            LazyVGrid(columns: columns, spacing: 16) {
                macro("蛋白质", totals.totalProtein, targets?.proteinG ?? 0, AppleGlassStyle.move)
                macro("脂肪", totals.totalFat, targets?.fatG ?? 0, AppleGlassStyle.accent)
                macro("碳水", totals.totalCarbs, targets?.carbsG ?? 0, AppleGlassStyle.water)
            }
            DisclosureGroup {
                nutrientDetails(fiber: totals.totalFiber, fiberTarget: targets?.fiberG ?? 25)
            } label: {
                Label("更多营养与饮水", systemImage: "list.bullet")
                    .font(.subheadline.bold()).frame(minHeight: 44)
            }
        }
        .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 6)
        .fitCard(padding: 0)
    }

    private func macro(_ name: String, _ consumed: Double, _ goal: Double, _ color: Color) -> some View {
        VStack(spacing: 4) {
            FitProgressRing(value: consumed, target: goal, color: color)
                .frame(width: 50, height: 50).padding(.bottom, 2)
            Text(name).font(.subheadline.weight(.semibold))
            Text("\(consumed, specifier: "%.0f") g")
                .font(.system(.headline, design: .rounded).bold()).monospacedDigit()
            Text(goal > 0 ? String(format: "目标 %.0f g", goal) : "暂无目标")
                .font(.caption).foregroundStyle(AppleGlassStyle.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func nutrientDetails(fiber: Double, fiberTarget: Double) -> some View {
        let coffee = PhysiologyCalcTool.convertCoffeeMlToCaffeine(ml: coffeeMlInput)
        return VStack(alignment: .leading, spacing: 16) {
            nutrientLine("膳食纤维", fiber, fiberTarget, "g")
            nutrientLine("钠", sodiumTotalMg, PhysiologyCalcTool.sodiumDailyMaxMg, "mg", limit: true)
            nutrientLine("添加糖", addedSugarTotalG, addedSugarDailyMaxG, "g", limit: true)
            nutrientLine("饮水", creatineManager.waterTotalLiters, creatineManager.waterTargetLiters, "L")
            Text(creatineManager.waterDescText).font(.footnote).foregroundStyle(AppleGlassStyle.textSecondary)
            nutrientLine("咖啡因", caffeineTotalMg, PhysiologyCalcTool.caffeineDailyMaxMg, "mg", limit: true)
            HStack {
                Text("咖啡").font(.subheadline)
                TextField("0", value: $coffeeMlInput, format: .number)
                    .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    .fitField().accessibilityLabel("咖啡毫升数")
                Text("mL")
            }
            Text("折合约 \(coffee, specifier: "%.0f") mg 咖啡因，仅供换算。")
                .font(.footnote).foregroundStyle(AppleGlassStyle.textSecondary)
            Text("请在餐食内录入咖啡因。钠、添加糖、随餐饮水和咖啡因按当日明细汇总，旧记录未填部分不计。")
                .font(.footnote).foregroundStyle(AppleGlassStyle.textSecondary)
        }
        .padding(.top, 8)
    }

    // 【UI 01｜修正】上限与目标分开标注，在进度截断前判断是否超出，避免超量提示永不出现。
    private func nutrientLine(_ name: String, _ value: Double, _ goal: Double, _ unit: String, limit: Bool = false) -> some View {
        let over = goal > 0 && value > goal
        return VStack(spacing: 6) {
            FitRow {
                Text(name).font(.subheadline.weight(.semibold))
            } trailing: {
                Text("\(value.formatted()) / \(limit ? "上限" : "目标") \(goal.formatted()) \(unit)")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(over && limit ? Color.red : AppleGlassStyle.textSecondary)
            }
            FitMeter(value: value, target: goal, color: over && limit ? .red : AppleGlassStyle.accent)
            if over && limit {
                Text("超出 \((value - goal).formatted()) \(unit)").font(.footnote).foregroundStyle(.red)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // 【UI 02｜更新】将餐次选择收进记录标题右侧，保留原有四餐筛选与合计。
    private var mealTypeFilter: some View {
        Menu {
            Picker("餐次", selection: $selectedMealType) {
                Text("全部").tag(nil as MealType?)
                ForEach(MealType.allCases.filter { $0 != .supplement }) { type in
                    Text(type.displayName).tag(Optional(type))
                }
            }
        } label: {
            Label(selectedMealType?.displayName ?? "全部", systemImage: "line.3.horizontal.decrease.circle")
                .font(.subheadline.bold()).frame(minHeight: 44)
        }
    }

    // 【UI 01｜更新】相机演示与估算告知由正在显示的表单呈现，避免和录入面板争用同一个 sheet。
    private var entrySheet: some View {
        NavigationStack {
            ScrollView {
                foodEntryCard.fitPage()
            }
            .scrollDismissesKeyboard(.interactively)
            .background(AppleGlassStyle.groupedBackground)
            .navigationTitle("记录食物")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("收起") { showingEntry = false }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") { editingField = nil }
                }
            }
            // 【可靠性 03｜修正】取消、超时、无匹配均不改变原草稿。
            .sheet(isPresented: $showLookup) {
                FoodLookupSheet(name: foodName) { grams, values, selected in
                    if selected.contains(.protein) { editingProtein = values.protein_g * grams / 100 }
                    if selected.contains(.fat) { editingFat = values.fat_g * grams / 100 }
                    if selected.contains(.carbs) { editingCarbs = values.carbs_g * grams / 100 }
                    if selected.contains(.fiber) { editingFiber = values.fiber_g * grams / 100 }
                    if selected.contains(.sodium) { editingSodium = values.sodium_mg * grams / 100 }
                    servingAmount = grams
                    servingUnit = "g"
                    recognitionSource = "name_example"
                }
            }
            .confirmationDialog("汇总四餐草稿？", isPresented: $confirmDailyEntry, titleVisibility: .visible) {
                Button("汇总并记录") {
                    guard quickAddToDailyTotal() else { return }
                    entryFeedback += 1
                    selectedMealType = nil
                    showingEntry = false
                }
            } message: {
                Text("将四餐草稿合并为一条加餐记录，完成后清空这四份草稿。")
            }
        }
    }

    private var foodEntryCard: some View {
        VStack(spacing: 14) {
            // 【可靠性 03｜修正】仅查询内置名称示例，不请求相机权限。
            HStack(spacing: AppleGlassStyle.spacingSM) {
                TextField("食物名称", text: $foodName)
                    .focused($editingField, equals: "食物名称")
                    .fitField()
                FitIconButton(title: "按名称查营养示例", icon: "magnifyingglass") {
                    editingField = nil
                    showLookup = true
                }
                .disabled(foodName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            // 餐次分段选择（中文标签）—【删除餐次栏补剂Tab标签】移除补剂选项
            Picker("餐次", selection: $entryMealType) {
                ForEach(MealType.allCases.filter { $0 != .supplement }) { type in
                    Text(type.displayName).tag(type)
                }
            }
            .pickerStyle(.segmented)
            // 【UI 01｜修正】切餐直接按旧值保存，避免收起表单或切回标签时把其他餐的草稿写进早餐。
            .onChange(of: entryMealType) { previous, _ in
                saveEditingNutrients(to: previous)
                loadEditingNutrients()
            }

            Text("可按名称查询营养示例，结果需自行核对。碳水含添加糖，不含单列的膳食纤维。")
                .font(.caption2)
                .foregroundColor(AppleGlassStyle.textTertiary)
                .frame(maxWidth: .infinity, alignment: .leading)

            // 【UI 01｜修正】逐行排版，数值直接输入或按原步长调节，避免双列控件在窄屏互相遮挡。
            VStack(spacing: 8) {
                nutrientStepperRow("蛋白质", value: $editingProtein, unit: "g", step: 5)
                nutrientStepperRow("脂肪", value: $editingFat, unit: "g", step: 5)
                nutrientStepperRow("碳水", value: $editingCarbs, unit: "g", step: 10)
                nutrientStepperRow("膳食纤维", value: $editingFiber, unit: "g", step: 2)
                Divider()
                nutrientStepperRow("钠", value: $editingSodium, unit: "mg", step: 10)
                nutrientStepperRow("咖啡因", value: $editingCaffeine, unit: "mg", step: 10)
                nutrientStepperRow("饮水量", value: $editingWater, unit: "L", step: 0.1)
                nutrientStepperRow("添加糖", value: $editingSugar, unit: "g", step: 1)
            }
            .fitCard()

            // 【可靠性 03｜修正】不再将已包含在碳水内的添加糖计算两次。
            let autoKcal = PhysiologyCalcTool.foodEnergy(protein: editingProtein, fat: editingFat,
                                                        carbs: editingCarbs, fiber: editingFiber)
            if !draft.isValid {
                Text("请输入有效的非负数，添加糖不能超过碳水。").font(.footnote).foregroundStyle(.red)
            }
            HStack {
                Image(systemName: "flame.fill").font(.body).foregroundColor(AppleGlassStyle.accent)
                Text("热量（自动计算）")
                    .font(.caption).foregroundColor(AppleGlassStyle.textTertiary)
                Spacer()
                Text(String(format: "%.0f", autoKcal))
                    .font(.title3.weight(.bold)).foregroundColor(AppleGlassStyle.textPrimary)
                Text("kcal").font(.caption2).foregroundColor(AppleGlassStyle.textTertiary)
            }
            .padding(AppleGlassStyle.spacingSM)
            .background(AppleGlassStyle.accent.opacity(0.07), in: RoundedRectangle(cornerRadius: AppleGlassStyle.cornerRadiusSmall))

            // 【拆分四餐独立数据｜改动：添加食物仅保存当前选中餐次的录入数据，不影响其余三餐】添加食物按钮
            Button {
                let record = MealRecordModel(
                    foodName: foodName, mealType: entryMealType,
                    proteinGrams: editingProtein, fatGrams: editingFat, carbsGrams: editingCarbs,
                    dietaryFiber: editingFiber > 0 ? editingFiber : nil,
                    kcal: autoKcal, servingAmount: servingAmount, servingUnit: servingUnit,
                    recognitionSource: recognitionSource, createdAt: Date(),
                    details: MealDetails(water_l: editingWater, sodium_mg: editingSodium,
                                         caffeine_mg: editingCaffeine, added_sugar_g: editingSugar,
                                         serving_amount: servingAmount, serving_unit: servingUnit,
                                         source: recognitionSource, time_zone: TimeZone.current.identifier)
                )
                guard persistMeals([record] + mealRecords) else { return }
                enqueueSync()
                resetFoodFields()
                entryFeedback += 1
                selectedMealType = nil
                showingEntry = false
            } label: {
                Label("添加到\(entryMealType.displayName)", systemImage: "checkmark")
            }
            .buttonStyle(FitPrimaryButtonStyle())
            .disabled(cannotDecode || foodName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                      foodName.count > 100 || !draft.isValid)

            Button("汇总四餐草稿并记录") { confirmDailyEntry = true }
                .disabled(cannotDecode || !canCombineDrafts)
                .frame(minHeight: 44)
        }
    }

    private func nutrientStepperRow(_ label: String, value: Binding<Double>, unit: String, step: Double) -> some View {
        FitRow {
            Text("\(label) (\(unit))").font(.subheadline)
        } trailing: {
            HStack(spacing: 4) {
                FitStepButton(label: "\(label) 减少 \(step.formatted()) \(unit)", plus: false) {
                    value.wrappedValue = max(0, value.wrappedValue - step)
                }
                .disabled(value.wrappedValue <= 0)
                TextField("0", value: value, format: .number)
                    .keyboardType(.decimalPad)
                    .focused($editingField, equals: label)
                    .multilineTextAlignment(.center)
                    .font(.headline.monospacedDigit())
                    .frame(width: 76).frame(minHeight: 44)
                    .accessibilityLabel("\(label) \(unit)")
                FitStepButton(label: "\(label) 增加 \(step.formatted()) \(unit)", plus: true) {
                    value.wrappedValue += step
                }
            }
        }
    }

    // 【UI 01｜修正】筛选无结果时显示对应餐次，不再留下空白。保留筛选合计和删除确认。
    private var mealLogList: some View {
        let records = filteredRecords
        let summary = MacroSummary.from(records)
        return LazyVStack(alignment: .leading, spacing: 12) {
            FitRow {
                Text("饮食记录").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            } trailing: {
                mealTypeFilter
            }
            if records.isEmpty {
                FitEmptyState(icon: "fork.knife", title: "暂无\(selectedMealType?.displayName ?? "饮食")记录",
                              detail: "点「记录食物」添加一餐，或切换餐次查看。")
            } else {
                if let selectedMealType {
                    Text("全部日期 · \(selectedMealType.displayName)合计 \(summary.totalKcal, specifier: "%.0f") kcal · 蛋白质 \(summary.totalProtein, specifier: "%.0f") g · 脂肪 \(summary.totalFat, specifier: "%.0f") g · 碳水 \(summary.totalCarbs, specifier: "%.0f") g · 纤维 \(summary.totalFiber, specifier: "%.0f") g")
                        .font(.footnote).foregroundStyle(AppleGlassStyle.textSecondary)
                }
                ForEach(records) { record in
                    MealLogRow(record: record)
                        .contextMenu {
                            Button(role: .destructive) { pendingDeleteMeal = record } label: {
                                Label("删除此记录", systemImage: "trash")
                            }
                        }
                }
            }
        }
    }

    private var bottomDisclaimer: some View {
        ComplianceText(text: "饮食数据仅作个人记录，不构成营养建议。如有特殊饮食需求请咨询注册营养师。记录保存在本机，并随账号同步至服务器，不会用于广告推荐或健康评估报告。")
    }

    private func resetFoodFields() {
        foodName = ""
        editingProtein = 0; editingFat = 0; editingCarbs = 0
        editingFiber = 0
        editingSodium = 0; editingCaffeine = 0   // 【录入面板新增钠/咖啡因调节控件】重置录入变量
        editingWater = 0; editingSugar = 0  // 【录入面板新增饮水量/添加糖调节控件】重置录入变量
        servingAmount = 1
        servingUnit = "份"
        recognitionSource = nil
        // 【修复四餐存储BUG｜改动：重置后自动回写当前餐次的allMealsData，防止切换餐次时旧数据回弹】
        saveEditingNutrients(to: entryMealType)
    }

    // 【拆分四餐独立数据｜改动：新增四餐独立营养素数据结构 + 存取辅助函数】
    /// 单餐营养素存储结构体，包含全部8项营养素
    private struct MealNutrients {
        var protein: Double = 0
        var fat: Double = 0
        var carbs: Double = 0
        var fiber: Double = 0
        var sodium: Double = 0
        var caffeine: Double = 0
        var water: Double = 0
        var sugar: Double = 0
        var name = ""
        var source: String?
        var servingAmount = 1.0
        var servingUnit = "份"
        var values: [Double] { [protein, fat, carbs, fiber, sodium, caffeine, water, sugar] }
        var isValid: Bool {
            values.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 1_000_000 } && sugar <= carbs
        }
    }

    /// 获取指定餐次的已保存营养素数据，不存在时返回全零默认值
    private func getMealNutrients(_ mealType: MealType) -> MealNutrients {
        return allMealsData[mealType] ?? MealNutrients()
    }

    // 【可靠性 03｜修正】分餐保留名称与份量，防止换餐后套用别的草稿来源。
    private var draft: MealNutrients {
        MealNutrients(protein: editingProtein, fat: editingFat, carbs: editingCarbs,
                      fiber: editingFiber, sodium: editingSodium, caffeine: editingCaffeine,
                      water: editingWater, sugar: editingSugar, name: foodName, source: recognitionSource,
                      servingAmount: servingAmount, servingUnit: servingUnit)
    }

    private var canCombineDrafts: Bool {
        var drafts = allMealsData
        drafts[entryMealType] = draft
        return drafts.values.allSatisfy { $0.isValid } &&
            drafts.values.contains { $0.values.contains { $0 > 0 } }
    }

    private func saveEditingNutrients(to targetMealType: MealType) {
        allMealsData[targetMealType] = draft
    }

    /// 从 allMealsData 加载指定餐次的营养素数据至编辑面板变量，无历史数据时自动归零
    private func loadEditingNutrients() {
        let data = getMealNutrients(entryMealType)
        editingProtein = data.protein
        editingFat = data.fat
        editingCarbs = data.carbs
        editingFiber = data.fiber
        editingSodium = data.sodium
        editingCaffeine = data.caffeine
        editingWater = data.water
        editingSugar = data.sugar
        foodName = data.name
        recognitionSource = data.source
        servingAmount = data.servingAmount
        servingUnit = data.servingUnit
    }

    // 【拆分四餐独立数据｜修复多餐共用同一录入变量BUG｜改动：一键录入汇总四餐全部营养素总和】【新增一键录入全天总摄入按钮与逻辑】无需选择餐次，直接叠加当前录入的全部营养素至全天总摄入
    private func quickAddToDailyTotal() -> Bool {
        // 【修复四餐存储BUG｜改动：一键录入前先将当前餐次编辑数据存入对应存储区，确保四餐数据完整】
        saveEditingNutrients(to: entryMealType)
        // 汇总早+午+晚+加餐四餐全部营养素总和
        let breakfastData = getMealNutrients(.breakfast)
        let lunchData = getMealNutrients(.lunch)
        let dinnerData = getMealNutrients(.dinner)
        let snackData = getMealNutrients(.snack)
        let totalProtein = breakfastData.protein + lunchData.protein + dinnerData.protein + snackData.protein
        let totalFat = breakfastData.fat + lunchData.fat + dinnerData.fat + snackData.fat
        let totalCarbs = breakfastData.carbs + lunchData.carbs + dinnerData.carbs + snackData.carbs
        let totalFiber = breakfastData.fiber + lunchData.fiber + dinnerData.fiber + snackData.fiber
        let totalSugar = breakfastData.sugar + lunchData.sugar + dinnerData.sugar + snackData.sugar
        let totalSodium = breakfastData.sodium + lunchData.sodium + dinnerData.sodium + snackData.sodium
        let totalCaffeine = breakfastData.caffeine + lunchData.caffeine + dinnerData.caffeine + snackData.caffeine
        let totalWater = breakfastData.water + lunchData.water + dinnerData.water + snackData.water
        // 四餐总热量汇总
        let totalKcal = PhysiologyCalcTool.foodEnergy(protein: totalProtein, fat: totalFat,
                                                      carbs: totalCarbs, fiber: totalFiber)
        let details = MealDetails(water_l: totalWater, sodium_mg: totalSodium, caffeine_mg: totalCaffeine,
                                  added_sugar_g: totalSugar, serving_amount: 1, serving_unit: "份",
                                  source: "combined", time_zone: TimeZone.current.identifier)
        let record = MealRecordModel(foodName: "四餐汇总录入", mealType: .snack,
                                     proteinGrams: totalProtein, fatGrams: totalFat, carbsGrams: totalCarbs,
                                     dietaryFiber: totalFiber > 0 ? totalFiber : nil, kcal: totalKcal,
                                     recognitionSource: details.source, details: details)
        guard persistMeals([record] + mealRecords) else { return false }
        enqueueSync()
        allMealsData = [:]
        resetFoodFields()
        return true
    }

    // MARK: - 【删除同步修复｜饮食记录删除】确认删除：墓碑式删除
    // 本地移除 + 移入墓碑落盘，删除后立即同步：墓碑随 deleted_meal_records 上传，
    // 后端按 record_id / 幂等键删除对应行，同步成功后清空墓碑；失败保留待下次重试。
    private func confirmDeleteMeal() {
        guard let session = loadedSession, session == APIClient.shared.sessionID,
              let record = pendingDeleteMeal else { return }
        let pending = loadMealPendingDeletes()
        guard saveMealPendingDeletes(pending + [record]) else { return }
        // 【可靠性 03｜修正】随餐水分随记录一起撤销，单独记录的饮水不受影响。
        guard persistMeals(mealRecords.filter { $0.id != record.id }) else {
            saveMealPendingDeletes(pending)
            return
        }
        pendingDeleteMeal = nil
        enqueueSync()
    }

    // 【可靠性 03｜修正】按设备本地日期与 IANA 时区查餐，拒绝跨账号、过日或落后于本地编辑的回包。
    @MainActor
    private func loadMealsFromAPI() async {
        guard let uid = LoginUserStorage.userId, !uid.isEmpty, let session = loadedSession,
              session == APIClient.shared.sessionID else { return }
        let revision = mealRevision
        let date = DailyIntake.dateKey(Date())
        let zone = TimeZone.current.identifier
        var query = URLComponents()
        query.path = "/api/meal/today"
        query.queryItems = [URLQueryItem(name: "user_id", value: uid),
                            URLQueryItem(name: "meal_date", value: date),
                            URLQueryItem(name: "tz", value: zone)]
        guard let path = query.string?.replacingOccurrences(of: "+", with: "%2B") else { return }
        do {
            let resp: MealTodayResponse = try await APIClient.shared.get(path)
            guard session == APIClient.shared.sessionID, uid == LoginUserStorage.userId,
                  !Task.isCancelled, date == DailyIntake.dateKey(Date()), date == resp.date,
                  zone == TimeZone.current.identifier, revision == mealRevision else { return }
            let pending = Set(loadMealPendingDeletes().map(\.id))
            // 【可靠性 03｜修正】服务端仅返回该日记录和全部明确删除的 ID。保留其他日期及未同步的记录。
            let excluded = pending.union(resp.deleted_ids ?? [])
            var merged = mealRecords.filter { !excluded.contains($0.id) }
            for item in resp.meals {
                guard let id = UUID(uuidString: item.record_id), !excluded.contains(id),
                      let meal = Self.mealType(item.meal_type),
                      let created = Self.parseBackendDate(item.recorded_at) else { continue }
                let index = merged.firstIndex { $0.id == id }
                let details = item.details ?? index.flatMap { merged[$0].details }
                let record = MealRecordModel(
                    id: id, foodName: item.food_name, mealType: meal,
                    proteinGrams: item.protein_g, fatGrams: item.fat_g, carbsGrams: item.carbs_g,
                    dietaryFiber: item.fiber_g, kcal: item.kcal,
                    servingAmount: details?.serving_amount ?? 1, servingUnit: details?.serving_unit ?? "份",
                    recognitionSource: details?.source, createdAt: created, details: details
                )
                if let index { merged[index] = record } else { merged.append(record) }
            }
            guard persistMeals(merged.sorted { $0.createdAt > $1.createdAt }) else { return }
            if UserDefaults.standard.string(forKey: pendingVersionKey) == nil && pending.isEmpty {
                syncMessage = nil
            }
        } catch {
            guard session == APIClient.shared.sessionID, !Task.isCancelled else { return }
            if syncMessage == nil { syncMessage = "暂时无法读取云端记录，当前显示本机数据。" }
        }
    }

    private func enqueueSync() {
        guard loadedSession == APIClient.shared.sessionID else { return }
        UserDefaults.standard.set(UUID().uuidString, forKey: pendingVersionKey)
        syncMessage = "已保存到本机，等待同步。"
        Task { await syncToBackend() }
    }

    // 【可靠性 03｜修正】串行发送，成功只移除本次明确确认的项；网络失败保留持久化队列。
    @MainActor
    private func syncToBackend() async {
        guard !isSyncing, !cannotDecode, let uid = LoginUserStorage.userId, !uid.isEmpty,
              let session = loadedSession, session == APIClient.shared.sessionID else { return }
        let sentVersion = UserDefaults.standard.string(forKey: pendingVersionKey)
        isSyncing = true
        defer { isSyncing = false }
        let records = mealRecords
        let pending = loadMealPendingDeletes()
        let syncRecords = records.map { r -> MealSyncRecord in
            MealSyncRecord(
                record_id: r.id.uuidString,
                recorded_at: Self.formatSyncDate(r.createdAt),
                meal_type: r.mealType.rawValue,
                food_name: r.foodName,
                protein_g: r.proteinGrams,
                fat_g: r.fatGrams,
                carbs_g: r.carbsGrams,
                fiber_g: r.dietaryFiber ?? 0,
                kcal: r.kcal,
                details: r.details
            )
        }
        let deletedRecords = pending.map { r -> DeletedMealSyncRecord in
            DeletedMealSyncRecord(
                record_id: r.id.uuidString,
                meal_type: r.mealType.rawValue,
                food_name: r.foodName,
                recorded_at: Self.formatSyncDate(r.createdAt)
            )
        }
        let body = SyncBatchRequest(
            sync_mode: "full",
            user_id: uid,
            body_data: [],
            meal_records: syncRecords,
            training_records: [],
            drug_records: [],
            deleted_drug_records: [],
            deleted_meal_records: deletedRecords,
            deleted_training_records: [],
            clear_all_drugs: false,
            supplement_records: [],
            sleep_records: []
        )
        do {
            let response: SyncBatchResponse = try await APIClient.shared.post("/api/sync/batch", body: body)
            guard session == APIClient.shared.sessionID, uid == LoginUserStorage.userId else { return }
            let confirmed = response.deletedIDs("meal").intersection(Set(pending.map(\.id)))
            let remaining = loadMealPendingDeletes().filter { !confirmed.contains($0.id) }
            guard saveMealPendingDeletes(remaining) else { return }
            let obsolete = response.obsoleteIDs("meal")
            if !obsolete.isEmpty {
                guard persistMeals(mealRecords.filter { !obsolete.contains($0.id) }) else { return }
            }
            if sentVersion != UserDefaults.standard.string(forKey: pendingVersionKey) {
                Task { await syncToBackend() }
            } else if remaining.isEmpty {
                UserDefaults.standard.removeObject(forKey: pendingVersionKey)
                syncMessage = nil
            } else {
                syncMessage = "部分删除仍待服务器确认。"
            }
        } catch {
            guard session == APIClient.shared.sessionID else { return }
            syncMessage = "已保存到本机，云端同步未完成。"
        }
    }

    // MARK: - 墓碑持久化（按账号保护）
    private func loadMealPendingDeletes() -> [MealRecordModel] {
        guard let data = AccountScopedStore.data(forKey: mealPendingDeletesKey),
              let saved = try? JSONDecoder().decode([MealRecordModel].self, from: data) else {
            return []
        }
        return saved
    }

    @discardableResult
    private func saveMealPendingDeletes(_ records: [MealRecordModel]) -> Bool {
        guard let data = try? JSONEncoder().encode(records) else { return false }
        return AccountScopedStore.set(data, forKey: mealPendingDeletesKey)
    }

    private static func mealType(_ raw: String) -> MealType? {
        switch raw {
        case "breakfast": return .breakfast
        case "lunch": return .lunch
        case "dinner": return .dinner
        case "snack": return .snack
        case "supplement": return .supplement
        default: return MealType(rawValue: raw)
        }
    }

    // 【可靠性 03｜修正】无时区的旧值按 UTC 解释，非法时间不能算作今天。
    private static func parseBackendDate(_ raw: String) -> Date? {
        let iso = ISO8601DateFormatter()
        for candidate in [raw, raw + "Z"] {
            iso.formatOptions = [.withInternetDateTime]
            if let date = iso.date(from: candidate) { return date }
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = iso.date(from: candidate) { return date }
        }
        return nil
    }

    /// 序列化同步时间戳：ISO8601 秒精度（与后端解析保持一致，保证幂等键秒级可比）
    private static func formatSyncDate(_ date: Date) -> String {
        ISO8601DateFormatter().string(from: date)
    }
}

// MARK: - MealLogRow（新增膳食纤维展示）
struct MealLogRow: View {
    let record: MealRecordModel

    // 【UI 02｜更新】记录不包含照片，使用餐次图标。轻点可展开营养明细，长按菜单仍可删除。
    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 6) {
                Text("蛋白质 \(record.proteinGrams, specifier: "%.0f") g · 脂肪 \(record.fatGrams, specifier: "%.0f") g · 碳水 \(record.carbsGrams, specifier: "%.0f") g · 纤维 \(record.dietaryFiber ?? 0, specifier: "%.0f") g")
                if let info = record.details {
                    Text("钠 \(info.sodium_mg.formatted()) mg · 添加糖 \(info.added_sugar_g.formatted()) g · 咖啡因 \(info.caffeine_mg.formatted()) mg · 饮水 \(info.water_l.formatted()) L")
                    if info.source == "name_example" {
                        Text("按名称参考 · \(info.serving_amount.formatted()) 克，可能含手动调整")
                    }
                }
            }
            .font(.footnote).foregroundStyle(AppleGlassStyle.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
        } label: {
            FitRow {
                HStack(spacing: 12) {
                    FitBadge(icon: record.mealType.systemImage, color: badgeColor)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(record.mealType.displayName).font(.headline)
                        Text(record.foodName).font(.subheadline).foregroundStyle(AppleGlassStyle.textSecondary)
                        Text(record.createdAt, format: .dateTime.month().day().hour().minute())
                            .font(.caption).foregroundStyle(AppleGlassStyle.textTertiary)
                    }
                }
            } trailing: {
                Text("\(record.kcal, specifier: "%.0f") 千卡").font(.headline.monospacedDigit())
            }
        }
        .fitCard(padding: 14)
    }

    private var badgeColor: Color {
        switch record.mealType {
        case .breakfast: return AppleGlassStyle.amber
        case .lunch: return AppleGlassStyle.accent
        case .dinner: return AppleGlassStyle.iris
        case .snack: return AppleGlassStyle.move
        case .supplement: return AppleGlassStyle.water
        }
    }
}

// 【可靠性 03｜修正】按份量预览和逐项确认。样例中的总糖不能当成添加糖自动写入。
private enum FoodField: String, CaseIterable {
    case protein = "蛋白质"
    case fat = "脂肪"
    case carbs = "碳水"
    case fiber = "膳食纤维"
    case sodium = "钠"

    func amount(_ values: NutritionPer100g) -> Double {
        switch self {
        case .protein: return values.protein_g
        case .fat: return values.fat_g
        case .carbs: return values.carbs_g
        case .fiber: return values.fiber_g
        case .sodium: return values.sodium_mg
        }
    }
}

private struct FoodLookupSheet: View {
    let name: String
    let apply: (Double, NutritionPer100g, Set<FoodField>) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var grams = 100.0
    @State private var result: FoodRecognitionResponse?
    @State private var failed = false
    @State private var selected = Set(FoodField.allCases)

    var body: some View {
        NavigationStack {
            Form {
                if let result {
                    Section(result.food_name) {
                        Text("参考值按每 100 克给出。修改实际份量后，只替换已勾选的项目。")
                        TextField("实际份量（克）", value: $grams, format: .number)
                            .keyboardType(.decimalPad)
                        ForEach(FoodField.allCases, id: \.self) { field in
                            let value = field.amount(result.nutrition_per_100g) * grams / 100
                            Toggle(isOn: Binding(get: { selected.contains(field) }, set: { enabled in
                                if enabled { selected.insert(field) } else { selected.remove(field) }
                            })) {
                                Text("\(field.rawValue) \(value, specifier: "%.2f") \(field == .sodium ? "mg" : "g")")
                            }
                        }
                        Text("示例库仅供参考。添加糖、饮水和咖啡因请按实际记录。")
                    }
                } else if failed {
                    Text("查询未成功或示例库未收录该食物，已保留全部草稿。")
                } else {
                    ProgressView("正在查询营养示例")
                }
            }
            .navigationTitle("按名称查营养示例")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if let result {
                        Button("填入") {
                            apply(grams, result.nutrition_per_100g, selected)
                            dismiss()
                        }
                        .disabled(grams <= 0 || !grams.isFinite || grams > 100_000 || selected.isEmpty)
                    }
                }
            }
            .task {
                do {
                    result = try await FoodRecognitionService().recognizeFromAPI(foodName: name)
                } catch {
                    failed = true
                }
            }
        }
    }
}

// MARK: - Preview
#Preview {
    @Previewable @State var bodyData = BodyDataModel()
    DietView(bodyData: $bodyData)
        .environmentObject(GlobalCreatineManager.shared)
}
