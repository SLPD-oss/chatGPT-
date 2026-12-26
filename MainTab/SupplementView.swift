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

    // 【可靠性 03｜修正】当日分项由全局记录器统一发布，避免切页后各自保存旧副本。
    private var waterIntakeTodayL: Double { creatineManager.waterTotalLiters }
    @State private var writeFailed = false

    // 【UI 01｜更新】修改饮水总量时先编辑草稿，取消不会覆盖已记录值。
    @State private var editingWater = false
    @State private var waterDraft = ""
    @State private var showNotes = false

    @State private var plan: SupplementPlanMock?
    private var targets: NutritionTargets? { PhysiologyCalcTool.targets(for: bodyData) }

    private var planKey: [String] {
        [LoginUserStorage.userId ?? "", bodyData.sex.rawValue, bodyData.activityLevel.rawValue,
         String(bodyData.age), String(bodyData.weightKg), String(bodyData.heightCm),
         String(bodyData.bodyFatPercent), String(bodyData.waistCm), String(bodyData.neckCm)]
    }

    private var moduleCount: Int {
        identityVM.currentIdentity.supplementModuleCount
    }

    // MARK: - 补剂目标值（按原有规则计算）

    // 【可靠性 03｜修正】蛋白粉克数不等于蛋白克数，缺少产品标签时只累计用量。
    /// 肌酸每日推荐 (g) — 维持期 5g
    private var creatineTarget: Double { 5.0 }

    /// 维生素D3每日目标 (μg) — 20μg ≈ 800 IU
    private var vitaminD3Target: Double { 20.0 }

    /// 鱼油EPA+DHA每日目标 (mg) — min(体重*30, 2000)
    private var fishOilTarget: Double {
        min(bodyData.weightKg * 30, 2000)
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
                    if plan != nil {
                        supplementModules
                    } else {
                        ComplianceText(text: "暂无可核对的个人方案。请检查身体档案及网络，仍可手动记录。")
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Label("量化参考", systemImage: "book.closed").font(.headline)
                        Text(plan == nil ? "暂无方案" : "\(identityVM.currentIdentity.rawValue) · \(moduleCount) 项指标")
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
                guard creatineManager.update(\.separateWaterL, to: max(0, total - creatineManager.mealWaterLiters)) else {
                    writeFailed = true
                    addingWater = false
                    return
                }
                waterFeedback += 1
                addingWater = false
            }
        }
        .sensoryFeedback(.success, trigger: waterFeedback)
        .sheet(isPresented: $editingWater) { waterEditor }
        .sheet(isPresented: $showNotes) { supplementNotes }
        .onAppear {
            loadBodyDataFromStorage()
            creatineManager.reloadForCurrentAccount()
        }
        .onChange(of: day) { _, _ in
            addingWater = false
            editingWater = false
            creatineManager.reloadForCurrentAccount()
        }
        .alert("未能保存摄入量", isPresented: $writeFailed) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text("请确认日期与当前账号，稍后再试。")
        }
        // 【可靠性 03｜修正】先用当前档案生成一致目标，服务故障、旧会话或旧资料的回包不写入。
        .task(id: planKey) {
            plan = nil
            guard let current = targets else { return }
            NutritionTargetsRepository.save(current)
            let session = APIClient.shared.sessionID
            let snapshot = planKey
            let fetched = await SupplementPlanService.shared.fetchPlan(for: bodyData)
            guard !Task.isCancelled, snapshot == planKey, session == APIClient.shared.sessionID else { return }
            plan = fetched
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
                              amount: intakeBinding(\.proteinPowderG), target: 0, step: 5, unit: "g")
                Divider().padding(.leading, 52)
                supplementRow("肌酸", icon: "bolt.fill", color: AppleGlassStyle.accent,
                              amount: intakeBinding(\.creatineG), target: creatineTarget, step: 1, unit: "g")
                Divider().padding(.leading, 52)
                supplementRow("维生素 D3", icon: "sun.max.fill", color: AppleGlassStyle.amber,
                              amount: intakeBinding(\.vitaminD3Mcg), target: vitaminD3Target, step: 5, unit: "μg")
                Divider().padding(.leading, 52)
                supplementRow("鱼油", icon: "fish.fill", color: AppleGlassStyle.water,
                              amount: intakeBinding(\.fishOilMg), target: fishOilTarget, step: 250, unit: "mg")
            }
            .padding(.horizontal, 14).padding(.vertical, 4)
            .fitCard(padding: 0)
        }
    }

    private func intakeBinding(_ path: WritableKeyPath<DailyIntake, Double>) -> Binding<Double> {
        Binding(get: { creatineManager.today[keyPath: path] }, set: { value in
            if !creatineManager.update(path, to: value) { writeFailed = true }
        })
    }

    private func supplementRow(_ title: String, icon: String, color: Color,
                               amount: Binding<Double>, target: Double, step: Double, unit: String) -> some View {
        let current = amount.wrappedValue
        let increment = "\(Int(step)) \(unit)"
        let goal = target > 0 && targets != nil ? target.formatted(.number.precision(.fractionLength(0...1))) : "—"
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
                    }
                    .disabled(current <= 0)
                }
                Button {
                    amount.wrappedValue += step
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
                    Text("饮水和补剂按本地日期分别统计。单独饮水和补剂仅保存在本机，随餐饮水计入餐食。")
                }
                Section("补剂记录") {
                    Text("点加号记录一次。点「编辑」可查看每日参考量和单次记录量，或用减号撤回。")
                    Text("记录肌酸后，补剂和饮食页面会同步调整饮水参考量。")
                }
                Section("记录说明") {
                    Text("这里记录蛋白粉的重量。蛋白质和热量请按产品营养标签在饮食页录入一次。")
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
        guard let p = plan else { return [] }
        let fOil = fishOilTarget
        return [
            SupplementModule(id: "bmi", icon: "flame.fill", title: "BMI 筛查区间",
                value: String(format: "%.1f", p.bmi), unit: "kg/m²",
                note: "区间 · \(bodyData.bmiScreeningZone)"),
            SupplementModule(id: "tdee", icon: "bolt.fill", title: "TDEE 能量参考",
                value: String(format: "%.0f", p.tdeeKcal), unit: "kcal/日",
                note: "按档案活动水平估算，已含日常活动与训练"),
            SupplementModule(id: "protein", icon: "fish.fill", title: "全天总蛋白目标",
                value: String(format: "%.1f", p.proteinTargetGrams), unit: "g/日",
                note: "2.0 g/kg · 含饮食和补剂中的蛋白质"),
            SupplementModule(id: "proteinToday", icon: "cup.and.saucer.fill", title: "饮食已记蛋白",
                value: String(format: "%.1f", creatineManager.mealProtein), unit: "g",
                note: "与饮食页相同，蛋白粉请按实际蛋白含量录入"),
            SupplementModule(id: "fishOil", icon: "waveform.path.ecg", title: "鱼油参考",
                value: String(format: "%.0f", fOil), unit: "mg EPA+DHA/日",
                note: "仅作记录参考，请核对产品标签"),
            SupplementModule(id: "vd3", icon: "sun.max.fill", title: "维生素D3参考",
                value: "800", unit: "IU/日",
                note: "与记录页 20 μg 等值"),
            SupplementModule(id: "creatine", icon: "bolt.shield.fill", title: "肌酸参考",
                value: "5", unit: "g/日",
                note: "单水肌酸维持用量"),
            SupplementModule(id: "water", icon: "drop.fill", title: "水分参考",
                value: String(format: "%.2f", creatineManager.waterTargetLiters), unit: "L/日",
                note: creatineManager.waterDescText),
            SupplementModule(id: "bodyFat", icon: "scalemass.fill", title: "体脂率参考",
                value: String(format: "%.1f", p.bodyFat), unit: "%",
                note: "来自身体档案"),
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

    // 【可靠性 03｜修正】分开显示目标、已记录摄入和估算消耗，不据未完成的当天记录触发医疗风险警报。
    private var calorieDeficitCard: some View {
        let logged = creatineManager.mealKcal
        return DisclosureGroup {
            VStack(alignment: .leading, spacing: 8) {
                Text("已记录摄入 \(logged, specifier: "%.0f") 千卡")
                if let targets {
                    let expenditure = targets.dailyKcal + targets.baseDeficit
                    Text("摄入目标 \(targets.dailyKcal, specifier: "%.0f") 千卡")
                    Text("预计全天消耗 \(expenditure, specifier: "%.0f") 千卡，计划差值 \(targets.baseDeficit, specifier: "%.0f") 千卡")
                    Text("消耗估算已含日常活动与训练。未录完全天饮食前，无法据此判断实际能量缺口。")
                } else {
                    Text("当前身体档案暂时无法生成一致的成人参考值。")
                }
            }
            .font(.subheadline).padding(.top, 12)
        } label: {
            FitRow {
                Label("今日摄入进度", systemImage: "flame").font(.headline)
            } trailing: {
                if let targets {
                    let gap = targets.dailyKcal - logged
                    Text("\(gap >= 0 ? "剩余" : "超出") \(abs(gap), specifier: "%.0f") 千卡")
                        .font(.headline.monospacedDigit())
                } else {
                    Text("暂无目标").font(.headline)
                }
            }
        }
        .fitCard()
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
                    Text("其中随餐饮水 \(creatineManager.mealWaterLiters.formatted()) L。若需调低这部分，请修改饮食记录。")
                        .font(.footnote).foregroundStyle(.secondary)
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
                        guard let amount, amount.isFinite, amount >= creatineManager.mealWaterLiters else { return }
                        if !creatineManager.update(\.separateWaterL, to: amount - creatineManager.mealWaterLiters) {
                            writeFailed = true
                        }
                        editingWater = false
                    }
                    .disabled(amount.map { !$0.isFinite || $0 < creatineManager.mealWaterLiters } ?? true)
                }
            }
        }
        .presentationDetents([.medium, .large])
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
