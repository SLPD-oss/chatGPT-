import SwiftUI

//【合规红线：仅提醒不锁输入】
//【合规红线：仅健身维度描述，剔除医疗功效】
// 【UI 01｜更新】优先展示可记录的内容，再呈现能量、身体与补剂参考。

/// Tab1 量化补充 — 补剂追踪页面
/// 四个健身补剂卡片（蛋白粉/肌酸/维生素D3/鱼油）+ 身体量化参考模块
struct SupplementView: View {

    @Binding var bodyData: BodyDataModel
    // 【UI 02｜更新】今日摘要按训练记录、肌酸联动目标和现有饮水记录展示三环。
    var day = Date()
    var activity = FitActivity(records: [])
    var openProfile: () -> Void = {}
    @State private var editingSupplements = false
    @State private var addingWater = false
    @State private var waterFeedback = 0
    @StateObject private var identityVM = GlobalViewManager.shared
    // 【修复肌酸饮水单次同步BUG｜改动业务：注入全局响应式肌酸单例，替代页面本地肌酸变量】
    @EnvironmentObject var creatineManager: GlobalCreatineManager

    // 当日补剂摄入量（蛋白粉/VD3/鱼油仍为本地记录，肌酸已迁移至全局单例）
    @State private var proteinPowderG: Double = 0
    @State private var vitaminD3Mcg: Double = 0
    @State private var fishOilMg: Double = 0

    // 【UI 01｜更新】修改饮水总量时先编辑草稿，取消不会覆盖已记录值。
    @State private var editingWater = false
    @State private var waterDraft = ""
    @State private var showNotes = false

    // 【保守减脂热量计算逻辑】总热量缺口状态
    @State private var totalDeficitToday: Double = 0
    // 【本次修复｜热量缺口健康语义】实际净缺口状态（建议总缺口 − 当日饮食摄入，扣摄入）
    @State private var actualNetDeficitToday: Double = 0
    // 【本次修复｜热量缺口健康语义】当日饮食摄入热量（来自饮食页共享 key）
    @State private var todayKcalIntake: Double = 0
    @State private var showDeficitWarning: Bool = false

    // 【补剂页新增肌酸饮水量进度条】饮水追踪状态（肌酸数据已迁移至全局单例）
    @State private var waterIntakeTodayL: Double = 0

    // 【网络层对接】plan 从本地 MockDataSource 改为异步 SupplementPlanService
    // 【UI 01｜修正】接口不可用时服务会返回示例方案，在参考区明确区分。
    @State private var plan: SupplementPlanMock = SupplementPlanMock()

    // 【网络层对接】补剂摄入持久化 Key
    // 【方案A】按当前账号生成作用域 key（{baseKey}_{userId}），未登录回退原始 key
    private var supplementIntakeStorageKey: String {
        AccountScopedStore.scopedKey("saved_supplementIntake_v1")
    }
    // 【本次修复｜热量缺口健康语义】当日摄入热量共享 Key（账号作用域，与饮食页共用）
    private var dailyKcalIntakeKey: String {
        AccountScopedStore.scopedKey("dailyKcalIntake_v1")
    }

    private var moduleCount: Int {
        identityVM.currentIdentity.supplementModuleCount
    }

    // MARK: - 补剂目标值（按原有规则计算）

    /// 蛋白粉每日目标 (g) — 按体重 1.6g/kg 扣除预估天然食物蛋白后缺口
    private var proteinPowderTarget: Double {
        let total = bodyData.weightKg * 1.6
        let natural = bodyData.weightKg * 0.8  // 预估天然食物提供 0.8g/kg
        return max(total - natural, 20)
    }

    /// 肌酸每日推荐 (g) — 维持期 5g
    private var creatineTarget: Double { 5.0 }

    /// 维生素D3每日目标 (μg) — 20μg ≈ 800 IU
    private var vitaminD3Target: Double { 20.0 }

    /// 鱼油EPA+DHA每日目标 (mg) — min(体重*30, 2000)
    private var fishOilTarget: Double {
        min(bodyData.weightKg * 30, 2000)
    }

