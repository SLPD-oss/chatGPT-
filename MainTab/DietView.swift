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
    // 【本次修复｜饮水联动】全天饮水量共享 Key（账号作用域）：
    // 饮食页录入时写入，补剂页读取，两页「已摄入饮水量」保持一致
    private var dailyWaterIntakeKey: String {
        AccountScopedStore.scopedKey("dailyWaterIntake_v1")
    }
    // 【本次修复｜热量缺口健康语义】当日摄入热量共享 Key（账号作用域）：
    // 饮食页保存时写入「今日摄入总热量」，补剂页读取用于计算「实际净缺口」（扣摄入）
    private var dailyKcalIntakeKey: String {
        AccountScopedStore.scopedKey("dailyKcalIntake_v1")
    }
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
    @State private var kcal: Double = 0
    @State private var servingAmount: Double = 1
    @State private var servingUnit: String = "份"

    // 新增：相机识别相关状态
    @State private var showCameraSheet: Bool = false
    @State private var showRecognitionComplianceAlert: Bool = false
    @State private var recognitionFoodName: String = ""
    @State private var pendingRecognitionNotice = false

    // 【饮食页面新增钠摄入指标】钠摄入追踪
    @State private var sodiumTotalMg: Double = 0
    // 【饮食页面新增咖啡因摄入指标】咖啡因摄入追踪 + 咖啡ml输入
    @State private var caffeineTotalMg: Double = 0
    @State private var coffeeMlInput: Double = 0
    // 【录入面板新增饮水量调节控件 + 顶部卡片】饮水L总摄入追踪（录入变量已拆分至editingWater）
    @State private var waterTotalL: Double = 0
    // 【录入面板新增添加糖(g)调节控件 + 顶部卡片】添加糖g总摄入追踪（录入变量已拆分至editingSugar）
    @State private var addedSugarTotalG: Double = 0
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

    // 【解耦改动】NutritionTargets.loadFromStorage() → NutritionTargetsRepository.load()
    private var nutritionTargets: NutritionTargets? {
        NutritionTargetsRepository.load()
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
                Text("今日摄入只汇总今天的饮食记录，图表按录入时间分组。目标优先使用已保存的营养方案，缺少方案时根据身体数据估算。餐次筛选只影响下方记录。")
            }
            .sensoryFeedback(.success, trigger: entryFeedback)
            .sheet(isPresented: $showingEntry) { entrySheet }
            .onAppear {
                // 【网络层对接】从本地持久化加载饮食记录
                if let data = UserDefaults.standard.data(forKey: mealRecordsStorageKey),
                   let saved = try? JSONDecoder().decode([MealRecordModel].self, from: data) {
                    mealRecords = saved
                }
                // 【本次修复｜饮水联动】进入页面时从共享 key 加载全天饮水量（与补剂页保持一致）
                waterTotalL = loadDailyWaterIntake()
                // 【网络层对接】从后端加载今日饮食记录
                Task {
                    await loadMealsFromAPI()
                }
            }
            // 【本次新增｜饮食记录删除】长按删除二次确认弹窗
            .alert("删除这条饮食记录？", isPresented: Binding(
                get: { pendingDeleteMeal != nil },
                set: { if !$0 { pendingDeleteMeal = nil } }
            )) {
                Button("删除", role: .destructive) { confirmDeleteMeal() }
                Button("取消", role: .cancel) { pendingDeleteMeal = nil }
            } message: {
                Text("删除后该记录将从饮食列表与热量统计中移除，此操作不可撤销。")
            }
        }
    }

    // MARK: - 【本次修复｜饮水联动】全天饮水量共享读写
    // 饮食页录入后写入共享 key，补剂页 onAppear 读取，两页「已摄入饮水量」保持一致
    private func persistDailyWaterIntake() {
        UserDefaults.standard.set(waterTotalL, forKey: dailyWaterIntakeKey)
    }

    private func loadDailyWaterIntake() -> Double {
        UserDefaults.standard.double(forKey: dailyWaterIntakeKey)
    }

    // MARK: - 【本次修复｜热量缺口健康语义】当日摄入热量共享读写
    // 计算「今天录入的全部饮食记录」总热量并写入共享 key（补剂页读取）
    private func persistTodayKcalIntake() {
        let todayRecords = mealRecords.filter {
            Calendar.current.isDateInToday($0.createdAt)
        }
        let todayKcal = todayRecords.reduce(0) { $0 + $1.kcal }
        UserDefaults.standard.set(todayKcal, forKey: dailyKcalIntakeKey)
    }

    // 【UI 02｜更新】橙色柱图反映各小时记录的摄入，三种营养素的目标和估算规则保持不变。
    private var macroProgressCards: some View {
        let meals = todayMeals
        let totals = MacroSummary.from(meals)
        let targets = nutritionTargets
        let kcal = targets?.dailyKcal ?? (bodyData.heightCm > 0 && bodyData.weightKg > 0 ? bodyData.bmr * 1.55 : 0)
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
                Text("录入身体数据后可查看热量目标").font(.footnote).foregroundStyle(AppleGlassStyle.textSecondary)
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
                macro("蛋白质", totals.totalProtein, targets?.proteinG ?? bodyData.weightKg * 2, AppleGlassStyle.move)
                macro("脂肪", totals.totalFat, targets?.fatG ?? bodyData.weightKg, AppleGlassStyle.accent)
                macro("碳水", totals.totalCarbs, targets?.carbsG ?? bodyData.weightKg * 4, AppleGlassStyle.water)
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
            nutrientLine("饮水", waterTotalL, creatineManager.waterTargetLiters, "L")
            Text(creatineManager.waterDescText).font(.footnote).foregroundStyle(AppleGlassStyle.textSecondary)
            nutrientLine("咖啡因", caffeineTotalMg + coffee, PhysiologyCalcTool.caffeineDailyMaxMg, "mg", limit: true)
            HStack {
                Text("咖啡").font(.subheadline)
                TextField("0", value: $coffeeMlInput, format: .number)
                    .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    .fitField().accessibilityLabel("咖啡毫升数")
                Text("mL")
            }
            Text("折合约 \(coffee, specifier: "%.0f") mg 咖啡因")
                .font(.footnote).foregroundStyle(AppleGlassStyle.textSecondary)
            // 【UI 01｜修正】这三项沿用现有的界面临时累计值，不将其表述为可跨设备恢复的历史数据。
            Text("钠、添加糖和咖啡因仅累计本次使用中录入的数值。")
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
            // 【UI 01｜修正】等相机演示面板完全关闭再显示估算告知，避免按固定延迟连续弹窗。
            .sheet(isPresented: $showCameraSheet, onDismiss: {
                if pendingRecognitionNotice {
                    pendingRecognitionNotice = false
                    showRecognitionComplianceAlert = true
                }
            }) { cameraPlaceholderView }
            .sheet(isPresented: $showRecognitionComplianceAlert) { recognitionCompliancePopover }
            .confirmationDialog("汇总四餐草稿？", isPresented: $confirmDailyEntry, titleVisibility: .visible) {
                Button("汇总并记录") {
                    quickAddToDailyTotal()
                    entryFeedback += 1
                    selectedMealType = nil
                    showingEntry = false
                }
            } message: {
                Text("将四餐草稿合并为一条加餐记录，原草稿保留。重复提交会重复计入。")
            }
        }
    }

    private var foodEntryCard: some View {
        VStack(spacing: 14) {
            // 食物名称 + 相机按钮
            HStack(spacing: AppleGlassStyle.spacingSM) {
                TextField("食物名称", text: $foodName)
                    .focused($editingField, equals: "食物名称")
                    .fitField()
                FitIconButton(title: "拍照识别食物（演示）", icon: "camera.fill") {
                    editingField = nil
                    showCameraSheet = true
                }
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

            // AI识别合规声明（常驻提示）
            Text("AI识别营养数值为模型估算，无法保证100%精准，仅供日常饮食记录参考")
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

            // 热量只读展示（自动计算，禁止手动编辑）
            // 热量经典换算公式：蛋白质×4 + 脂肪×9 + 碳水×4 + 膳食纤维×2 + 糖×4
            // 【拆分四餐独立数据｜改动：热量计算使用当前餐次editing变量，仅展示当前选中餐的即时热量】
            let autoKcal = editingProtein * 4 + editingFat * 9 + editingCarbs * 4 + editingFiber * 2 + editingSugar * 4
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
                    recognitionSource: nil, createdAt: Date()
                )
                mealRecords.insert(record, at: 0)
                // 【拆分四餐独立数据｜改动：叠加当前餐次的钠、咖啡因至全天总摄入】【录入面板新增钠(mg)调节控件】录入的钠、咖啡因同步叠加至全天总摄入
                sodiumTotalMg += editingSodium
                caffeineTotalMg += editingCaffeine
                // 【拆分四餐独立数据｜改动：叠加当前餐次的饮水量、糖至全天总摄入】【录入面板新增饮水量/添加糖调节控件】叠加至全天总摄入
                waterTotalL += editingWater
                addedSugarTotalG += editingSugar
                // 【本次修复｜饮水联动】单餐录入后，同步全天饮水量到共享 key（补剂页读取）
                persistDailyWaterIntake()
                // 【本次修复｜热量缺口健康语义】同步当日摄入热量到共享 key（补剂页计算实际净缺口）
                persistTodayKcalIntake()
                // 【网络层对接】持久化到本地
                if let data = try? JSONEncoder().encode(mealRecords) {
                    UserDefaults.standard.set(data, forKey: mealRecordsStorageKey)
                }
                // 【网络层对接】云端同步（静默）
                // 【删除同步修复】统一走 syncToBackend()：全量上传（携带本地 id，后端按 id upsert）+ 墓碑删除传播
                Task {
                    await syncToBackend()
                }
                resetFoodFields()
                entryFeedback += 1
                selectedMealType = nil
                showingEntry = false
            } label: {
                Label("添加到\(entryMealType.displayName)", systemImage: "checkmark")
            }
            .buttonStyle(FitPrimaryButtonStyle())
            .disabled(foodName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            Button("汇总四餐草稿并记录") { confirmDailyEntry = true }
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

    // MARK: - Camera Placeholder（预留后端食物热量识别算法对接接口）
    private var cameraPlaceholderView: some View {
        VStack(spacing: AppleGlassStyle.spacingMD) {
            Spacer()
            Image(systemName: "camera.viewfinder")
                .font(.system(size: 60))
                .foregroundColor(AppleGlassStyle.textTertiary)
            Text("拍照识别食物（演示）")
                .font(.headline).foregroundColor(AppleGlassStyle.textPrimary)
            Text("演示使用食物名称估算营养信息，不会打开相机。请在保存前核对数值。")
                .font(.subheadline).foregroundColor(AppleGlassStyle.textSecondary)
                .multilineTextAlignment(.center).padding(.horizontal, AppleGlassStyle.spacingLG)
            // 模拟识别按钮
            Button {
                performRecognition()
            } label: {
                Label("模拟拍照识别", systemImage: "camera.shutter.button.fill")
                    .font(.body.weight(.medium))
                    .foregroundStyle(AppleGlassStyle.onAction)
                    .padding(.horizontal, AppleGlassStyle.spacingLG)
                    .padding(.vertical, AppleGlassStyle.spacingSM)
                    .background(AppleGlassStyle.accent, in: RoundedRectangle(cornerRadius: AppleGlassStyle.cornerRadiusMedium))
            }
            Spacer()
            Button("关闭") { showCameraSheet = false }
                .font(.subheadline).foregroundColor(AppleGlassStyle.textTertiary)
        }
        .padding()
        .background(AppleGlassStyle.groupedBackground)
    }

    // 【解耦改动】内联食物映射逻辑迁移至 FoodRecognitionService
    // 后端识别接口适配层：拍照后图像通过接口传输至后端食物热量识别算法
    // 当前前端演示阶段使用 FoodRecognitionService 模拟识别数据
    private let foodRecognitionService = FoodRecognitionService()

    private func performRecognition() {
        Task {
            let result = await self.foodRecognitionService.recognizeFromAPI(foodName: self.foodName)
            await MainActor.run {
                guard self.showCameraSheet else { return }
                self.editingProtein = result.proteinGrams
                self.editingFat = result.fatGrams
                self.editingCarbs = result.carbsGrams
                self.editingFiber = result.fiberGrams
                self.editingSodium = result.sodiumMg
                self.editingSugar = result.sugarG
                self.kcal = result.kcal
                self.closeCameraAndShowCompliance()
            }
        }
    }

    private func closeCameraAndShowCompliance() {
        recognitionFoodName = foodName
        pendingRecognitionNotice = true
        showCameraSheet = false
    }

    // 新增食物识别合规声明弹窗：AI模型估算结果无法保证100%精准，仅作饮食参考
    private var recognitionCompliancePopover: some View {
        VStack(spacing: 0) {
            HStack(spacing: AppleGlassStyle.spacingXS) {
                Image(systemName: "info.circle").font(.caption2)
                Text(ComplianceText.alertDisclaimerPrefix).font(.caption2)
                Spacer()
            }
            .foregroundColor(AppleGlassStyle.textTertiary)
            .padding(.horizontal, AppleGlassStyle.spacingSM)
            .padding(.vertical, AppleGlassStyle.spacingXS)
            .background(AppleGlassStyle.ultraThin)

            VStack(spacing: AppleGlassStyle.spacingSM) {
                ZStack {
                    Circle().fill(Color.blue.opacity(0.1)).frame(width: 56, height: 56)
                    Image(systemName: "camera.metering.matrix").font(.title2).foregroundStyle(.blue)
                }
                Text("食物识别完成").font(.headline).foregroundColor(AppleGlassStyle.textPrimary)
                VStack(alignment: .leading, spacing: AppleGlassStyle.spacingXS) {
                    Text("\"\(recognitionFoodName)\"的营养估算值已填入表单。")
                        .font(.subheadline).foregroundColor(AppleGlassStyle.textSecondary)
                    Text("该结果为模型估算值，无法保证100%精准。蛋白质/脂肪/碳水/膳食纤维四项数值均可手动微调，热量将根据调整后的数值自动重算。")
                        .font(.subheadline).foregroundColor(AppleGlassStyle.textSecondary)
                    Text("AI识别数值仅供日常饮食记录参考，不可作为专业医疗、减脂诊疗依据。")
                        .font(.subheadline.weight(.medium)).foregroundColor(AppleGlassStyle.textTertiary)
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(AppleGlassStyle.spacingSM)
                .background(Color.blue.opacity(0.04), in: RoundedRectangle(cornerRadius: AppleGlassStyle.cornerRadiusSmall))

                Divider().padding(.horizontal, -AppleGlassStyle.spacingSM)

                Button {
                    showRecognitionComplianceAlert = false
                } label: {
                    Text("我已知晓，开始微调")
                        .font(.headline.weight(.semibold)).foregroundColor(AppleGlassStyle.onAction)
                        .frame(maxWidth: .infinity).padding(.vertical, AppleGlassStyle.spacingSM)
                        .background(AppleGlassStyle.accent, in: RoundedRectangle(cornerRadius: AppleGlassStyle.cornerRadiusMedium))
                }
            }
            .padding(AppleGlassStyle.spacingSM)
            .background(AppleGlassStyle.standard)
            .clipShape(RoundedRectangle(cornerRadius: AppleGlassStyle.cornerRadiusMedium))
        }
        .padding(.horizontal, AppleGlassStyle.spacingMD)
        .padding(.vertical, AppleGlassStyle.spacingMD)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppleGlassStyle.groupedBackground)
        .presentationDetents([.large])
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
        editingFiber = 0; kcal = 0
        editingSodium = 0; editingCaffeine = 0   // 【录入面板新增钠/咖啡因调节控件】重置录入变量
        editingWater = 0; editingSugar = 0  // 【录入面板新增饮水量/添加糖调节控件】重置录入变量
        servingAmount = 1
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
    }

    /// 获取指定餐次的已保存营养素数据，不存在时返回全零默认值
    private func getMealNutrients(_ mealType: MealType) -> MealNutrients {
        return allMealsData[mealType] ?? MealNutrients()
    }

    /// 【修复四餐存储BUG｜1.修正save/load存取逻辑 2.录入控件绑定分餐独立数据源 3.调整onChange存加载执行顺序】
    /// 将当前编辑面板的营养素数值保存至 allMealsData 中指定餐次，杜绝存入错位
    private func saveEditingNutrients(to targetMealType: MealType) {
        allMealsData[targetMealType] = MealNutrients(
            protein: editingProtein, fat: editingFat, carbs: editingCarbs,
            fiber: editingFiber, sodium: editingSodium, caffeine: editingCaffeine,
            water: editingWater, sugar: editingSugar
        )
    }

    /// 【修复四餐存储BUG｜1.修正save/load存取逻辑 2.录入控件绑定分餐独立数据源 3.调整onChange存加载执行顺序】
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
    }

    // 【拆分四餐独立数据｜修复多餐共用同一录入变量BUG｜改动：一键录入汇总四餐全部营养素总和】【新增一键录入全天总摄入按钮与逻辑】无需选择餐次，直接叠加当前录入的全部营养素至全天总摄入
    private func quickAddToDailyTotal() {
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
        let totalKcal = totalProtein * 4 + totalFat * 9 + totalCarbs * 4 + totalFiber * 2 + totalSugar * 4
        // 构建汇总记录（标记为加餐类型兜底）
        let record = MealRecordModel(
            foodName: "四餐汇总录入",
            mealType: .snack,
            proteinGrams: totalProtein, fatGrams: totalFat, carbsGrams: totalCarbs,
            dietaryFiber: totalFiber > 0 ? totalFiber : nil,
            kcal: totalKcal, servingAmount: servingAmount, servingUnit: servingUnit,
            recognitionSource: nil, createdAt: Date()
        )
        mealRecords.insert(record, at: 0)
        // 叠加四餐汇总的钠、咖啡因、饮水量、糖至全天总摄入【录入面板新增钠(mg)调节控件】叠加钠、咖啡因至全天总摄入
        sodiumTotalMg += totalSodium
        caffeineTotalMg += totalCaffeine
        // 【录入面板新增饮水量/添加糖调节控件】叠加至全天总摄入
        waterTotalL += totalWater
        addedSugarTotalG += totalSugar
        // 【本次修复｜饮水联动】四餐汇总录入后，同步全天饮水量到共享 key（补剂页读取）
        persistDailyWaterIntake()
        // 【本次修复｜热量缺口健康语义】同步当日摄入热量到共享 key（补剂页计算实际净缺口）
        persistTodayKcalIntake()
        // 【网络层对接】持久化到本地
        if let data = try? JSONEncoder().encode(mealRecords) {
            UserDefaults.standard.set(data, forKey: mealRecordsStorageKey)
        }
        // 【网络层对接】云端同步（静默）
        // 【删除同步修复】统一走 syncToBackend()：全量上传（携带本地 id，后端按 id upsert）+ 墓碑删除传播
        Task {
            await syncToBackend()
        }
        // 一键录入完成后保留四餐已录入数据，不清空各餐
    }

    // MARK: - 【删除同步修复｜饮食记录删除】确认删除：墓碑式删除
    // 本地移除 + 移入墓碑落盘，删除后立即同步：墓碑随 deleted_meal_records 上传，
    // 后端按 record_id / 幂等键删除对应行，同步成功后清空墓碑；失败保留待下次重试。
    private func confirmDeleteMeal() {
        guard let record = pendingDeleteMeal else { return }
        mealRecords.removeAll { $0.id == record.id }
        // 持久化到本地
        if let data = try? JSONEncoder().encode(mealRecords) {
            UserDefaults.standard.set(data, forKey: mealRecordsStorageKey)
        }
        var pending = loadMealPendingDeletes()
        pending.append(record)
        saveMealPendingDeletes(pending)
        // 【热量缺口健康语义】删除后刷新当日摄入共享 key（补剂页净缺口同步更新）
        persistDailyWaterIntake()
        persistTodayKcalIntake()
        pendingDeleteMeal = nil
        Task { await syncToBackend() }
    }

    // 【网络层对接】从后端 API 加载今日饮食记录
    // 【删除同步修复】映射时保留后端 record_id（打通删除/更新闭环）；recorded_at 统一按 UTC 解析
    //（后端 naive 字符串无时区，按设备本地时区解析会造成 8 小时错位，破坏幂等键与当日过滤）；
    // 拉取改为按 id 合并（后端记录 upsert 到本地、未同步记录保留），并跳过墓碑防止「复活」。
    private func loadMealsFromAPI() async {
        guard let uid = LoginUserStorage.userId, !uid.isEmpty else { return }
        do {
            let resp: MealTodayResponse = try await APIClient.shared.get("/api/meal/today?user_id=\(uid)")
            if !resp.meals.isEmpty {
                let backendRecords = resp.meals.map { item -> MealRecordModel in
                    MealRecordModel(
                        id: UUID(uuidString: item.record_id) ?? UUID(),
                        foodName: item.food_name,
                        mealType: MealType(rawValue: item.meal_type) ?? .breakfast,
                        proteinGrams: item.protein_g,
                        fatGrams: item.fat_g,
                        carbsGrams: item.carbs_g,
                        dietaryFiber: item.fiber_g,
                        kcal: item.kcal,
                        createdAt: Self.parseBackendDate(item.recorded_at)
                    )
                }
                await MainActor.run {
                    let pending = loadMealPendingDeletes()
                    var merged = mealRecords
                    for backendRecord in backendRecords {
                        if pending.contains(where: { Self.isSameRecord($0, backendRecord) }) {
                            continue
                        }
                        if let idx = merged.firstIndex(where: { Self.isSameRecord($0, backendRecord) }) {
                            merged[idx] = backendRecord
                        } else {
                            merged.append(backendRecord)
                        }
                    }
                    mealRecords = merged
                    // 缓存到本地
                    if let data = try? JSONEncoder().encode(merged) {
                        UserDefaults.standard.set(data, forKey: mealRecordsStorageKey)
                    }
                    // 【本次修复｜热量缺口健康语义】后端同步覆盖后刷新当日摄入共享 key，
                    // 避免多设备场景下补剂页净缺口计算滞后
                    persistTodayKcalIntake()
                    print("[DietView] 从后端合并 \(backendRecords.count) 条饮食记录（合并后 \(merged.count) 条）")
                }
            }
        } catch {
            print("[DietView] 后端加载饮食记录失败: \(error.localizedDescription)")
        }
    }

    // MARK: - 【删除同步修复】批量同步到后端
    /// 将全部饮食记录 + 待删除墓碑异步同步到后端 sync/batch。
    /// 上传携带本地 id（record_id），后端按 (user_id, id) upsert，前后端 id 保持一致；
    /// 墓碑随 deleted_meal_records 上传，后端按 id / 幂等键删除，同步成功后清空墓碑。
    private func syncToBackend() async {
        guard let uid = LoginUserStorage.userId, !uid.isEmpty else { return }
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
                kcal: r.kcal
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
            let _: SyncBatchResponse = try await APIClient.shared.post("/api/sync/batch", body: body)
            // 同步成功：清空墓碑（后端已执行删除），失败保留待下次重试
            await MainActor.run {
                if !loadMealPendingDeletes().isEmpty {
                    saveMealPendingDeletes([])
                }
            }
            print("[DietView] 云端同步成功: 上传 \(records.count) 条, 删除 \(deletedRecords.count) 条")
        } catch {
            print("[DietView] 云端同步失败: \(error.localizedDescription)")
        }
    }

    // MARK: - 墓碑持久化（UserDefaults，账号作用域）
    private func loadMealPendingDeletes() -> [MealRecordModel] {
        guard let data = UserDefaults.standard.data(forKey: mealPendingDeletesKey),
              let saved = try? JSONDecoder().decode([MealRecordModel].self, from: data) else {
            return []
        }
        return saved
    }

    private func saveMealPendingDeletes(_ records: [MealRecordModel]) {
        if let data = try? JSONEncoder().encode(records) {
            UserDefaults.standard.set(data, forKey: mealPendingDeletesKey)
        }
    }

    /// 判断两条记录是否为同一条：id 相同，或幂等键 (foodName, mealType, createdAt) 匹配（秒级容差，兼容本地纳秒精度 vs 后端秒精度）
    private static func isSameRecord(_ a: MealRecordModel, _ b: MealRecordModel) -> Bool {
        if a.id == b.id { return true }
        guard a.foodName == b.foodName, a.mealType == b.mealType else { return false }
        return abs(a.createdAt.timeIntervalSince(b.createdAt)) < 1.0
    }

    /// 解析后端 recorded_at（兼容 ISO8601 带时区 / 无时区两种格式），失败回退当前时间
    /// 【删除同步修复】无时区字符串（如 "2026-08-03T05:30:12"）统一按 UTC 解释，
    /// 与后端存储/同步的 recorded_at 语义一致，避免按设备本地时区解析导致时间错位。
    private static func parseBackendDate(_ raw: String) -> Date {
        let iso = ISO8601DateFormatter()
        if let d = iso.date(from: raw) { return d }
        let fallback = DateFormatter()
        fallback.locale = Locale(identifier: "en_US_POSIX")
        fallback.timeZone = TimeZone(identifier: "UTC")
        fallback.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        if let d = fallback.date(from: raw) { return d }
        return Date()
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
                if record.recognitionSource == "camera" {
                    Label("相机识别", systemImage: "camera")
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

// MARK: - Preview
#Preview {
    @Previewable @State var bodyData = BodyDataModel()
    DietView(bodyData: $bodyData)
        .environmentObject(GlobalCreatineManager.shared)
}
