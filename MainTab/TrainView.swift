import SwiftUI
import Charts

// 【本次更新】可点击直接填写数值的字段标识（时速/坡度/时长）
// 用于统一驱动「点击数值 → 弹出输入框 → 确认写入」的交互流程
enum ValueInputField: String, Identifiable {
    case treadmillSpeed   // 跑步机时速
    case treadmillSlope   // 跑步机坡度
    case durationMinutes  // 运动时长

    var id: String { rawValue }
}

// MARK: - TrainView
// Training log with strength/cardio segmented picker.
// 【UI 01｜修正】按实际同步方式提示用户，保持原有数据链路。
// //【合规红线】No real-time health monitoring or ECG-style features.
// //【合规红线】Strength/cardio recommendations are user-driven, not AI-generated.

struct TrainView: View {
    // Training type picker
    @State private var trainingType: TrainingRecordModel.TrainingType = .strength

    // Strength fields
    @State private var strengthExerciseName: String = ""
    // 【交互 04｜修正】动作名两类训练都必填。缺项可点击提交定位，保存出错时保留本次编辑。
    @FocusState private var workoutField: String?
    @State private var attemptedWorkout = false
    @State private var workoutFailure: String?
    private var actionName: EntryName { EntryName(strengthExerciseName, field: "动作名称") }
    private var noteTooLong: Bool { trainingNote.unicodeScalars.count > 4096 }
    @State private var selectedMuscleGroups: Set<MuscleGroup> = []
    @State private var strengthSets: Int = 3
    @State private var strengthReps: Int = 10
    @State private var strengthWeight: Double = 0

    // Cardio fields
    @State private var cardioDurationMinutes: Int = 30

    // Training log
    // 【UI 02｜更新】与摘要共享动作列表。周历仅今天读取补剂、饮食两页共用的饮水量。
    @Binding var trainingLog: [TrainingRecordModel]
    var day = Date()
    @EnvironmentObject private var creatineManager: GlobalCreatineManager
    // 【可靠性 03｜修正】饮水按本地日期汇总。读取旧批次期间若发生编辑，丢弃迟到的响应。
    private var currentWater: Double { creatineManager.waterTotalLiters }
    @State private var syncBusy = false
    @State private var syncFailed = false
    @State private var trainingRevision = UUID()
    @State private var medicationCheckUnavailable = false
    private var pendingKey: String { AccountScopedStore.scopedKey("trainingSyncPending_v1") }
    @State private var enteringWorkout = false
    @State private var demoSamples: [Int] = []
    // 【网络层对接】训练记录持久化 Key
    private let trainingLogStorageKey = "trainingLog_v1"
    // 【本次新增｜训练记录删除】长按删除的状态：目标记录 + 二次确认弹窗控制
    @State private var pendingDeleteTraining: TrainingRecordModel? = nil

    // 【UI 01｜更新】保存动作后给予触觉反馈，不对后台加载的记录触发。
    @State private var trainingFeedback = 0

    // Quick note
    @State private var trainingNote: String = ""

    // User weight for kcal estimation
    // 【四因素更新】体重不再硬编码 70kg，改为从身体数据读取（BodyDataRepository.saved_bodyData），
    // 使「坡度-速度-体重-时长」四因素中的体重始终沿用身体数据页录入的体重；
    // 未录入身体数据时回退 70kg 兜底，保证旧用户与演示环境计算不为 0。
    private var userWeight: Double {
        let weight = BodyDataRepository.loadOptional()?.weightKg ?? 0
        return weight > 0 ? weight : 70.0
    }

    // 新增：药物肌腱风险弹窗触发状态
    @State private var showMedicationRiskAlert: Bool = false

    // 新增：有氧训练拆分为匀速有氧/HIIT两大类
    @State private var selectedAerobicSubType: AerobicSubType = .steadyCardio
    // 新增：TFCC腕损伤风险弹窗触发状态
    @State private var showTFCCRiskAlert: Bool = false

    @State private var confirmedSubMuscles: [String] = []
    // 新增：月度训练日历视图控制状态
    @State private var showTrainingCalendar: Bool = false
    // 【睡眠联动模块】睡眠恢复监测入口控制状态（点击月亮按钮弹出睡眠恢复视图）
    @State private var showSleepRecovery: Bool = false

    // 【解耦改动】内联业务规则迁移至 WorkoutClassificationService
    private let workoutClassService = WorkoutClassificationService()
    // 【解耦改动】药物风险校验迁移至 DrugRiskService（取代 GlobalViewManager 中的方法）
    private let drugRiskService = DrugRiskService.shared

    // 新增：跑步机专属时速、坡度绑定变量，仅匀速有氧下生效
    @State private var treadmillSpeedValue: Double = 8.0
    @State private var treadmillSlopeValue: Double = 0.0
    // 【本次更新】苹果手表实时心率模拟仪表盘（纯前端 Demo，无真实设备数据）
    // 设计：Timer 每秒生成模拟心率；心率随坡度/速度上调、随运动时长缓慢漂移、叠加小幅波动。
    // 区间判定采用「累计持续 ≥15 分钟」规则，短暂冲高不计入风险统计（评审确认的技术约束）。
    @State private var simulatedHR: Int = 100          // 当前模拟心率（BPM）
    @State private var hrTimer: Timer? = nil            // 模拟心率刷新定时器
    @State private var hrElapsedSeconds: Int = 0        // 模拟监测累计秒数（自进入有氧板块起）
    @State private var hrHighZoneSeconds: Int = 0       // 累计处于 >82% HRmax 区间的秒数
    @State private var hrFatDropZoneSeconds: Int = 0    // 累计处于 73-82% HRmax 区间的秒数
    @State private var isHrMonitoring: Bool = false     // 模拟监测运行状态（进入有氧板块即启动）
    // 【本次更新】Apple Watch 心率数据授权：未授权时无法开启心率监测
    // 会话级授权（合规约束）：仅内存保存「本次 App 运行期间」的同意状态，不写入磁盘持久化，
    // App 完全退出后自动清零，下次启动需重新授权。内存标记仅避免重复弹业务弹窗，
    // 不替代系统底层权限校验（真实设备接入时每次采集仍须调用系统权限 API）。
    @State private var showHrAuthorization: Bool = false
    @State private var hrAuthorizationGranted: Bool = false
    // 【本次更新】直接填写数值的输入弹窗控制状态：
    // 记录当前可被点击输入数值的字段（nil = 无弹窗），以及输入框内文本
    @State private var valueInputTarget: ValueInputField? = nil
    @State private var valueInputText: String = ""
    // 新增：HIIT专用组数、每组运动秒、每组休息秒绑定变量，仅HIIT分类下生效
    @State private var hiitGroupCountValue: Int = 8
    @State private var hiitWorkSecondValue: Int = 30
    @State private var hiitRestSecondValue: Int = 15

    // 【网络层对接】异步从后端识别是否跑步机设备
    // 【可靠性 03｜修正】单车和椭圆机不能因为速度框有默认值而套用跑步机公式。
    private var isTreadmillDevice: Bool {
        let name = strengthExerciseName.trimmingCharacters(in: .whitespacesAndNewlines)
        if let entry = workoutCatalog.entry(named: name) { return entry.commonEquipment.contains("跑步机") }
        return name.contains("跑步机") || (classifyResult?.action_name == name &&
            classifyResult?.common_equipment.contains("跑步机") == true)
    }

    private func checkWristRisk() {
        if trainingType == .cardio, selectedAerobicSubType == .hiit,
           classifyResult?.is_high_risk_wrist == true, workoutClassService.isHighBodyFat() {
            showTFCCRiskAlert = true
        }
    }
    // 【网络层对接】存储完整动作分类结果用于展示
    @State private var classifyResult: WorkoutClassifyResponse? = nil

    // 【动作搜索】本地动作目录搜索结果 + 手动输入保护标记
    @State private var workoutSearchResults: [WorkoutCatalogEntry] = []
    // 【动作搜索】用户手动改过肌群/训练类型/有氧子类型后，自动命中不再覆盖其选择；
    // 点选目录条目（显式操作）时重置，恢复联动预选。
    @State private var userManuallyAdjusted = false
    private let workoutCatalog = WorkoutCatalogService.shared

    // 【解耦改动】AerobicSubType 已迁移至 WorkoutClassificationService，此处起别名保持 View 内调用兼容
    typealias AerobicSubType = WorkoutClassificationService.AerobicSubType