    // 【本次修复｜饮水联动】全天饮水量共享 Key（账号作用域）：
    // 与饮食页共用，补剂页录入/读取与饮食页保持一致
    private var dailyWaterIntakeKey: String {
        AccountScopedStore.scopedKey("dailyWaterIntake_v1")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                FitHeading(title: "今日摘要", date: day) {
                    Button(action: openProfile) { FitMonogram() }
                        .buttonStyle(.plain).accessibilityLabel("打开我的")
                }
                activityCard
                supplementTrackingSection
                waterActions
                ComplianceText(text: ComplianceText.supplementDisclaimer)
                calorieDeficitCard
                DisclosureGroup {
                    bodySummaryCard.padding(.top, 12)
                } label: {
                    Label("身体数据摘要", systemImage: "figure.arms.open").font(.headline)
                }
                .fitCard()
                DisclosureGroup {
                    if plan.nutritionTargets == nil {
                        ComplianceText(text: "暂未获取个人方案。下方包含示例数值，不能作为你的个人目标。")
                    }
                    supplementModules
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Label("量化参考", systemImage: "book.closed").font(.headline)
                        Text("\(identityVM.currentIdentity.rawValue) · \(moduleCount) 项指标")
                            .font(.subheadline).foregroundStyle(AppleGlassStyle.textSecondary)
                    }
                }
                .fitCard()
            }
            .fitPage()
        }
        .background(AppleGlassStyle.groupedBackground)
        // 【UI 02｜更新】只有确认后才累加，手势关闭、取消和切换杯量都不会触发保存。
        .sheet(isPresented: $addingWater) {
            WaterEntrySheet(current: waterIntakeTodayL, target: creatineManager.waterTargetLiters) { total in
                waterIntakeTodayL = total
                saveSupplementIntake()
                waterFeedback += 1
                addingWater = false
            }
        }
        .sensoryFeedback(.success, trigger: waterFeedback)
        .sheet(isPresented: $editingWater) { waterEditor }
        .sheet(isPresented: $showNotes) { supplementNotes }
        //【修复数据读取逻辑】每次进入页面从UserDefaults读取最新身体数据，与BodyDataInputView/MineView联动
        //【修复肌酸饮水单次同步BUG｜改动业务：肌酸数据已由全局单例自动管理，无需手动加载】
        .onAppear {
            loadBodyDataFromStorage()
            // 【网络层对接】从本地持久化加载补剂摄入量
            if let data = UserDefaults.standard.data(forKey: supplementIntakeStorageKey),
               let saved = try? JSONDecoder().decode(SupplementIntakeData.self, from: data) {
                proteinPowderG = saved.proteinPowderG
                vitaminD3Mcg = saved.vitaminD3Mcg
                fishOilMg = saved.fishOilMg
                waterIntakeTodayL = saved.waterIntakeTodayL
            }
            // 【本次修复｜饮水联动】以共享 key 为准覆盖本地值（饮食页录入的饮水量在此生效）
            waterIntakeTodayL = UserDefaults.standard.double(forKey: dailyWaterIntakeKey)
            refreshCalorieDeficit()
            // 【网络层对接】异步加载补剂方案（后端优先，本地降级）
            Task {
                let fetchedPlan = await SupplementPlanService.shared.fetchPlan(for: bodyData)
                // 保存 nutrition_targets 到 UserDefaults 供 DietView 使用
                if let nt = fetchedPlan.nutritionTargets {
                    let targets = NutritionTargets(
                        dailyKcal: nt.dailyKcal,
                        proteinG: nt.proteinG,
                        fatG: nt.fatG,
                        carbsG: nt.carbsG,
                        fiberG: nt.fiberG,
                        bmr: 0,
                        baseDeficit: nt.baseDeficitKcal
                    )
                    targets.saveToStorage()
                    // 【方案A】saveToStorage 兼容壳写入原始 key，这里统一走 Repository 按当前账号隔离落盘
                    NutritionTargetsRepository.save(targets)
                }
                plan = fetchedPlan
            }
        }
        .sheet(isPresented: $showDeficitWarning) {
            deficitWarningSheet
        }
    }

    // MARK: - 身体数据摘要

    private var bodySummaryCard: some View {
        VStack(alignment: .leading, spacing: AppleGlassStyle.spacingSM) {
            LazyVGrid(
                columns: [GridItem(.flexible()), GridItem(.flexible())],
                spacing: AppleGlassStyle.spacingSM
            ) {
                summaryItem("身高", "\(String(format: "%.0f", bodyData.heightCm)) cm")
                summaryItem("体重", "\(String(format: "%.1f", bodyData.weightKg)) kg")
                summaryItem("年龄", "\(bodyData.age) 岁")
                summaryItem("性别", bodyData.sex.displayName)
                summaryItem("BMI", bodyData.bmi > 0 ? String(format: "%.1f", bodyData.bmi) : "—")
                summaryItem("腰围", "\(String(format: "%.0f", bodyData.waistCm)) cm")
            }
            Divider().opacity(0.3)
            HStack(spacing: 4) {
                Image(systemName: "info.circle").font(.caption2).foregroundColor(AppleGlassStyle.textTertiary)
                Text(bodyData.waistCm > 0 && bodyData.heightCm > 0 ? bodyData.waistToHeightNote : "录入身高和腰围后可查看腰高比").font(.caption).foregroundColor(AppleGlassStyle.textSecondary)
            }
        }
    }

    // 【UI 02｜更新】小屏和大字号自动将读数放在圆环下方，保证单位与目标可读。
    private var activityCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("每日进度").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                FitIconButton(title: "圆环与补剂说明", icon: "info.circle") { showNotes = true }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) {
                    progressRings.frame(width: 164, height: 164)
                    activityValues.fixedSize(horizontal: true, vertical: false)
                }
                HStack(spacing: 12) {
                    progressRings.frame(width: 128, height: 128)
                    activityValues.fixedSize(horizontal: true, vertical: false)
                }
                VStack(spacing: 18) {
                    progressRings.frame(maxWidth: 186)
                    activityValues
                }
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 18)
        .fitCard(padding: 0)
    }

    private var progressRings: some View {
        FitActivityRings(activity: activity, water: waterIntakeTodayL,
                         waterTarget: creatineManager.waterTargetLiters, showsArrows: true)
    }

    private var activityValues: some View {
        VStack(alignment: .leading, spacing: 12) {
            activityValue("活动消耗 · 估算", value: activity.energy, target: FitActivity.energyScale,
                          unit: "千卡", color: AppleGlassStyle.move)
            activityValue(activity.hasStrength ? "训练时长 · 估算" : "训练时长", value: activity.minutes,
                          target: FitActivity.minutesScale, unit: "分钟", color: AppleGlassStyle.accent)
            activityValue(creatineManager.todayCreatineGrams > 0 ? "饮水 · 肌酸适配" : "饮水",
                          value: waterIntakeTodayL, target: creatineManager.waterTargetLiters,
                          unit: "升", color: AppleGlassStyle.water, digits: 3)
        }
    }

    private func activityValue(_ name: String, value: Double, target: Double, unit: String,
                               color: Color, digits: Int = 0) -> some View {
        let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...digits))
        return VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.footnote.weight(.semibold))
            (Text("\(value.formatted(format))/\(target.formatted(format))").font(.system(.title3, design: .rounded).bold())
             + Text(" \(unit)").font(.subheadline.bold()))
                .foregroundStyle(color).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    // 【UI 02｜更新】四项补剂放进同一张清单。平时点加号按原步长记录，编辑时可减量和查看参考值。
    private var supplementTrackingSection: some View {
        VStack(spacing: 4) {
            FitRow {
                Text("补剂记录").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            } trailing: {
                Button(editingSupplements ? "完成" : "编辑") { editingSupplements.toggle() }
                    .font(.headline).frame(minWidth: 44, minHeight: 44)
            }
            VStack(spacing: 0) {
                supplementRow("蛋白粉", icon: "takeoutbag.and.cup.and.straw.fill", color: AppleGlassStyle.move,
                              amount: $proteinPowderG, target: proteinPowderTarget, step: 5, unit: "g")
                Divider().padding(.leading, 52)
                supplementRow("肌酸", icon: "bolt.fill", color: AppleGlassStyle.accent,
                              amount: creatineBinding, target: creatineTarget, step: 1, unit: "g")
                Divider().padding(.leading, 52)
                supplementRow("维生素 D3", icon: "sun.max.fill", color: AppleGlassStyle.amber,
                              amount: $vitaminD3Mcg, target: vitaminD3Target, step: 5, unit: "μg")
                Divider().padding(.leading, 52)
                supplementRow("鱼油", icon: "fish.fill", color: AppleGlassStyle.water,
                              amount: $fishOilMg, target: fishOilTarget, step: 250, unit: "mg")
            }
            .padding(.horizontal, 14).padding(.vertical, 4)
            .fitCard(padding: 0)
        }
    }

    private var creatineBinding: Binding<Double> {
        Binding(get: { creatineManager.todayCreatineGrams }, set: { newValue in
            let delta = newValue - creatineManager.todayCreatineGrams
            if delta > 0 { creatineManager.incrementCreatine(by: delta) }
            if delta < 0 { creatineManager.decrementCreatine(by: -delta) }
        })
    }

    private func supplementRow(_ title: String, icon: String, color: Color,
                               amount: Binding<Double>, target: Double, step: Double, unit: String) -> some View {
        let current = amount.wrappedValue
        let increment = "\(Int(step)) \(unit)"
        let goal = target > 0 ? target.formatted(.number.precision(.fractionLength(0...1))) : "—"
        return FitRow {
            HStack(spacing: 12) {
                FitBadge(icon: icon, color: color)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(editingSupplements ? "\(current.formatted()) / \(goal) \(unit)" : "\(current.formatted()) \(unit)")
                        .font(.subheadline.monospacedDigit()).foregroundStyle(AppleGlassStyle.textSecondary)
                }
            }
            .accessibilityElement(children: .combine)
        } trailing: {
            HStack(spacing: 6) {
                if editingSupplements {
                    FitStepButton(label: "\(title) 减少 \(increment)", plus: false) {
                        amount.wrappedValue = max(0, amount.wrappedValue - step)
                        saveSupplementIntake()
                    }
                    .disabled(current <= 0)
                }
                Button {
                    amount.wrappedValue += step
                    saveSupplementIntake()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "plus").font(.headline)
                        if editingSupplements { Text(increment).font(.footnote.bold()) }
                    }
                    .foregroundStyle(AppleGlassStyle.accent)
                    .padding(.horizontal, 10).frame(minWidth: 34, minHeight: 34)
                    .background(AppleGlassStyle.inset, in: Capsule())
                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(title) 增加 \(increment)")
            }
        }
        .padding(.vertical, 5)
    }

    // 【UI 01｜更新】说明从小字号截断的卡片迁至可滚动面板，首屏保留免责声明。
    private var supplementNotes: some View {
        NavigationStack {
            List {
                Section("每日进度") {
                    Text("活动消耗和训练时长只汇总当天已记录的动作。力量训练按每组约 2 分钟估算，有氧训练使用录入时长。")
                    Text("\(FitActivity.energyScale, specifier: "%.0f") 千卡和 \(FitActivity.minutesScale, specifier: "%.0f") 分钟仅作圆环的显示刻度，不代表个人训练建议。")
                    Text(creatineManager.waterDescText)
                    Text("饮水和补剂保留上次记录。跨日后可用「修改总量」或「编辑」调整。")
                }
                Section("补剂记录") {
                    Text("点加号记录一次。点「编辑」可查看每日参考量和单次记录量，或用减号撤回。")
                    Text("记录肌酸后，补剂和饮食页面会同步调整饮水参考量。")
                }
                Section("记录说明") {
                    Text("蛋白粉只统计补剂，天然食物中的蛋白质在饮食页记录。")
                    Text("肌酸按克记录，页面显示维持期参考量。")
                    Text("维生素 D3 的 20 μg 相当于 800 IU。")
                    Text("鱼油按 EPA 与 DHA 的合计含量记录，不按胶囊总重量计算。")
                }
                ComplianceText(text: ComplianceText.supplementDisclaimer)
            }
            .navigationTitle("圆环与补剂说明")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("完成") { showNotes = false } }
        }
    }

    // MARK: - 补剂量化模块区域

    private var supplementModules: some View {
        ForEach(Array(buildModules().prefix(moduleCount).enumerated()), id: \.offset) { _, module in
            supplementModuleCard(module)
        }
    }

    private struct SupplementModule {
        let id: String; let icon: String; let title: String
        let value: String; let unit: String; let note: String?
    }

    private func buildModules() -> [SupplementModule] {
        let p = plan
        let fOil = fishOilTarget
        return [
            SupplementModule(id: "bmi", icon: "flame.fill", title: "BMI 筛查区间",
                value: String(format: "%.1f", p.bmi), unit: "kg/m²",
                note: plan.nutritionTargets == nil ? "示例数据" : "区间：\(bodyData.bmiScreeningZone)"),
            SupplementModule(id: "tdee", icon: "bolt.fill", title: "TDEE 能量参考",
                value: String(format: "%.0f", p.tdeeKcal), unit: "kcal/日",
                note: "活动系数 1.55 × BMR"),
            SupplementModule(id: "protein", icon: "fish.fill", title: "全天总蛋白目标",
                value: String(format: "%.1f", p.proteinTargetGrams), unit: "g/日",
                note: "1.8g/kg·含饮食+补剂"),
            SupplementModule(id: "whey", icon: "cup.and.saucer.fill", title: "乳清蛋白参考",
                value: String(format: "%.1f", p.wheyScoopsReference), unit: "勺/日",
                note: "30g/勺折算 · 饮食蛋白不足时补充"),
            SupplementModule(id: "fishOil", icon: "waveform.path.ecg", title: "鱼油参考",
                value: String(format: "%.0f", fOil), unit: "mg EPA+DHA/日",
                note: "循证文献健身安全摄入区间"),
            SupplementModule(id: "vd3", icon: "sun.max.fill", title: "维生素D3参考",
                value: "2000", unit: "IU/日",
                note: "循证运动生理文献参考摄入量"),
            SupplementModule(id: "creatine", icon: "bolt.shield.fill", title: "肌酸参考",
                value: "5", unit: "g/日",
                note: "单水肌酸维持用量"),
            SupplementModule(id: "water", icon: "drop.fill", title: "水分参考",
                value: String(format: "%.2f", p.waterLitersReference), unit: "L/日",
                note: "33 mL/kg·体重"),
            SupplementModule(id: "bodyFat", icon: "scalemass.fill", title: "体脂率参考",
                value: String(format: "%.1f", p.bodyFat), unit: "%",
                note: "U.S. Navy 公式估算"),
        ]
    }

    // 【UI 01｜修正】知识参考项没有用户完成度，用数值与来源说明代替模拟进度。
    private func supplementModuleCard(_ module: SupplementModule) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Divider().padding(.vertical, 8)
            Label(module.title, systemImage: module.icon)
                .font(.subheadline).foregroundStyle(AppleGlassStyle.textSecondary)
            Text("\(module.value) \(module.unit)").font(.title3.bold()).monospacedDigit()
            if let note = module.note {
                Text(note).font(.footnote).foregroundStyle(AppleGlassStyle.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func summaryItem(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundColor(AppleGlassStyle.textTertiary)
            Text(value).font(.body).foregroundColor(AppleGlassStyle.textPrimary)
        }
    }

    // MARK: - 【解耦改动】从 UserDefaults 直接读取迁移至 BodyDataRepository
    // 与 MineView、BodyDataInputView 共用同一 Repository 层
    private func loadBodyDataFromStorage() {
        let saved = BodyDataRepository.load()
        bodyData = saved
    }

    // MARK: - 【补剂页总缺口红色进度条】实时计算并刷新总热量缺口
    // 【解耦改动】NutritionTargets.loadFromStorage() → NutritionTargetsRepository.load()
    // 【本次修复｜热量缺口健康语义】拆分「建议总缺口（目标）」与「实际净缺口（扣摄入）」：
    // 警示基于实际净缺口（max(建议总缺口 − 当日摄入, 0)），消除"正常训练+正常饮食被误报"的问题
    private func refreshCalorieDeficit() {
        let nutritionTargets = NutritionTargetsRepository.load()
        let baseDeficit = nutritionTargets?.baseDeficit ?? 0
        let todayExercise = PhysiologyCalcTool.sumTodayTrainingConsume()
        totalDeficitToday = PhysiologyCalcTool.calcTotalCalorieDeficit(
            baseDeficit: baseDeficit, exerciseConsume: todayExercise
        )
        // 【本次修复｜热量缺口健康语义】读取当日饮食摄入（饮食页共享 key），计算实际净缺口
        todayKcalIntake = UserDefaults.standard.double(forKey: dailyKcalIntakeKey)
        actualNetDeficitToday = max(totalDeficitToday - todayKcalIntake, 0)
        // 【本次修复｜删除手动录入】警示始终基于公式计算的实际净缺口（扣摄入）
        if PhysiologyCalcTool.isDeficitOverWarningThreshold(actualNetDeficitToday) {
            showDeficitWarning = true
        }
    }

    // 【UI 01｜修正】警示只在原判断条件成立时标红，说明与计算明细按需展开。
    private var calorieDeficitCard: some View {
        let warning = PhysiologyCalcTool.isDeficitOverWarningThreshold(actualNetDeficitToday)
        return DisclosureGroup {
            VStack(alignment: .leading, spacing: 8) {
                Text("建议总缺口 \(totalDeficitToday, specifier: "%.0f") kcal")
                Text("基础缺口 \(NutritionTargetsRepository.load()?.baseDeficit ?? 0, specifier: "%.0f") kcal · 运动消耗 \(PhysiologyCalcTool.sumTodayTrainingConsume(), specifier: "%.0f") kcal")
                Text("已摄入 \(todayKcalIntake, specifier: "%.0f") kcal，扣除后为实际净缺口。")
                if warning {
                    Button("查看风险提示") { showDeficitWarning = true }.frame(minHeight: 44)
                }
            }
            .font(.subheadline).padding(.top, 12)
        } label: {
            FitRow {
                Label("实际净缺口", systemImage: warning ? "exclamationmark.triangle.fill" : "flame")
                    .font(.headline)
            } trailing: {
                Text("\(actualNetDeficitToday, specifier: "%.0f") kcal")
                    .font(.headline.monospacedDigit())
            }
            .foregroundStyle(warning ? Color.red : AppleGlassStyle.textPrimary)
        }
        .fitCard()
    }

    // MARK: - 【总热量缺口超标循证医学警示弹窗】800大卡警戒线
    private var deficitWarningSheet: some View {
        // 【UI 01｜修正】紧凑屏幕与大字模式也能滚动读完警示并关闭。
        ScrollView {
            HStack(spacing: AppleGlassStyle.spacingXS) {
                Image(systemName: "exclamationmark.triangle.fill").font(.caption2).foregroundColor(.red)
                Text("循证医学风险提示").font(.caption2).foregroundColor(.red)
                Spacer()
            }
            .padding(.horizontal, AppleGlassStyle.spacingSM)
            .padding(.vertical, AppleGlassStyle.spacingXS)
            .background(Color.red.opacity(0.06))

            VStack(spacing: AppleGlassStyle.spacingSM) {
                ZStack {
                    Circle().fill(Color.red.opacity(0.1)).frame(width: 56, height: 56)
                    Image(systemName: "exclamationmark.triangle.fill").font(.title2).foregroundStyle(.red)
                }

                Text("总热量缺口过大").font(.headline).foregroundColor(AppleGlassStyle.textPrimary)

                VStack(alignment: .leading, spacing: AppleGlassStyle.spacingXS) {
                    // 【本次修复｜热量缺口健康语义】警示基于「实际净缺口」（扣除当日饮食摄入）
                    Text("您当前实际净热量缺口（建议总缺口扣除当日饮食摄入）已超过800大卡，依据《中国超重/肥胖医学营养治疗指南》及多篇减脂循证医学研究：")
                        .font(.subheadline).foregroundColor(AppleGlassStyle.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    bulletText("长期维持过大热量缺口会降低基础代谢率（BMR），进入代谢适应期后减脂效率大幅下降")
                    bulletText("热量缺口过度会升高皮质醇水平、扰乱瘦素/饥饿素内分泌调控机制，引发平台期与体重反弹")
                    bulletText("过于激进的热量缺口容易造成肌肉流失，进一步降低代谢水平，形成恶性循环")
                    bulletText("女性过大热量缺口还可能引起月经周期紊乱、雌激素水平下降等内分泌问题")

                    Text("建议方案：「适当降低运动时长」或「小幅提高每日饮食摄入热量」，将实际净缺口控制在800大卡以内，维持长期、可持续的健康减脂节奏。")
                        .font(.subheadline.weight(.medium)).foregroundColor(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(AppleGlassStyle.spacingSM)
                .background(Color.red.opacity(0.04), in: RoundedRectangle(cornerRadius: AppleGlassStyle.cornerRadiusSmall))

                Divider().padding(.horizontal, -AppleGlassStyle.spacingSM)

                Button {
                    showDeficitWarning = false
                } label: {
                    Text("我知道了").font(.body.weight(.semibold))
                        .foregroundColor(AppleGlassStyle.onAction)
                        .frame(maxWidth: .infinity).padding(.vertical, 10)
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
        .presentationDetents([.medium, .large])
    }

    private func bulletText(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text("•").font(.subheadline).foregroundColor(.red)
            Text(text).font(.subheadline).foregroundColor(AppleGlassStyle.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // 【UI 02｜更新】新增一杯与直接修改总量分开，保留原有手动纠错入口。
    private var waterActions: some View {
        HStack(spacing: 0) {
            Button { addingWater = true } label: {
                Label("记录饮水", systemImage: "drop")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 46)
                    .contentShape(Rectangle())
            }
            Divider().frame(height: 22)
            Button {
                waterDraft = waterIntakeTodayL.formatted(.number.grouping(.never).precision(.fractionLength(0...3)))
                editingWater = true
            } label: {
                Text("修改总量").font(.subheadline.bold())
                    .padding(.horizontal, 16).frame(minHeight: 46)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("修改饮水总量")
        }
        .buttonStyle(.plain)
        .foregroundStyle(AppleGlassStyle.water)
        .background(AppleGlassStyle.water.opacity(0.15), in: RoundedRectangle(cornerRadius: 16))
    }

    private var waterEditor: some View {
        let amount = try? Double(waterDraft, format: .number, lenient: false)
        return NavigationStack {
            Form {
                Section("已饮水总量（L）") {
                    TextField("例如 1.25", text: $waterDraft).keyboardType(.decimalPad)
                    Text(creatineManager.waterDescText).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("修改饮水总量")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { editingWater = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        guard let amount, amount.isFinite, amount >= 0 else { return }
                        waterIntakeTodayL = amount
                        saveSupplementIntake()
                        editingWater = false
                    }
                    .disabled(amount.map { !$0.isFinite || $0 < 0 } ?? true)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - 【网络层对接】持久化补剂摄入量

    private func saveSupplementIntake() {
        let data = SupplementIntakeData(
            proteinPowderG: proteinPowderG,
            vitaminD3Mcg: vitaminD3Mcg,
            fishOilMg: fishOilMg,
            waterIntakeTodayL: waterIntakeTodayL
        )
        if let encoded = try? JSONEncoder().encode(data) {
            UserDefaults.standard.set(encoded, forKey: supplementIntakeStorageKey)
        }
        // 【本次修复｜饮水联动】补剂页手动录入饮水量时同步写回共享 key（饮食页读取保持一致）
        UserDefaults.standard.set(waterIntakeTodayL, forKey: dailyWaterIntakeKey)
    }
}

// 【UI 02｜更新】饮水面板只编辑毫升草稿，预览和保存共用同一个换算结果。
private struct WaterEntrySheet: View {
    let current: Double
    let target: Double
    let save: (Double) -> Void

    @State private var milliliters = 250
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize

    private var total: Double { current + Double(milliliters) / 1000 }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // 【UI 02｜修正】标题两侧留出关闭按钮宽度。较大辅助字号时杯量选择改为纵排。
                Text("记录饮水").font(.title2.bold())
                    .multilineTextAlignment(.center).padding(.horizontal, 48)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .overlay(alignment: .trailing) {
                        Button { dismiss() } label: {
                            Image(systemName: "xmark").font(.headline)
                                .foregroundStyle(AppleGlassStyle.textSecondary)
                                .frame(width: 36, height: 36)
                                .background(AppleGlassStyle.inset, in: Circle())
                                .frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .accessibilityLabel("取消记录")
                    }
                Image(systemName: "drop").font(.system(size: 48, weight: .bold))
                    .foregroundStyle(AppleGlassStyle.water).accessibilityHidden(true)
                HStack {
                    adjustButton(adding: false)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(milliliters)").font(.system(size: 46, weight: .bold, design: .rounded))
                            .foregroundStyle(AppleGlassStyle.water).monospacedDigit()
                        Text("mL").font(.title3.bold())
                    }
                    .lineLimit(1).minimumScaleFactor(0.55)
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                    adjustButton(adding: true)
                }
                let presets = textSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
                presets {
                    ForEach([150, 250, 500], id: \.self) { amount in
                        let selected = amount == milliliters
                        Button { milliliters = amount } label: {
                            Text("\(amount) mL").font(.subheadline.bold())
                                .foregroundStyle(selected ? AppleGlassStyle.onAction : AppleGlassStyle.textPrimary)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(selected ? AppleGlassStyle.water : AppleGlassStyle.inset, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("记录后 \(total.formatted(.number.precision(.fractionLength(0...3)))) / \(target.formatted()) 升")
                        .font(.subheadline.weight(.semibold)).monospacedDigit()
                    FitMeter(value: total, target: target, color: AppleGlassStyle.water)
                }
                Button("确认记录") { save(total) }
                    .buttonStyle(FitPrimaryButtonStyle(fill: AppleGlassStyle.water))
            }
            .padding(.horizontal, 20).padding(.vertical, 14)
            .frame(maxWidth: 520).frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents(textSize.isAccessibilitySize ? [.large] : [.height(438), .large])
        .presentationBackground(AppleGlassStyle.background)
        .presentationDragIndicator(.visible)
    }

    private func adjustButton(adding: Bool) -> some View {
        Button { milliliters += adding ? 50 : -50 } label: {
            Image(systemName: adding ? "plus" : "minus").font(.title2.bold())
                .frame(width: 48, height: 48).background(AppleGlassStyle.inset, in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(!adding && milliliters <= 50)
        .accessibilityLabel(adding ? "增加 50 毫升" : "减少 50 毫升")
    }
}

// MARK: - 补剂摄入持久化模型
struct SupplementIntakeData: Codable {
    let proteinPowderG: Double
    let vitaminD3Mcg: Double
    let fishOilMg: Double
    let waterIntakeTodayL: Double
}

#Preview {
    NavigationStack {
        SupplementView(bodyData: .constant(BodyDataModel()))
            .environmentObject(GlobalCreatineManager.shared)
    }
}

// 【UI 02｜更新】在 Xcode 单独检查饮水草稿与确认结果。预览只修改临时值，不读写账号数据。
#Preview("饮水录入") {
    @Previewable @State var liters = 1.5
    @Previewable @State var presented = true
    Button("已记录 \(liters.formatted()) 升 · 继续记录") { presented = true }
        .sheet(isPresented: $presented) {
            WaterEntrySheet(current: liters, target: 2.5) { value in
                liters = value
                presented = false
            }
        }
        .preferredColorScheme(.dark)
}