    var body: some View {
        // 【UI 02｜更新】首屏先看训练进度和今日动作。原表单在本页按需展开，保留全部风险提示入口。
        NavigationStack {
            ScrollViewReader { reader in
                ScrollView { trainingContent }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: workoutField) { _, field in
                        if attemptedWorkout, let field { reader.scrollTo(field, anchor: .center) }
                    }
            }
            .background(AppleGlassStyle.groupedBackground)
            .toolbar(.hidden, for: .navigationBar)
        }
        .sensoryFeedback(.success, trigger: trainingFeedback)
        .onChange(of: enteringWorkout) { _, open in
            if !open {
                stopHrSimulation()
                attemptedWorkout = false
                workoutField = nil
            }
        }
        .onDisappear {
            stopHrSimulation()
            demoSamples.removeAll()
        }
        .onChange(of: day) { _, _ in
            stopHrSimulation()
            hrAuthorizationGranted = false
            demoSamples.removeAll()
        }
        // 【可靠性 03｜修正】检查失败与未命中分别呈现，不把演示记录当作个人在用药物。
        .onAppear {
            let session = APIClient.shared.sessionID
            trainingLog = TrainingRecordRepository.loadAll()
            Task {
                let result = await drugRiskService.tendonRisk()
                guard session == APIClient.shared.sessionID else { return }
                medicationCheckUnavailable = result == .unavailable
                showMedicationRiskAlert = result == .matched
            }
            Task {
                guard session == APIClient.shared.sessionID else { return }
                if UserDefaults.standard.bool(forKey: pendingKey) || !TrainingRecordRepository.loadPendingDeletes().isEmpty {
                    await syncToBackend()
                }
                guard session == APIClient.shared.sessionID else { return }
                await loadTrainingFromAPI()
            }
        }
        // 新增：喹诺酮药物训练风险提示弹窗
        .sheet(isPresented: $showMedicationRiskAlert) {
            MedicationTendonRiskAlertView()
        }
        // 【可靠性 03｜修正】合并请求并核对当前动作，优先保留用户手选和本地目录的精确匹配。
        .task(id: strengthExerciseName) {
            let name = strengthExerciseName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard actionName.error == nil else { return }
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled,
                  let result = await workoutClassService.classifyFromAPI(actionName: name),
                  !Task.isCancelled, result.action_name == strengthExerciseName.trimmingCharacters(in: .whitespacesAndNewlines)
            else { return }
            classifyResult = result
            if !userManuallyAdjusted, workoutCatalog.entry(named: name) == nil,
               let type = AerobicSubType(apiValue: result.aerobic_sub_type) {
                trainingType = .cardio
                selectedAerobicSubType = type
            }
            checkWristRisk()
        }
        // 【修复原有Bug】体脂>30% + 手部承重HIIT动作 → TFCC腕损伤风险提示弹窗（纯本地，不依赖RAG）
        .sheet(isPresented: $showTFCCRiskAlert) {
            TFCCWristRiskAlertView()
        }
        // 新增：月度训练日历视图，读取本地全部历史训练记录按日期分组渲染
        .sheet(isPresented: $showTrainingCalendar) {
            CalendarTrainingView(trainingRecords: trainingLog)
        }
        // 【睡眠联动模块】睡眠恢复监测 + 智能训练适配视图（纯前端概念 Demo）
        .sheet(isPresented: $showSleepRecovery) {
            SleepRecoveryView()
        }
        // 【本次更新】数值直接填写输入弹窗（时速/坡度/时长共用）
        .sheet(item: $valueInputTarget) { _ in
            valueInputSheet
        }
        // 【本次更新】Apple Watch 心率数据授权请求页：同意后才可开启实时心率监测
        .sheet(isPresented: $showHrAuthorization) {
            hrAuthorizationSheet
        }
        // 【交互 04｜修正】明确区分本机未保存和已保存但待同步。
        .alert("未能记录训练", isPresented: Binding(
            get: { workoutFailure != nil },
            set: { if !$0 { workoutFailure = nil } }
        )) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text(workoutFailure ?? "")
        }
        // 【本次新增｜训练记录删除】长按删除二次确认弹窗
        .alert("删除这条训练记录？", isPresented: Binding(
            get: { pendingDeleteTraining != nil },
            set: { if !$0 { pendingDeleteTraining = nil } }
        )) {
            Button("删除", role: .destructive) { confirmDeleteTraining() }
            Button("取消", role: .cancel) { pendingDeleteTraining = nil }
        } message: {
            Text("删除后该记录将从今日训练记录与日历中移除，此操作不可撤销。")
        }
    }

    // 【交互 04｜修正】长表单提交时把缺少的字段滚到可见区域。
    private var trainingContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            FitHeading(title: "训练", date: nil) {
                FitIconButton(title: "训练日历", icon: "calendar") { showTrainingCalendar = true }
                FitIconButton(title: "睡眠恢复", icon: "moon") { showSleepRecovery = true }
            }
            Button { showTrainingCalendar = true } label: {
                TrainingWeekView(records: trainingLog, day: day, water: currentWater,
                                 waterTarget: creatineManager.waterTargetLiters)
            }
            .buttonStyle(.plain)
            .accessibilityHint("打开月度训练日历")
            trainingSummary
            if medicationCheckUnavailable {
                Label("用药检查暂不可用，本次未完成核对。", systemImage: "exclamationmark.circle")
                    .font(.footnote).foregroundStyle(AppleGlassStyle.amber)
            }
            if syncFailed {
                Button("训练记录待同步，点此重试") { Task { await syncToBackend() } }
                    .font(.footnote)
            }
            if enteringWorkout {
                FitRow {
                    Text("记录训练").font(.title2.bold())
                } trailing: {
                    Button("收起") { enteringWorkout = false }
                        .frame(minWidth: 44, minHeight: 44)
                }
                trainingTypePicker
                trainingInputCard
                quickLogButton
            } else {
                Button { enteringWorkout = true } label: {
                    Label("记录训练", systemImage: "plus")
                }
                .buttonStyle(FitPrimaryButtonStyle())
            }
            trainingLogSection
            bottomDisclaimer
        }
        .fitPage()
    }

    // 【UI 02｜更新】只汇总今天的动作。没有心率样本时展示实际记录时间分布，不绘制虚构的心率曲线。
    private var trainingSummary: some View {
        let records = todayTrainingLog
        let activity = FitActivity(records: records)
        let cardio = records.contains { $0.trainingType == .cardio }
        let label = activity.hasStrength && cardio ? "混合训练" : records.first?.trainingType.rawValue ?? "今日训练"
        return VStack(alignment: .leading, spacing: 12) {
            Label(label, systemImage: cardio ? "figure.run" : "figure.strengthtraining.traditional")
                .font(.title2.bold())
                .foregroundStyle(AppleGlassStyle.accent)
            FitRow {
                Text("\(activity.minutes, specifier: "%.0f") 分钟")
                    .foregroundStyle(AppleGlassStyle.accent)
            } trailing: {
                Text("\(activity.energy, specifier: "%.0f") 千卡")
                    .foregroundStyle(AppleGlassStyle.move)
            }
            .font(.system(.title, design: .rounded).bold())
            .monospacedDigit()
            if !demoSamples.isEmpty && hrAuthorizationGranted && trainingType == .cardio {
                DemoHeartStrip(samples: demoSamples)
            } else if activity.energy > 0 {
                Text("估算消耗 · 按记录时间").font(.footnote).foregroundStyle(AppleGlassStyle.textSecondary)
                FitHourlyEnergy(hours: FitHourlyEnergy.buckets(records.map { ($0.createdAt, $0.estimatedKcal) }),
                                color: AppleGlassStyle.move, label: "估算消耗")
            }
            if activity.hasStrength {
                Text("力量训练时长按每组约 2 分钟估算。")
                    .font(.footnote).foregroundStyle(AppleGlassStyle.textSecondary)
            }
        }
        .fitCard()
    }

    // MARK: - Training Type Picker
    private var trainingTypePicker: some View {
        // 【动作搜索】中间 Binding：仅用户手动切换时置位手动调整标记（程序联动直接写 trainingType，不触发）
        Picker("训练类型", selection: Binding(
            get: { trainingType },
            set: { newValue in
                trainingType = newValue
                userManuallyAdjusted = true
            }
        )) {
            ForEach(TrainingRecordModel.TrainingType.allCases, id: \.self) { type in
                Text(type.rawValue).tag(type)
            }
        }
        .pickerStyle(.segmented)
        .onAppear {
            if trainingType == .cardio && hrAuthorizationGranted { startHrSimulation() }
        }
        // 【本次更新】训练类型切换时启停模拟心率监测：选中有氧即请求开启（未授权先弹授权页），切回力量即停止
        .onChange(of: trainingType) { _, newType in
            if newType == .cardio {
                requestHrMonitoring()
            } else {
                stopHrSimulation()
            }
        }
    }

    // MARK: - Training Input Card
    private var trainingInputCard: some View {
        VStack(spacing: 16) {
            // Exercise name
            VStack(alignment: .leading, spacing: AppleGlassStyle.spacingXS) {
                Text("动作名称（必填）").font(.headline)

                // 新增有氧子分类切换控件，区分匀速有氧、HIIT间歇训练
                if trainingType == .cardio {
                    // 【动作搜索】中间 Binding：仅用户手动切换时置位手动调整标记（程序联动直接写 selectedAerobicSubType，不触发）
                    Picker("有氧类型", selection: Binding(
                        get: { selectedAerobicSubType },
                        set: { newValue in
                            selectedAerobicSubType = newValue
                            userManuallyAdjusted = true
                        }
                    )) {
                        ForEach(AerobicSubType.allCases, id: \.self) { subType in
                            Text(subType.rawValue).tag(subType)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.bottom, AppleGlassStyle.spacingXS)
                    .onChange(of: selectedAerobicSubType) { _, _ in checkWristRisk() }
                }

                TextField(
                    trainingType == .strength ? "如：杠铃卧推" : "如：跑步机",
                    text: $strengthExerciseName
                )
                .textFieldStyle(.plain)
                .padding(.leading, 28)
                .overlay(alignment: .leading) {
                    Image(systemName: "magnifyingglass").foregroundStyle(AppleGlassStyle.textSecondary)
                        .allowsHitTesting(false)
                }
                .fitField()
                .focused($workoutField, equals: "动作名称")
                .accessibilityLabel("动作名称，必填")
                .id("动作名称")
                // 监听输入动作名称，自动匹配关键词库识别有氧分类，识别错误用户可手动切换分类
                .onChange(of: strengthExerciseName) { _, newValue in
                    classifyResult = nil
                    // 【动作搜索】实时本地目录搜索：命中显示浮层并可联动预选；未命中隐藏浮层、保留手动输入
                    let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.isEmpty {
                        workoutSearchResults = []
                        userManuallyAdjusted = false
                    } else {
                        let matches = workoutCatalog.search(keyword: trimmed)
                        // 精确命中：收起列表并应用联动预选（不强制改写输入框，避免打断输入）
                        if let exact = workoutCatalog.entry(named: trimmed) {
                            workoutSearchResults = []
                            if !userManuallyAdjusted { applyEntryPreselection(exact, switchType: true) }
                        } else {
                            workoutSearchResults = matches
                            // 模糊命中：自动应用首个匹配项的轻量预选（不打断输入，尊重手动调整）
                            if let first = matches.first, !userManuallyAdjusted {
                                autoApplyEntry(first)
                            }
                        }
                    }
                }
            }

            if attemptedWorkout, let problem = actionName.error {
                Label(problem, systemImage: "exclamationmark.circle")
                    .font(.footnote).foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if actionName.value.isEmpty { quickExercises }

            // 【动作搜索】液态玻璃浮层列表（未命中时不显示，保留手动输入兜底）
            if !workoutSearchResults.isEmpty {
                workoutSearchOverlay
            }

            // 【网络层对接】展示动作分类完整信息
            if let result = classifyResult, !strengthExerciseName.isEmpty {
                HStack(spacing: 10) {
                    if !result.primary_muscle_group.isEmpty {
                        Label(result.primary_muscle_group, systemImage: "figure.strengthtraining.traditional")
                            .font(.caption2)
                            .foregroundStyle(AppleGlassStyle.textSecondary)
                    }
                    if result.estimated_kcal_per_min > 0 {
                        Label("\(String(format: "%.1f", result.estimated_kcal_per_min)) kcal/分", systemImage: "flame")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                    if !result.difficulty.isEmpty {
                        Label(result.difficulty, systemImage: "chart.bar")
                            .font(.caption2)
                            .foregroundStyle(result.difficulty == "beginner" ? .green : result.difficulty == "intermediate" ? .orange : .red)
                    }
                    Spacer()
                }
                .padding(.top, 2)
                .padding(.horizontal, 4)
            }

            // Muscle group chips (strength only)
            if trainingType == .strength {
                muscleGroupChips
            }

            // Strength-specific fields
            if trainingType == .strength {
                strengthFields
            } else {
                cardioFields
            }

            TextField("备注（选填）", text: $trainingNote, axis: .vertical)
                .focused($workoutField, equals: "备注")
                .lineLimit(1...4)
                .fitField()
                .id("备注")
        }
        .fitCard()
    }

    // 【交互 04｜更新】快捷选择走现有动作目录的点选逻辑，自定义动作仍能直接录入。
    private var quickExercises: some View {
        let names = trainingType == .strength ? ["深蹲", "杠铃卧推", "硬拉"] :
            (selectedAerobicSubType == .hiit ? ["跳绳", "登山跑", "波比跳"] : ["慢跑", "跑步机", "椭圆机"])
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(names, id: \.self) { name in
                    if let entry = workoutCatalog.entry(named: name) {
                        Button {
                            workoutField = nil
                            selectWorkoutEntry(entry)
                        } label: {
                            Text(name).font(.subheadline.bold())
                                .foregroundStyle(AppleGlassStyle.accent)
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                .background(AppleGlassStyle.inset, in: Capsule())
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("选择动作，\(name)")
                    }
                }
            }
        }
    }

    // MARK: - 【动作搜索】目录浮层与联动预选

    /// 液态玻璃浮层列表：点选条目回填名称 + 完整联动预选（切换分段器/预选肌群/有氧子类型）
    private var workoutSearchOverlay: some View {
        VStack(spacing: 0) {
            ForEach(Array(workoutSearchResults.enumerated()), id: \.element.id) { index, entry in
                Button {
                    selectWorkoutEntry(entry)
                } label: {
                    HStack(spacing: AppleGlassStyle.spacingSM) {
                        Image(systemName: entry.systemImage)
                            .font(.caption)
                            .foregroundColor(entry.isStrength ? .orange : .teal)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.name)
                                .font(.body.weight(.medium))
                                .foregroundColor(AppleGlassStyle.textPrimary)
                            if !entry.aliases.isEmpty {
                                Text(entry.aliases.prefix(2).joined(separator: " / "))
                                    .font(.caption2)
                                    .foregroundColor(AppleGlassStyle.textTertiary)
                            }
                        }
                        Spacer()
                        Text(entry.isStrength ? entry.primaryMuscleGroup : (entry.aerobicSubType == "HIIT高强度间歇" ? "HIIT" : "有氧"))
                            .font(.caption2.weight(.medium))
                            .foregroundColor(entry.isStrength ? .orange : .teal)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background((entry.isStrength ? Color.orange : Color.teal).opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                    }
                    .padding(.vertical, AppleGlassStyle.spacingXS)
                    .padding(.horizontal, AppleGlassStyle.spacingSM)
                }
                .buttonStyle(.plain)
                if index < workoutSearchResults.count - 1 {
                    Divider().opacity(0.3).padding(.leading, AppleGlassStyle.spacingMD)
                }
            }
        }
        .background(
            AppleGlassStyle.ultraThin,
            in: RoundedRectangle(cornerRadius: AppleGlassStyle.cornerRadiusLarge)
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppleGlassStyle.cornerRadiusLarge)
                .strokeBorder(AppleGlassStyle.textTertiary.opacity(0.25), lineWidth: 0.5)
                // 描边不拦截列表项点击
                .allowsHitTesting(false)
        )
        .shadow(color: .black.opacity(0.06), radius: 12, y: 4)
        .padding(.vertical, AppleGlassStyle.spacingXS)
    }

    /// 自动命中（输入过程中）：轻量预选，不强制改写输入框、不切换训练类型分段器。
    /// 尊重手动调整标记：用户手动改过肌群/类型/子类型后不再覆盖。
    private func autoApplyEntry(_ entry: WorkoutCatalogEntry) {
        guard !userManuallyAdjusted else { return }
        applyEntryPreselection(entry, switchType: false)
    }

    /// 点选目录条目（显式操作）：回填标准名称 + 完整联动（切换分段器 + 预选肌群/有氧子类型）。
    private func selectWorkoutEntry(_ entry: WorkoutCatalogEntry) {
        strengthExerciseName = entry.name
        workoutSearchResults = []
        userManuallyAdjusted = false
        applyEntryPreselection(entry, switchType: true)
    }

    /// 应用目录条目的联动预选：
    /// - switchType=true（点选）：按条目类型切换力量/有氧分段器
    /// - 力量条目：预选主肌群 + 细分肌群；有氧条目：预选匀速/HIIT 子类型
    private func applyEntryPreselection(_ entry: WorkoutCatalogEntry, switchType: Bool) {
        if switchType {
            trainingType = entry.isStrength ? .strength : .cardio
        }
        if entry.isStrength {
            if let group = MuscleGroup(rawValue: entry.primaryMuscleGroup) {
                selectedMuscleGroups = [group]
            }
            confirmedSubMuscles = entry.subMuscles
        } else if let subType = AerobicSubType(rawValue: entry.aerobicSubType) {
            selectedAerobicSubType = subType
        }
    }

    // 【UI 01｜修正】用原生长按菜单替换固定坐标拖拽，取消时不再误选第一项。
    // 轻点可多选一级肌群，细分支持逐项勾选和取消，保留手动调整优先级。
    private var muscleGroupChips: some View {
        VStack(alignment: .leading, spacing: 10) {
            FitRow {
                Text("目标肌群").font(.subheadline.bold())
            } trailing: {
                Text("多选 · 长按选细分").font(.footnote).foregroundStyle(AppleGlassStyle.textSecondary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 60), spacing: 8)], spacing: 8) {
                ForEach(MuscleGroup.allCases) { group in
                    muscleChip(group)
                }
            }
            if !confirmedSubMuscles.isEmpty {
                Text(confirmedSubMuscles.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(AppleGlassStyle.accent)
                Button("清空肌群选择") {
                    userManuallyAdjusted = true
                    selectedMuscleGroups.removeAll()
                    confirmedSubMuscles.removeAll()
                }
                .font(.subheadline).frame(minHeight: 44)
            }
        }
    }

    private func muscleChip(_ group: MuscleGroup) -> some View {
        let selected = selectedMuscleGroups.contains(group)
        let options = workoutClassService.muscleSubGroupMap[group] ?? []
        return Button {
            userManuallyAdjusted = true
            if selected {
                selectedMuscleGroups.remove(group)
                confirmedSubMuscles.removeAll { options.contains($0) }
            } else {
                selectedMuscleGroups.insert(group)
            }
        } label: {
            Text(group.rawValue).font(.subheadline.weight(selected ? .bold : .medium))
                .foregroundStyle(selected ? AppleGlassStyle.onAction : AppleGlassStyle.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(selected ? AppleGlassStyle.action : AppleGlassStyle.inset,
                            in: RoundedRectangle(cornerRadius: 13))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .contextMenu {
            ForEach(options, id: \.self) { option in
                Button {
                    userManuallyAdjusted = true
                    if confirmedSubMuscles.contains(option) {
                        confirmedSubMuscles.removeAll { $0 == option }
                    } else {
                        selectedMuscleGroups.insert(group)
                        confirmedSubMuscles.append(option)
                    }
                } label: {
                    Label(option, systemImage: confirmedSubMuscles.contains(option) ? "checkmark" : "plus")
                }
            }
        }
    }

    // MARK: - Strength Fields (sets/reps/weight steppers)
    // 【本次更新】沿用 stepperRowTappable 组件；target 传 nil 表示数值不可点击（保持原交互）
    private var strengthFields: some View {
        VStack(spacing: 8) {
            stepperRowTappable(icon: "repeat", label: "组数", value: $strengthSets, range: 0...20, color: .orange, target: nil)
            Divider()
            stepperRowTappable(icon: "arrow.triangle.merge", label: "次数", value: $strengthReps, range: 0...50, color: .green, target: nil)
            Divider()
            stepperRowTappable(
                icon: "scalemass",
                label: "重量 (kg)",
                value: Binding(get: { Int(strengthWeight) }, set: { strengthWeight = Double($0) }),
                range: 0...500,
                color: .blue,
                target: nil
            )
        }

    }

    // MARK: - Cardio Fields（根据有氧分类动态切换展示对应录入字段）
    private var cardioFields: some View {
        VStack(spacing: AppleGlassStyle.spacingSM) {
            // 固定保留：总时长输入（【本次更新】数值可点击直接填写）
            stepperRowTappable(
                icon: "timer",
                label: "时长 (分钟)",
                value: $cardioDurationMinutes,
                range: 0...300,
                color: .teal,
                target: .durationMinutes
            )

            // 匀速有氧：跑步机模式需要「坡度+速度」两因素参与热量计算，始终展示录入（不再依赖后端识别）
            // 【本次更新】时速支持 0.1 小数步进 + 点击直接填写；坡度支持点击直接填写
            if selectedAerobicSubType == .steadyCardio && isTreadmillDevice {
                Divider()
                stepperRowDouble(
                    icon: "speedometer",
                    label: "跑步机时速 (km/h)",
                    value: $treadmillSpeedValue,
                    range: 0...20,
                    step: 0.1,
                    color: .blue,
                    target: .treadmillSpeed
                )
                Divider()
                stepperRowDouble(
                    icon: "arrow.up.forward",
                    label: "跑步机坡度 (%)",
                    value: $treadmillSlopeValue,
                    range: 0...15,
                    step: 1.0,
                    color: .orange,
                    target: .treadmillSlope
                )
            }

            // HIIT高强度间歇：新增组数、运动秒、休息秒三组输入控件（【本次更新】沿用新组件，target nil 保持原交互）
            if selectedAerobicSubType == .hiit {
                Divider()
                stepperRowTappable(icon: "repeat.circle.fill", label: "组数", value: $hiitGroupCountValue, range: 1...30, color: .purple, target: nil)
                Divider()
                stepperRowTappable(icon: "bolt.fill", label: "每组运动 (秒)", value: $hiitWorkSecondValue, range: 5...180, color: .red, target: nil)
                Divider()
                stepperRowTappable(icon: "pause.circle.fill", label: "每组休息 (秒)", value: $hiitRestSecondValue, range: 5...120, color: .mint, target: nil)
            }

            Divider()
            HStack {
                Image(systemName: "flame.fill")
                    .foregroundStyle(.orange)
                Text("估算消耗")
                    .font(.subheadline)
                    .foregroundStyle(AppleGlassStyle.textSecondary)
                Spacer()
                Text(String(format: "%.0f kcal", estimatedCardioKcal))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppleGlassStyle.textPrimary)
            }

            // 【本次更新】苹果手表实时心率模拟仪表盘（匀速有氧板块核心新增）
            // 展示模拟心率 + 三档区间色带 + 两级告警（提示级 OR / 警示级 AND）
            heartRateDashboard

            // 【四因素更新】匀速跑步机时展示公式计算明细，直观呈现坡度-速度-体重-时长四因素影响
            if selectedAerobicSubType == .steadyCardio && isTreadmillDevice && treadmillSpeedValue > 0 {
                Text("ACSM 公式 · 速度 \(String(format: "%.1f", treadmillSpeedValue)) km/h · 坡度 \(String(format: "%.0f", treadmillSlopeValue))% · 体重 \(String(format: "%.0f", userWeight)) kg · 时长 \(cardioDurationMinutes) min")
                    .font(.caption2)
                    .foregroundStyle(AppleGlassStyle.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }

    }

    // MARK: - 【本次更新】苹果手表实时心率模拟仪表盘（匀速有氧板块）
    // 设计：未授权时显示「授权请求入口」占位卡片；授权通过后显示完整环形仪表。
    // 环形仪表展示模拟心率与 HRMax%，下方三档区间色带（<73% 安全 / 73-82% 脂肪占比下降 / >82% 糖原快速消耗警戒）。
    // 模拟数据仅作功能演示，不接入真实设备；心率按「年龄估算 HRmax（220-年龄）」归一化。
    @ViewBuilder
    private var heartRateDashboard: some View {
        if hrAuthorizationGranted {
            heartRateDashboardFull
        } else {
            // 未授权占位：请求 Apple Watch 心率数据入口（拒绝则无法开启监测）
            VStack(spacing: AppleGlassStyle.spacingSM) {
                HStack {
                    Label("心率演示", systemImage: "heart.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.pink)
                    Spacer()
                    Text("未开启")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(AppleGlassStyle.textTertiary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(AppleGlassStyle.ultraThin, in: RoundedRectangle(cornerRadius: 6))
                }
                HStack(spacing: AppleGlassStyle.spacingSM) {
                    Image(systemName: "applewatch")
                        .font(.system(size: 34))
                        .foregroundStyle(AppleGlassStyle.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("体验模拟心率")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AppleGlassStyle.textPrimary)
                        Text("使用模拟数据，不读取 Apple Watch。")
                            .font(.caption2)
                            .foregroundStyle(AppleGlassStyle.textTertiary)
                    }
                    Spacer()
                }
                Button {
                    requestHrMonitoring()
                } label: {
                    Text("开启心率演示")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AppleGlassStyle.onAction)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, AppleGlassStyle.spacingSM)
                        .background(AppleGlassStyle.accent, in: RoundedRectangle(cornerRadius: AppleGlassStyle.cornerRadiusMedium))
                }
                .buttonStyle(.plain)
            }
            .padding(AppleGlassStyle.spacingSM)
            .background(Color(.systemFill).opacity(0.08), in: RoundedRectangle(cornerRadius: AppleGlassStyle.cornerRadiusSmall))
        }
    }

    /// 授权通过后的完整心率仪表盘（纵向流式排版，适合竖屏快速浏览）
    /// 结构：标题 → 大心率数字（居中）→ 三档横向进度条（含累计计时）→ 备注 → 告警条
    private var heartRateDashboardFull: some View {
        VStack(spacing: AppleGlassStyle.spacingSM) {
            // 1. 标题行：仪表盘名 + 模拟状态徽标（模块最顶部）
            HStack {
                Label("心率演示", systemImage: "heart.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.pink)
                Spacer()
                Text("模拟数据")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(AppleGlassStyle.textTertiary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(AppleGlassStyle.ultraThin, in: RoundedRectangle(cornerRadius: 6))
            }

            // 2. 巨大心率数字（标题正下方，居中展示）
            VStack(spacing: 2) {
                Text("\(simulatedHR)")
                    .font(.system(size: 72, weight: .bold, design: .rounded))
                    .foregroundStyle(AppleGlassStyle.textPrimary)
                    .monospacedDigit()
                Text("BPM · \(Int(hrPercentOfMax * 100))% HRmax")
                    .font(.subheadline)
                    .foregroundStyle(AppleGlassStyle.textSecondary)
            }
            .frame(maxWidth: .infinity)

            // 3. 三档心率分区：横向进度条（大数字正下方），每档右侧附累计计时
            VStack(spacing: 8) {
                hrZoneProgressRow(
                    color: .green,
                    name: "低区间 <73%",
                    minutes: hrSafeZoneText,
                    isActive: hrZoneColor == .green
                )
                hrZoneProgressRow(
                    color: .orange,
                    name: "中区间 73-82%",
                    minutes: "\(hrFatDropZoneSeconds / 60) 分",
                    isActive: hrZoneColor == .orange
                )
                hrZoneProgressRow(
                    color: .red,
                    name: "高区间 >82%",
                    minutes: "\(hrHighZoneSeconds / 60) 分",
                    isActive: hrZoneColor == .red
                )
            }

            // 4. 累计总时长
            Text("累计 \(hrElapsedSeconds / 60) 分 \(hrElapsedSeconds % 60) 秒")
                .font(.caption2)
                .foregroundStyle(AppleGlassStyle.textTertiary)
                .frame(maxWidth: .infinity, alignment: .trailing)

            // 5. 底部备注（常驻小字）
            Text("仅累计本次演示的模拟样本，不计入真实训练。")
                .font(.caption2)
                .foregroundStyle(AppleGlassStyle.textTertiary)
                .frame(maxWidth: .infinity, alignment: .leading)


        }
        .padding(AppleGlassStyle.spacingSM)
        .background(Color(.systemFill).opacity(0.08), in: RoundedRectangle(cornerRadius: AppleGlassStyle.cornerRadiusSmall))
    }

    /// 横向心率分区进度条：名称 + 当前区间高亮横条 + 区间累计计时
    /// 设计：仅当当前心率处于该区间时横条填充对应颜色（快速瞟一眼即可定位当前分区），
    /// 累计计时紧随其后；字段与颜色保持原逻辑不变。
    private func hrZoneProgressRow(color: Color, name: String, minutes: String, isActive: Bool) -> some View {
        VStack(spacing: 4) {
            HStack {
                Text(name)
                    .font(.caption2)
                    .foregroundStyle(AppleGlassStyle.textSecondary)
                Spacer()
                Text(minutes)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(color)
                    .monospacedDigit()
            }
            // 横向进度条：底槽 + 激活区间填充
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(AppleGlassStyle.ultraThin)
                        .frame(height: 6)
                    Capsule()
                        .fill(color.opacity(isActive ? 0.9 : 0.25))
                        .frame(width: isActive ? geo.size.width : 0, height: 6)
                        .animation(.easeInOut(duration: 0.3), value: isActive)
                }
            }
            .frame(height: 6)
        }
    }

    // MARK: - 心率计算与判定（评审确认的三档分界 + 15 分钟累计规则）

    /// 年龄估算最大心率 HRmax = 220 - 年龄（身体数据中的年龄，默认 25）
    private var hrMax: Int {
        let age = BodyDataRepository.loadOptional()?.age ?? 25
        return max(120, 220 - age)
    }

    /// 当前心率占 HRmax 的比例（0-1）
    private var hrPercentOfMax: Double {
        Double(simulatedHR) / Double(hrMax)
    }

    /// 心率环进度（0-1，按 60%-100% HRmax 映射到环）
    private var hrProgress: CGFloat {
        let pct = hrPercentOfMax
        let clamped = min(max(pct - 0.6, 0), 0.4) / 0.4
        return CGFloat(clamped)
    }

    /// 当前心率所在区间颜色：<73% 绿 / 73-82% 橙 / >82% 红
    private var hrZoneColor: Color {
        let pct = hrPercentOfMax
        if pct > 0.82 { return .red }
        if pct >= 0.73 { return .orange }
        return .green
    }

    /// 安全区累计展示（<73% 的分钟数，由总时长扣除高区累计）
    private var hrSafeZoneText: String {
        let safeSeconds = max(0, hrElapsedSeconds - hrFatDropZoneSeconds - hrHighZoneSeconds)
        return "\(safeSeconds / 60) 分"
    }

    // 【可靠性 03｜修正】模拟样本只能用于演示，不能用计划时长或尚未记完的饮食触发个人风险建议。
    // MARK: - 模拟心率 Timer 生命周期

    /// 请求开启心率监测：未授权时先弹 Apple Watch 心率授权请求页，同意后启动模拟监测
    /// 拒绝授权 → 无法开启（不启动监测、不显示仪表盘）
    private func requestHrMonitoring() {
        guard !isHrMonitoring else { return }
        // 授权门禁：未授权 → 弹出授权请求页；已授权 → 直接启动
        guard hrAuthorizationGranted else {
            showHrAuthorization = true
            return
        }
        startHrSimulation()
    }

    /// 启动模拟心率监测（仅授权通过后调用）
    private func startHrSimulation() {
        guard !isHrMonitoring else { return }
        // 【可靠性 03｜修正】每次演示独立计数，停止后不沿用上一场的高区间。
        hrElapsedSeconds = 0
        hrFatDropZoneSeconds = 0
        hrHighZoneSeconds = 0
        isHrMonitoring = true
        demoSamples.removeAll(keepingCapacity: true)
        simulatedHR = 95 + Int.random(in: -5...10)
        hrTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
            tickHrSimulation()
        }
    }

    /// 授权请求页「同意」回调：持久化授权状态 → 启动模拟监测 → 关闭请求页
    private func grantHrAuthorization() {
        hrAuthorizationGranted = true
        showHrAuthorization = false
        startHrSimulation()
    }

    /// 授权请求页「拒绝」回调：关闭请求页，不启动监测（用户可在仪表盘占位处再次请求）
    private func denyHrAuthorization() {
        showHrAuthorization = false
    }

    /// 停止模拟心率监测（离开有氧板块时调用）
    private func stopHrSimulation() {
        hrTimer?.invalidate()
        hrTimer = nil
        isHrMonitoring = false
    }

    /// 每秒模拟心率推进：随坡度/速度上调基线、随时间缓慢漂移、叠加小幅波动
    private func tickHrSimulation() {
        guard isHrMonitoring else { return }
        hrElapsedSeconds += 1

        // 基线心率 = 静息 + 运动增量：坡度×2.2 + 速度×3.5（模拟负荷），限幅 60-190
        let intensityBoost = isTreadmillDevice ? treadmillSlopeValue * 2.2 + treadmillSpeedValue * 3.5 : 25.0
        let drift = Double(hrElapsedSeconds % 240) * 0.02   // 4 分钟周期的缓慢漂移
        let noise = Double.random(in: -3...3)               // 小幅随机波动
        let target = 60.0 + intensityBoost + drift + noise
        simulatedHR = Int(min(max(target, 60), 190))
        // 【UI 02｜更新】仅保留本次演示的最近 30 个样本，绘图用，不进入记录与同步请求。
        demoSamples.append(simulatedHR)
        if demoSamples.count > 30 { demoSamples.removeFirst() }

        // 区间累计（仅在有氧板块内统计）
        let pct = hrPercentOfMax
        if pct > 0.82 {
            hrHighZoneSeconds += 1
        } else if pct >= 0.73 {
            hrFatDropZoneSeconds += 1
        }
    }

    // 【四因素更新】匀速跑步机预估消耗（UI 实时显示用）
    // 坡度-速度-体重-时长四因素共同影响；速度未录入（<=0）时回退原固定系数估算，兼容椭圆机/单车等场景
    private var estimatedCardioKcal: Double {
        if selectedAerobicSubType == .steadyCardio && isTreadmillDevice && treadmillSpeedValue > 0 {
            // ACSM 四因素公式：速度、坡度、体重、时长
            return PhysiologyCalcTool.calcTreadmillKcal(
                speedKmh: treadmillSpeedValue,
                gradePct: treadmillSlopeValue,
                weightKg: userWeight,
                durationMinutes: cardioDurationMinutes
            )
        }
        // 非跑步机场景（HIIT/未录入速度）：保持原有 0.15 kcal/kg/min 估算
        return Double(cardioDurationMinutes) * 0.15 * userWeight
    }

    // 【四因素更新】保存训练记录时的估算热量（与 UI 显示保持一致）
    // 力量：组数×2 分钟 × 0.1 × 体重；匀速跑步机：ACSM 四因素公式；其余有氧：0.15 × 体重 × 分钟
    private var estimatedKcalForSaving: Double {
        if trainingType == .strength {
            return TrainingRecordModel.estimatedKcal(
                strengthMinutes: strengthSets * 2,
                cardioMinutes: 0,
                weightKg: userWeight
            )
        }
        if selectedAerobicSubType == .steadyCardio && isTreadmillDevice && treadmillSpeedValue > 0 {
            return PhysiologyCalcTool.calcTreadmillKcal(
                speedKmh: treadmillSpeedValue,
                gradePct: treadmillSlopeValue,
                weightKg: userWeight,
                durationMinutes: cardioDurationMinutes
            )
        }
        return TrainingRecordModel.estimatedKcal(
            strengthMinutes: 0,
            cardioMinutes: cardioDurationMinutes,
            weightKg: userWeight
        )
    }

    // 新增：Double值绑定适配器已由 stepperRowDouble 组件取代（直接绑定 Double 变量），原 Int 适配器删除

    // 【UI 01｜更新】训练与饮食共用大热区控件；保留步长、边界及有氧数值点按输入。
    private func stepperRowTappable(
        icon: String, label: String, value: Binding<Int>,
        range: ClosedRange<Int>, color: Color, target: ValueInputField?
    ) -> some View {
        trainingCounter(label, icon: icon, color: color, text: String(value.wrappedValue), target: target,
                        canDecrease: value.wrappedValue > range.lowerBound,
                        canIncrease: value.wrappedValue < range.upperBound,
                        decrease: { value.wrappedValue = max(range.lowerBound, value.wrappedValue - 1) },
                        increase: { value.wrappedValue = min(range.upperBound, value.wrappedValue + 1) })
    }

    private func stepperRowDouble(
        icon: String, label: String, value: Binding<Double>,
        range: ClosedRange<Double>, step: Double, color: Color, target: ValueInputField
    ) -> some View {
        trainingCounter(label, icon: icon, color: color, text: String(format: "%.1f", value.wrappedValue), target: target,
                        canDecrease: value.wrappedValue > range.lowerBound,
                        canIncrease: value.wrappedValue < range.upperBound,
                        decrease: { value.wrappedValue = max(range.lowerBound, value.wrappedValue - step) },
                        increase: { value.wrappedValue = min(range.upperBound, value.wrappedValue + step) })
    }

    private func trainingCounter(_ label: String, icon: String, color: Color, text: String, target: ValueInputField?,
                                 canDecrease: Bool, canIncrease: Bool,
                                 decrease: @escaping () -> Void, increase: @escaping () -> Void) -> some View {
        FitRow {
            HStack(spacing: 6) {
                Image(systemName: icon).foregroundStyle(color).frame(width: 22)
                Text(label).font(.subheadline)
            }
        } trailing: {
            HStack(spacing: 4) {
                FitStepButton(label: "减少\(label)", plus: false, action: decrease).disabled(!canDecrease)
                if let target {
                    Button {
                        valueInputText = text
                        valueInputTarget = target
                    } label: {
                        Text(text).underline().frame(minWidth: 52, minHeight: 44)
                    }
                    .accessibilityLabel("修改\(label)，当前\(text)")
                } else {
                    Text(text).frame(minWidth: 52)
                }
                FitStepButton(label: "增加\(label)", plus: true, action: increase).disabled(!canIncrease)
            }
            .font(.headline.monospacedDigit())
        }
    }

    // MARK: - 【本次更新】Apple Watch 心率数据授权请求页
    // 同意 → 持久化授权并启动模拟心率监测；拒绝 → 关闭且无法开启监测（不启动、不显示仪表盘）
    private var hrAuthorizationSheet: some View {
        // 【UI 01｜修正】风险与权限说明允许滚动，避免确认按钮在小屏被截断。
        ScrollView {
            // 顶部免责声明条（复用项目统一规范）
            HStack(spacing: AppleGlassStyle.spacingXS) {
                Image(systemName: "info.circle").font(.caption2)
                Text(ComplianceText.alertDisclaimerPrefix).font(.caption2)
                Spacer()
            }
            .foregroundColor(AppleGlassStyle.textTertiary)
            .padding(.horizontal, AppleGlassStyle.spacingSM)
            .padding(.vertical, AppleGlassStyle.spacingXS)
            .background(AppleGlassStyle.ultraThin)

            VStack(spacing: AppleGlassStyle.spacingMD) {
                // 苹果手表图标 + 标题
                Image(systemName: "applewatch")
                    .font(.system(size: 48))
                    .foregroundStyle(AppleGlassStyle.accent)
                    .padding(.top, AppleGlassStyle.spacingMD)
                Text("开启模拟心率演示？")
                    .font(.headline)
                    .foregroundColor(AppleGlassStyle.textPrimary)

                // 用途说明（含会话级授权与合规约束，保守表述）
                VStack(alignment: .leading, spacing: 6) {
                    Text("本次演示使用模拟数据，不会读取 Apple Watch。选择仅在本次使用期间有效，完全退出应用后清除。拒绝不影响记录训练。")
                        .font(.caption)
                        .foregroundColor(AppleGlassStyle.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("• 展示模拟心率和各区间累计时间。")
                        .font(.caption)
                        .foregroundColor(AppleGlassStyle.textSecondary)
                    Text("• 模拟数值仅用于预览，不用于判断运动安全或身体恢复程度。")
                        .font(.caption)
                        .foregroundColor(AppleGlassStyle.textSecondary)
                    Text("• 当前为功能演示数据，不接入真实设备；后续接入真实设备时每次采集仍须通过系统底层权限校验")
                        .font(.caption)
                        .foregroundColor(AppleGlassStyle.textTertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(Color(.systemFill).opacity(0.15), in: RoundedRectangle(cornerRadius: AppleGlassStyle.cornerRadiusSmall))

                Text("【合规声明】心率监测与风险提示仅作健身参考，不构成医疗诊疗意见，不能替代执业医师或注册营养师的当面建议。【仅供参考，不做诊疗意见】")
                    .font(.caption2)
                    .foregroundColor(AppleGlassStyle.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)

                Divider()
                    .padding(.horizontal, -AppleGlassStyle.spacingSM)

                // 同意 / 拒绝
                HStack(spacing: 0) {
                    Button {
                        denyHrAuthorization()
                    } label: {
                        Text("拒绝").fontWeight(.medium).frame(maxWidth: .infinity)
                    }
                    .foregroundColor(AppleGlassStyle.textSecondary)

                    Rectangle().fill(AppleGlassStyle.textTertiary).frame(width: 0.5, height: 24)

                    Button {
                        grantHrAuthorization()
                    } label: {
                        Text("同意并开启").fontWeight(.semibold).frame(maxWidth: .infinity)
                    }
                    .foregroundColor(AppleGlassStyle.accent)
                }
                .padding(.bottom, AppleGlassStyle.spacingSM)
            }
            .padding(.horizontal, AppleGlassStyle.spacingMD)
            .background(AppleGlassStyle.standard)
            .clipShape(RoundedRectangle(cornerRadius: AppleGlassStyle.cornerRadiusMedium))
        }
        .padding(.horizontal, AppleGlassStyle.spacingMD)
        .padding(.vertical, AppleGlassStyle.spacingMD)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppleGlassStyle.groupedBackground)
        .presentationDetents([.large])
    }

    // MARK: - 数值直接填写输入弹窗（时速/坡度/时长共用）
    // 【本次更新】点击数值文字后弹出：TextField 键盘输入 → 确认写入目标字段（含范围校验）
    private var valueInputSheet: some View {
        // 【UI 01｜修正】键盘弹出时允许滚动数值表单。
        ScrollView {
            ComplianceText(text: ComplianceText.alertDisclaimerPrefix)
            VStack(spacing: AppleGlassStyle.spacingSM) {
                Text(valueInputSheetTitle)
                    .font(.headline)
                    .foregroundColor(AppleGlassStyle.textPrimary)

                // 数值输入框：数字键盘，自动聚焦便于直接填写
                TextField("请输入数值", text: $valueInputText)
                    .keyboardType(.decimalPad)
                    .textFieldStyle(.plain)
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .padding(.vertical, AppleGlassStyle.spacingSM)
                    .background(Color(.systemFill).opacity(0.25), in: RoundedRectangle(cornerRadius: AppleGlassStyle.cornerRadiusSmall))
                    .padding(.horizontal, AppleGlassStyle.spacingMD)

                Text(valueInputHint)
                    .font(.caption2)
                    .foregroundColor(AppleGlassStyle.textTertiary)

                Divider()
                    .padding(.horizontal, -AppleGlassStyle.spacingSM)

                HStack(spacing: 0) {
                    // 取消：关闭弹窗，不写入
                    Button {
                        valueInputTarget = nil
                    } label: {
                        Text("取消")
                            .fontWeight(.medium)
                            .frame(maxWidth: .infinity)
                    }
                    .foregroundColor(AppleGlassStyle.textSecondary)

                    Rectangle()
                        .fill(AppleGlassStyle.textTertiary)
                        .frame(width: 0.5, height: 24)

                    // 确认：解析输入并写入对应字段（含范围校验，非法输入自动忽略）
                    Button {
                        confirmValueInput()
                    } label: {
                        Text("确认")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                    }
                    .foregroundColor(AppleGlassStyle.accent)
                }
                .padding(.top, AppleGlassStyle.spacingXS)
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

    /// 输入弹窗标题（按当前目标字段区分）
    private var valueInputSheetTitle: String {
        switch valueInputTarget {
        case .treadmillSpeed:  return "填写跑步机时速"
        case .treadmillSlope:  return "填写跑步机坡度"
        case .durationMinutes: return "填写运动时长"
        case nil:              return "填写数值"
        }
    }

    /// 输入弹窗提示（按当前目标字段区分）
    private var valueInputHint: String {
        switch valueInputTarget {
        case .treadmillSpeed:  return "范围 0-20 km/h，支持 1 位小数（如 8.5）"
        case .treadmillSlope:  return "范围 0-15%"
        case .durationMinutes: return "范围 0-300 分钟"
        case nil:              return ""
        }
    }

    /// 确认输入：解析文本 → 范围校验 → 写入对应字段 → 关闭弹窗
    private func confirmValueInput() {
        guard let target = valueInputTarget else { return }
        // 解析输入文本为数值（失败则忽略本次输入，保持原值）
        guard let parsed = Double(valueInputText.replacingOccurrences(of: "，", with: ".")) else {
            valueInputTarget = nil
            return
        }
        switch target {
        case .treadmillSpeed:
            // 时速：范围 0-20，保留 1 位小数
            if (0...20).contains(parsed) {
                treadmillSpeedValue = (parsed * 10).rounded() / 10
            }
        case .treadmillSlope:
            // 坡度：范围 0-15
            if (0...15).contains(parsed) {
                treadmillSlopeValue = parsed
            }
        case .durationMinutes:
            // 时长：范围 0-300，取整分钟
            if (0...300).contains(parsed) {
                cardioDurationMinutes = Int(parsed)
            }
        }
        valueInputTarget = nil
    }

    // 【交互 04｜修正】主按钮始终可用，点击时定位到缺项，不提交空白名称。
    private var quickLogButton: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let issue = actionName.error {
                Label(issue, systemImage: "info.circle")
                    .font(.footnote).foregroundStyle(AppleGlassStyle.textSecondary)
            } else if noteTooLong {
                Text("备注不能超过 4096 个字符。").font(.footnote).foregroundStyle(.red)
            }
            Button(action: submitWorkout) {
                Label("记录本次训练", systemImage: "checkmark")
            }
            .buttonStyle(FitPrimaryButtonStyle())
            .accessibilityHint(Text(actionName.error ?? "保存到今日动作"))
        }
    }

    private func submitWorkout() {
        guard enteringWorkout else { return }
        attemptedWorkout = true
        guard actionName.error == nil else {
            workoutField = "动作名称"
            return
        }
        guard !noteTooLong else {
            workoutField = "备注"
            return
        }
        workoutField = nil
        guard APIClient.shared.sessionID != nil else {
            workoutFailure = "当前登录状态不可用，请检查登录状态后重试。"
            return
        }
        // 根据分类自动判断写入对应差异化字段
        // 【可靠性 03｜修正】器械匹配才写跑步机参数，力量时长按每组约两分钟统一估算。
        let isTreadmill = trainingType == .cardio && selectedAerobicSubType == .steadyCardio && isTreadmillDevice && treadmillSpeedValue > 0
        let isHiit = trainingType == .cardio && selectedAerobicSubType == .hiit

        let record = TrainingRecordModel(
            exerciseName: actionName.value,
            trainingType: trainingType,
            muscleGroups: trainingType == .strength ? selectedMuscleGroups : [],
            sets: trainingType == .strength ? strengthSets : 0,
            reps: trainingType == .strength ? strengthReps : 0,
            weightKg: trainingType == .strength ? strengthWeight : 0,
            durationMinutes: trainingType == .strength ? strengthSets * 2 : cardioDurationMinutes,
            estimatedKcal: estimatedKcalForSaving,
            notes: trainingNote,
            createdAt: Date(),
            // 新增：根据分类写入差异化参数
            treadmillSpeed: isTreadmill ? treadmillSpeedValue : nil,
            treadmillSlope: isTreadmill ? treadmillSlopeValue : nil,
            hiitGroupCount: isHiit ? hiitGroupCountValue : nil,
            hiitWorkSecond: isHiit ? hiitWorkSecondValue : nil,
            hiitRestSecond: isHiit ? hiitRestSecondValue : nil,
            targetSubMuscleGroups: trainingType == .strength && !confirmedSubMuscles.isEmpty ? confirmedSubMuscles : nil
        )
        // 【交互 04｜修正】只有本机成功写入后才刷新今日动作、同步、收起表单并反馈成功。
        let updated = [record] + trainingLog
        guard TrainingRecordRepository.saveAll(updated) else {
            workoutFailure = "本机未能保存，表单已保留。请检查设备空间和本机训练记录后重试。"
            return
        }
        trainingLog = updated
        markTrainingChanged()
        queueSync()
        resetInputFields()
        workoutSearchResults = []
        userManuallyAdjusted = false
        enteringWorkout = false
        trainingFeedback += 1
    }

    // MARK: - Training Log Section
    // 【本次更新】训练记录板块仅展示「当天」的训练记录：
    // 底层 trainingLog 仍保存全部历史（日历/云端同步不受影响），
    // 此板块通过 todayTrainingLog 过滤，只显示当日记录，实现"只记录当天训练"的产品要求。
    private var trainingLogSection: some View {
        let records = todayTrainingLog
        return VStack(alignment: .leading, spacing: 12) {
            FitRow {
                Text("今日动作").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            } trailing: {
                Text("\(records.count) 项").font(.subheadline).foregroundStyle(AppleGlassStyle.textSecondary)
            }
            if records.isEmpty {
                FitEmptyState(icon: "dumbbell", title: "今天还没有训练记录", detail: "点「记录训练」添加力量或有氧动作。")
            } else {
                VStack(spacing: 0) {
                    ForEach(records) { record in
                        if record.id != records.first?.id { Divider().padding(.leading, 52) }
                        TrainingLogRow(record: record)
                            .contextMenu {
                                Button(role: .destructive) { pendingDeleteTraining = record } label: {
                                    Label("删除此记录", systemImage: "trash")
                                }
                            }
                    }
                }
                .padding(.horizontal, 14).fitCard(padding: 0)
            }
        }
    }

    // MARK: - 【删除同步修复｜训练记录删除】确认删除：墓碑式删除
    // 本地移除 + 移入墓碑落盘（TrainingRecordRepository.delete），删除后立即同步：
    // 墓碑随 deleted_training_records 上传，后端按 record_id / 幂等键删除对应行，
    // 同步成功后清空墓碑；同步失败时墓碑保留，下次同步重试删除。
    private func confirmDeleteTraining() {
        guard let record = pendingDeleteTraining else { return }
        trainingLog.removeAll { $0.id == record.id }
        // 【解耦改动】TrainingRecordStorage → TrainingRecordRepository
        TrainingRecordRepository.delete(record)
        markTrainingChanged()
        pendingDeleteTraining = nil
        queueSync()
    }

    // MARK: - 当日训练记录过滤
    /// 从全部训练记录中筛出「今天」的记录（按日历日比较，非24小时滚动窗口），
    /// 用于训练记录板块只展示当天数据；日历板块仍使用全量 trainingLog。
    private var todayTrainingLog: [TrainingRecordModel] {
        let calendar = Calendar.current
        return trainingLog.filter { calendar.isDate($0.createdAt, inSameDayAs: day) }
    }

    // MARK: - Bottom Disclaimer
    private var bottomDisclaimer: some View {
        ComplianceText(text: "训练数据仅作个人记录，保存在本机并随账号同步至服务器。本应用不提供个性化训练计划或健康指导。")
    }

    // MARK: - Helpers
    private func resetInputFields() {
        strengthExerciseName = ""
        selectedMuscleGroups = []
        strengthSets = 3
        strengthReps = 10
        strengthWeight = 0
        cardioDurationMinutes = 30
        trainingNote = ""
        // 新增：重置有氧差异化字段为默认值
        treadmillSpeedValue = 8.0
        treadmillSlopeValue = 0.0
        hiitGroupCountValue = 8
        hiitWorkSecondValue = 30
        hiitRestSecondValue = 15
        // 新增：重置二级细分肌群选择
        confirmedSubMuscles = []
    }
    // 【网络层对接】从后端 API 加载训练记录
    // 【删除同步修复】映射时保留后端 record_id（打通删除/更新闭环）；recorded_at 统一按 UTC 解析
    //（后端 naive 字符串无时区，按设备本地时区解析会造成 8 小时错位，破坏幂等键与「今日」过滤）；
    // 拉取改为按 id 合并（后端记录 upsert 到本地、未同步记录保留），并跳过墓碑防止「复活」。
    @MainActor
    private func loadTrainingFromAPI() async {
        guard let uid = LoginUserStorage.userId, let session = APIClient.shared.sessionID,
              !syncBusy, !UserDefaults.standard.bool(forKey: pendingKey) else { return }
        let revision = trainingRevision
        do {
            let response: TrainingHistoryResponse = try await APIClient.shared.get("/api/training/history?user_id=\(uid)&days=3660")
            guard uid == LoginUserStorage.userId, session == APIClient.shared.sessionID,
                  revision == trainingRevision, !syncBusy else { return }
            let deleted = Set(response.deleted_ids ?? []).union(TrainingRecordRepository.loadPendingDeletes().map(\.id))
            var merged = trainingLog.filter { !deleted.contains($0.id) }
            for item in response.records {
                guard let id = UUID(uuidString: item.record_id), !deleted.contains(id),
                      let date = Self.parseBackendDate(item.recorded_at) else { continue }
                let index = merged.firstIndex { $0.id == id }
                let detail = item.details ?? index.map { TrainingDetails(merged[$0]) }
                let type = TrainingRecordModel.TrainingType(rawValue: item.training_type)
                    ?? (item.training_type == "cardio" ? .cardio : .strength)
                let record = TrainingRecordModel(
                    id: id, exerciseName: item.exercise_name, trainingType: type,
                    muscleGroups: detail?.muscleGroups ?? [], sets: item.sets, reps: item.reps,
                    weightKg: item.weight_kg, durationMinutes: type == .strength ? item.sets * 2 : item.duration_minutes,
                    estimatedKcal: item.estimated_kcal, notes: detail?.notes ?? "", createdAt: date,
                    treadmillSpeed: detail?.treadmillSpeed, treadmillSlope: detail?.treadmillSlope,
                    hiitGroupCount: detail?.hiitGroupCount, hiitWorkSecond: detail?.hiitWorkSecond,
                    hiitRestSecond: detail?.hiitRestSecond, targetSubMuscleGroups: detail?.targetSubMuscleGroups
                )
                if let index { merged[index] = record } else { merged.append(record) }
            }
            trainingLog = merged.sorted { $0.createdAt > $1.createdAt }
            TrainingRecordRepository.saveAll(trainingLog)
        } catch {
            // 读取失败不替换本机历史。
        }
    }

    private func markTrainingChanged() {
        trainingRevision = UUID()
        UserDefaults.standard.set(true, forKey: pendingKey)
    }

    private func queueSync() {
        let session = APIClient.shared.sessionID
        Task {
            guard session == APIClient.shared.sessionID else { return }
            await syncToBackend()
        }
    }

    // 【可靠性 03｜修正】同账号串行提交，每次只移除服务器明确确认的 ID。
    @MainActor
    private func syncToBackend() async {
        guard !syncBusy, let uid = LoginUserStorage.userId, let session = APIClient.shared.sessionID else { return }
        syncBusy = true
        defer { syncBusy = false }
        repeat {
            let revision = trainingRevision
            do {
                let response = try await uploadTraining(uid: uid)
                guard uid == LoginUserStorage.userId, session == APIClient.shared.sessionID else { return }
                let done = response.deletedIDs("training")
                let obsolete = response.obsoleteIDs("training")
                if !obsolete.isEmpty {
                    trainingLog.removeAll { obsolete.contains($0.id) }
                    TrainingRecordRepository.saveAll(trainingLog)
                }
                let left = TrainingRecordRepository.loadPendingDeletes().filter { !done.contains($0.id) }
                TrainingRecordRepository.savePendingDeletes(left)
                guard revision == trainingRevision else { continue }
                syncFailed = !left.isEmpty
                UserDefaults.standard.set(syncFailed, forKey: pendingKey)
                return
            } catch {
                guard session == APIClient.shared.sessionID else { return }
                syncFailed = true
                return
            }
        } while true
    }

    private func uploadTraining(uid: String) async throws -> SyncBatchResponse {
        let records = trainingLog
        let pending = TrainingRecordRepository.loadPendingDeletes()
        let syncRecords = records.map { r -> TrainingSyncRecord in
            TrainingSyncRecord(
                record_id: r.id.uuidString,
                recorded_at: Self.formatSyncDate(r.createdAt),
                exercise_name: r.exerciseName,
                training_type: r.trainingType.rawValue,
                sets: r.sets,
                reps: r.reps,
                weight_kg: r.weightKg,
                // 【可靠性 03｜修正】修正旧力量记录从有氧表单继承的时长。
                duration_minutes: r.trainingType == .strength ? r.sets * 2 : r.durationMinutes,
                estimated_kcal: r.estimatedKcal,
                details: TrainingDetails(r)
            )
        }
        let deletedRecords = pending.map { r -> DeletedTrainingSyncRecord in
            DeletedTrainingSyncRecord(
                record_id: r.id.uuidString,
                exercise_name: r.exerciseName,
                recorded_at: Self.formatSyncDate(r.createdAt)
            )
        }
        let body = SyncBatchRequest(
            sync_mode: "full",
            user_id: uid,
            body_data: [],
            meal_records: [],
            training_records: syncRecords,
            drug_records: [],
            deleted_drug_records: [],
            deleted_meal_records: [],
            deleted_training_records: deletedRecords,
            clear_all_drugs: false,
            supplement_records: [],
            sleep_records: []
        )
        return try await APIClient.shared.post("/api/sync/batch", body: body)
    }

    /// 解析后端 recorded_at（兼容 ISO8601 带时区 / 无时区两种格式），失败时跳过该条
    /// 【删除同步修复】无时区字符串（如 "2026-08-03T05:30:12"）统一按 UTC 解释，
    /// 与后端存储/同步的 recorded_at 语义一致，避免按设备本地时区解析导致时间错位。
    private static func parseBackendDate(_ raw: String) -> Date? {
        let iso = ISO8601DateFormatter()
        if let d = iso.date(from: raw) { return d }
        let fallback = DateFormatter()
        fallback.locale = Locale(identifier: "en_US_POSIX")
        fallback.timeZone = TimeZone(identifier: "UTC")
        fallback.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        if let d = fallback.date(from: raw) { return d }
        return nil
    }

    /// 序列化同步时间戳：ISO8601 秒精度（与后端解析保持一致，保证幂等键秒级可比）
    private static func formatSyncDate(_ date: Date) -> String {
        ISO8601DateFormatter().string(from: date)
    }
}

// MARK: - TrainingLogRow
struct TrainingLogRow: View {
    let record: TrainingRecordModel

    // 【UI 02｜更新】按动作紧凑排列，保留时间、负重、细分肌群和备注。
    var body: some View {
        let strength = record.trainingType == .strength
        return VStack(alignment: .leading, spacing: 5) {
            FitRow {
                HStack(spacing: 12) {
                    FitBadge(icon: strength ? "dumbbell.fill" : "figure.run", color: AppleGlassStyle.accent)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(record.exerciseName).font(.headline)
                        Text("\(record.createdAt, style: .time) · \(record.estimatedKcal, specifier: "%.0f") 千卡")
                            .font(.caption).foregroundStyle(AppleGlassStyle.textSecondary)
                    }
                }
            } trailing: {
                VStack(alignment: .trailing, spacing: 3) {
                    if strength {
                        Text("\(record.sets) 组 × \(record.reps) 次")
                        if record.weightKg > 0 { Text("\(record.weightKg.formatted()) kg").font(.caption) }
                    } else {
                        Text("\(record.durationMinutes) 分钟")
                    }
                }
                .font(.subheadline.weight(.medium)).foregroundStyle(AppleGlassStyle.textSecondary)
            }
            if !record.muscleGroups.isEmpty {
                Text(record.muscleGroups.map(\.displayName).sorted().joined(separator: " · "))
                    .font(.footnote).foregroundStyle(AppleGlassStyle.accent)
            }
            if let subs = record.targetSubMuscleGroups, !subs.isEmpty {
                Text("细分：\(subs.joined(separator: " · "))").font(.footnote)
            }
            if !record.notes.isEmpty {
                Text(record.notes).font(.footnote).foregroundStyle(AppleGlassStyle.textSecondary)
            }
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Preview

// MARK: - 新增：喹诺酮药物训练肌腱风险提示弹窗
// 复用项目统一AppleGlassStyle样式规范，仅做风险告知，不拦截训练操作
// 远期兼容：后端第一套「药物↔训练RAG库」上线后可直接替换文案内容，视图结构保持不变

struct MedicationTendonRiskAlertView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        // 【UI 01｜修正】风险与权限说明允许滚动，避免确认按钮在小屏被截断。
        ScrollView {
            // 顶部免责声明条（复用CommonAlert.h 统一规范）
            HStack(spacing: AppleGlassStyle.spacingXS) {
                Image(systemName: "info.circle")
                    .font(.caption2)
                Text(ComplianceText.alertDisclaimerPrefix)
                    .font(.caption2)
                Spacer()
            }
            .foregroundColor(AppleGlassStyle.textTertiary)
            .padding(.horizontal, AppleGlassStyle.spacingSM)
            .padding(.vertical, AppleGlassStyle.spacingXS)
            .background(AppleGlassStyle.ultraThin)

            // 主体内容卡片
            VStack(spacing: AppleGlassStyle.spacingSM) {
                // 图标
                ZStack {
                    Circle()
                        .fill(Color.orange.opacity(0.12))
                        .frame(width: 56, height: 56)
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.title2)
                        .foregroundStyle(.orange)
                }

                // 标题
                Text("肌腱损伤风险提示")
                    .font(.headline)
                    .foregroundColor(AppleGlassStyle.textPrimary)

                // 风险说明正文
                VStack(alignment: .leading, spacing: AppleGlassStyle.spacingXS) {
                    Text("系统检测到您当前正在服用喹诺酮类抗生素（如左氧氟沙星、莫西沙星等）。")
                        .font(.subheadline)
                        .foregroundColor(AppleGlassStyle.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Text("该类药物在部分用药人群中与肌腱炎、肌腱撕裂的运动损伤风险上升存在关联（依据 FDA 喹诺酮类安全警告），高强度抗阻训练可能进一步加重此类风险。")
                        .font(.subheadline)
                        .foregroundColor(AppleGlassStyle.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Text("建议：暂时降低大重量推拉抗阻训练负荷，减少高强度负重动作，待药物停用后逐步恢复原有训练强度。")
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(AppleGlassStyle.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(AppleGlassStyle.spacingSM)
                .background(Color.orange.opacity(0.06), in: RoundedRectangle(cornerRadius: AppleGlassStyle.cornerRadiusSmall))

                Divider()
                    .padding(.horizontal, -AppleGlassStyle.spacingSM)

                // 关闭按钮（仅做告知，不拦截训练操作）
                Button {
                    dismiss()
                } label: {
                    Text("我已知晓")
                        .font(.headline.weight(.semibold))
                        .foregroundColor(AppleGlassStyle.onAction)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, AppleGlassStyle.spacingSM)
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
}

// MARK: - TFCC腕关节损伤风险提示弹窗（纯本地判断，不依赖RAG）
// 触发条件：体脂率>30% + 平板支撑/登山跑手部承重HIIT动作
// 弹窗仅作风险告知，不拦截训练保存
// 复用AppleGlassStyle统一UI规范

struct TFCCWristRiskAlertView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        // 【UI 01｜修正】风险与权限说明允许滚动，避免确认按钮在小屏被截断。
        ScrollView {
            // 顶部免责声明条
            HStack(spacing: AppleGlassStyle.spacingXS) {
                Image(systemName: "info.circle")
                    .font(.caption2)
                Text(ComplianceText.alertDisclaimerPrefix)
                    .font(.caption2)
                Spacer()
            }
            .foregroundColor(AppleGlassStyle.textTertiary)
            .padding(.horizontal, AppleGlassStyle.spacingSM)
            .padding(.vertical, AppleGlassStyle.spacingXS)
            .background(AppleGlassStyle.ultraThin)

            // 主体内容卡片
            VStack(spacing: AppleGlassStyle.spacingSM) {
                // 橙色三角警告图标
                ZStack {
                    Circle()
                        .fill(Color.orange.opacity(0.12))
                        .frame(width: 56, height: 56)
                    Image(systemName: "hand.raised.slash.fill")
                        .font(.title2)
                        .foregroundStyle(.orange)
                }

                // 标题
                Text("TFCC 腕关节损伤风险提示")
                    .font(.headline)
                    .foregroundColor(AppleGlassStyle.textPrimary)

                // 循证医学风险说明
                VStack(alignment: .leading, spacing: AppleGlassStyle.spacingXS) {
                    Text("系统检测到您正在录入需要手腕撑地的高强度间歇训练动作（如登山跑、平板支撑等）。")
                        .font(.subheadline)
                        .foregroundColor(AppleGlassStyle.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    // 【合规性整改｜TFCC 文案软化】原表述"循证医学研究表明…受力成倍提升…风险大幅上涨"为绝对化强表述，
                    // 但文献综述显示「体脂率 × 承重动作 → TFCC 特异性损伤」尚无直接研究（证据空白）。
                    // 依据 FitQuant 内部《TFCC 体脂率文献总结报告》结论，改为保守关联表述：保留方向性提示、明确证据不足、标注统计参考。
                    Text("基于现有文献的统计参考：体脂偏高人群在执行该类型动作时，腕部尺侧（三角纤维软骨复合体 TFCC 区域）承受的负荷可能增加，相关损伤风险可能上升（该关联的直接研究尚不充分）。")
                        .font(.subheadline)
                        .foregroundColor(AppleGlassStyle.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Text("以上内容为公开文献统计参考，不构成医疗诊疗意见；如有腕部不适请咨询执业医师。")
                        .font(.caption2)
                        .foregroundColor(AppleGlassStyle.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)

                    Text("建议替代方案：优先选择跑步机快走、椭圆机、动感单车等匀速有氧项目，这些运动全程低手腕承压，同样能达成高效燃脂。")
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(AppleGlassStyle.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(AppleGlassStyle.spacingSM)
                .background(Color.orange.opacity(0.06), in: RoundedRectangle(cornerRadius: AppleGlassStyle.cornerRadiusSmall))

                Divider()
                    .padding(.horizontal, -AppleGlassStyle.spacingSM)

                // 关闭按钮（仅告知，不拦截训练记录保存）
                Button {
                    dismiss()
                } label: {
                    Text("我已知晓")
                        .font(.headline.weight(.semibold))
                        .foregroundColor(AppleGlassStyle.onAction)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, AppleGlassStyle.spacingSM)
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
}

// 【UI 02｜更新】七天按自然日聚合，今天高亮。没有历史饮水序列的日期只显示训练两环。
private struct TrainingWeekView: View {
    let records: [TrainingRecordModel]
    let day: Date
    let water: Double
    let waterTarget: Double

    var body: some View {
        let week = FitActivity.week(ending: day, records: records)
        return HStack(spacing: 3) {
            ForEach(week, id: \.date) { item in
                let today = Calendar.current.isDate(item.date, inSameDayAs: day)
                VStack(spacing: 7) {
                    Text(item.date, format: .dateTime.weekday(.narrow).locale(Locale(identifier: "zh_CN")))
                        .font(.subheadline.weight(.semibold))
                    FitActivityRings(activity: item.activity, water: today ? water : nil, waterTarget: waterTarget)
                        .frame(maxWidth: 38).padding(.horizontal, 3)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(today ? AppleGlassStyle.inset : Color.clear, in: RoundedRectangle(cornerRadius: 15))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("\(item.date, style: .date)，估算消耗 \(item.activity.energy, specifier: "%.0f") 千卡，训练约 \(item.activity.minutes, specifier: "%.0f") 分钟"))
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .contentShape(Rectangle())
    }
}

// 【UI 02｜更新】沿用有氧演示的授权状态。这里的点只来自模拟计时器，不代表手表测量值。
private struct DemoHeartStrip: View {
    let samples: [Int]

    var body: some View {
        let mean = samples.reduce(0, +) / max(samples.count, 1)
        let low = (samples.min() ?? mean) - 4
        let high = (samples.max() ?? mean) + 4
        return VStack(alignment: .leading, spacing: 8) {
            Label("模拟心率 · \(samples.count) 个样本平均 \(mean) 次/分", systemImage: "heart.fill")
                .font(.subheadline.weight(.semibold))
            Chart {
                ForEach(samples.indices, id: \.self) { index in
                    PointMark(x: .value("秒", index), y: .value("模拟心率", samples[index]))
                        .symbol { Capsule().fill(AppleGlassStyle.move).frame(width: 5, height: 14) }
                }
            }
            .chartXScale(domain: -1...30)
            .chartYScale(domain: low...high)
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .frame(height: 54)
            .padding(.vertical, 7)
            .accessibilityHidden(true)
        }
    }
}

#Preview {
    TrainView(trainingLog: .constant([]))
        .environmentObject(GlobalCreatineManager.shared)
}
