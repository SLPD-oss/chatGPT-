import SwiftUI

// 【可靠性 03｜修正】只展示后端已确认的分级，不再用另一个前端阈值独立判断。
private enum SleepRecoveryStatus: String {
    case good
    case mildDeficit = "mild"
    case severeDeficit = "severe"

    /// 状态主题色（绿 / 黄 / 红）
    var color: Color {
        switch self {
        case .good:          return .green
        case .mildDeficit:   return .orange
        case .severeDeficit: return .red
        }
    }

    /// 状态图标
    var icon: String {
        switch self {
        case .good:          return "checkmark.circle.fill"
        case .mildDeficit:   return "exclamationmark.circle.fill"
        case .severeDeficit: return "xmark.circle.fill"
        }
    }

    /// 状态标题（演示/页面顶部展示用）
    var title: String {
        switch self {
        case .good:          return "恢复评分较高"
        case .mildDeficit:   return "恢复评分中等"
        case .severeDeficit: return "恢复评分偏低"
        }
    }

    var message: String {
        switch self {
        case .good: return "本次睡眠指标综合得分较高。运动安排仍需考虑疲劳、疼痛和近期训练负荷。"
        case .mildDeficit: return "本次睡眠指标综合得分处于中间区间。注意观察主观疲劳和连续几晚的变化。"
        case .severeDeficit: return "本次睡眠指标综合得分较低。请结合身体感受重新考虑训练强度。"
        }
    }
}

// 【可靠性 03｜修正】演示只能手动选择，始终标注来源，睡着时长不包含清醒时间。
private enum SleepRecoveryMockScenario: String, CaseIterable, Identifiable {
    case auto = "我的记录"
    case good = "演示 · 评分较高"
    case mild = "演示 · 评分中等"
    case severe = "演示 · 评分偏低"
    case noData = "演示 · 无数据"

    var id: String { rawValue }

    var mockData: SleepItemResponse? {
        switch self {
        case .auto, .noData: return nil
        case .good: return demo(core: 4.7, deep: 1.6, rem: 1.5, awake: 0.5, heart: 52, hrv: 68,
                                score: 86, status: .good, streak: 0)
        case .mild: return demo(core: 4.2, deep: 0.9, rem: 1.1, awake: 0.6, heart: 58, hrv: 45,
                                score: 70, status: .mildDeficit, streak: 0)
        case .severe: return demo(core: 3.6, deep: 0.5, rem: 0.7, awake: 0.6, heart: 64, hrv: 32,
                                  score: 45, status: .severeDeficit, streak: 3)
        }
    }

    private func demo(core: Double, deep: Double, rem: Double, awake: Double, heart: Int, hrv: Int,
                      score: Int, status: SleepRecoveryStatus, streak: Int) -> SleepItemResponse {
        SleepItemResponse(record_id: "demo", sleep_date: "", total_sleep_hours: core + deep + rem,
                          core_sleep_hours: core, deep_sleep_hours: deep, rem_sleep_hours: rem,
                          awake_hours: awake, resting_heart_rate: heart, avg_hrv: hrv,
                          source: "demo", recorded_at: "", algorithm_version: "demo", baseline_nights: 0,
                          recovery_score: score, recovery_status: status.rawValue, consecutive_low_score_days: streak)
    }
}

struct SleepRecoveryView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedScenario: SleepRecoveryMockScenario = .auto
    @State private var reloadID = UUID()
    @State private var isLoading = true
    @State private var failed = false
    @State private var loadedData: SleepItemResponse?
    @State private var loadedSession: String?
    @State private var showSuggestion = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: AppleGlassStyle.spacingMD) {
                    scenarioPicker
                    if selectedScenario == .auto && isLoading {
                        ProgressView("读取睡眠记录…")
                    } else if selectedScenario == .auto && failed {
                        FitEmptyState(icon: "wifi.exclamationmark", title: "暂时无法读取记录",
                                      detail: "请确认网络和登录状态。恢复连接后再刷新。")
                        Button("重新读取") { reloadID = UUID() }
                    } else if let data = currentData {
                        detailCards(data)
                    } else {
                        FitEmptyState(icon: "moon.zzz", title: "暂无睡眠记录",
                                      detail: "近 30 天没有可显示的记录。可以从上方菜单预览演示。")
                    }
                    fixedDisclaimerSection
                }
                .fitPage()
            }
            .background(AppleGlassStyle.groupedBackground)
            .navigationTitle("睡眠恢复")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("关闭") { dismiss() } }
            .task(id: reloadID) { await loadFromAPI() }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
                reloadID = UUID()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { reloadID = UUID() }
            }
            .sheet(isPresented: $showSuggestion) {
                if let data = currentData, data.assessmentUnavailableReason == nil,
                   let status = SleepRecoveryStatus(rawValue: data.recovery_status) {
                    SleepRecoverySuggestionSheet(status: status, demo: data.source == "demo")
                }
            }
        }
    }

    // 【可靠性 03｜修正】上次登录的响应不能进入新会话，空数据和错误不自动切换到演示。
    private var currentData: SleepItemResponse? {
        if selectedScenario != .auto { return selectedScenario.mockData }
        guard let session = loadedSession, session == APIClient.shared.sessionID else { return nil }
        return loadedData
    }

    @MainActor
    private func loadFromAPI() async {
        loadedData = nil
        loadedSession = nil
        failed = false
        isLoading = true
        showSuggestion = false
        guard let uid = LoginUserStorage.userId, let session = APIClient.shared.sessionID else {
            isLoading = false
            failed = true
            return
        }
        do {
            let result = try await SleepService.shared.fetchLatest(userId: uid)
            guard !Task.isCancelled, uid == LoginUserStorage.userId,
                  session == APIClient.shared.sessionID else { return }
            loadedSession = session
            loadedData = result
        } catch {
            guard !Task.isCancelled, uid == LoginUserStorage.userId,
                  session == APIClient.shared.sessionID else { return }
            failed = true
        }
        isLoading = false
    }

    // 【可靠性 03｜修正】历史、缺测或基线不足均只展示测量详情，不显示今天的评分和训练建议。
    @ViewBuilder
    private func detailCards(_ data: SleepItemResponse) -> some View {
        if let reason = data.assessmentUnavailableReason {
            FitEmptyState(icon: "moon.zzz", title: "今天暂不评分", detail: reason)
        } else if let score = data.recovery_score, let status = SleepRecoveryStatus(rawValue: data.recovery_status) {
            scoreOverviewCard(data, status: status, score: score)
        }
        sleepDataCard(data)
        if let core = data.core_sleep_hours, let deep = data.deep_sleep_hours,
           let rem = data.rem_sleep_hours, let awake = data.awake_hours {
            sleepStageRatioCard(core: core, deep: deep, rem: rem, awake: awake)
        }
        heartVitalCard(data)
        if data.assessmentUnavailableReason == nil { suggestionButton }
    }

    private func scoreOverviewCard(_ data: SleepItemResponse, status: SleepRecoveryStatus, score: Int) -> some View {
        return VStack(spacing: AppleGlassStyle.spacingSM) {
            // 状态图标 + 状态标题
            HStack(spacing: AppleGlassStyle.spacingXS) {
                Image(systemName: status.icon)
                    .foregroundStyle(status.color)
                Text(status.title)
                    .font(.headline)
                    .foregroundStyle(status.color)
                Spacer()
                // 自研评分标签：明确「自研」，禁止宣称苹果官方评分
                Text(data.source == "demo" ? "演示评分" : "自研恢复评分")
                    .font(.caption2)
                    .foregroundStyle(AppleGlassStyle.textTertiary)
                    .padding(.horizontal, AppleGlassStyle.spacingXS)
                    .padding(.vertical, 3)
                    .background(AppleGlassStyle.ultraThin, in: RoundedRectangle(cornerRadius: 6))
            }

            // 恢复评分大数字
            Text("\(score)")
                .font(.system(size: 68, weight: .heavy, design: .rounded))
                .foregroundStyle(status.color)
                .fontWidth(.compressed)
                .monospacedDigit()

            // 星级展示：0-100 分映射到 0-5 星（每 20 分一星）
            HStack(spacing: 5) {
                ForEach(1...5, id: \.self) { index in
                    Image(systemName: index <= starCount(for: score) ? "star.fill" : "star")
                        .font(.title3)
                        .foregroundStyle(index <= starCount(for: score) ? status.color : AppleGlassStyle.textTertiary)
                }
            }

            // 只说明趋势，不推断未测量的激素水平
            Text(status.message)
                .font(.subheadline)
                .foregroundStyle(AppleGlassStyle.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, AppleGlassStyle.spacingXS)

            // 按自然日相邻，最多显示近七天
            if status == .severeDeficit && data.consecutive_low_score_days >= 2 {
                Text("近七天已连续 \(data.consecutive_low_score_days) 晚评分偏低。")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, AppleGlassStyle.spacingSM)
                    .padding(.vertical, AppleGlassStyle.spacingXS)
                    .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: AppleGlassStyle.cornerRadiusSmall))
            }
        }
        .padding(AppleGlassStyle.spacingMD)
        .frame(maxWidth: .infinity)
        .background(AppleGlassStyle.thin, in: RoundedRectangle(cornerRadius: AppleGlassStyle.cornerRadiusMedium))
    }

    /// 评分 → 星级换算（0-100 分 / 20 = 0-5 星，四舍五入）
    private func starCount(for score: Int) -> Int {
        min(5, max(0, Int((Double(score) / 20.0).rounded())))
    }

    private func sleepDataCard(_ data: SleepItemResponse) -> some View {
        return VStack(alignment: .leading, spacing: AppleGlassStyle.spacingSM) {
            sectionHeader(icon: "moon.stars.fill", title: data.source == "demo" ? "演示睡眠" : "醒来日 · \(data.sleep_date)", tint: .indigo)

            // 睡着总时长（大字展示）
            HStack(alignment: .firstTextBaseline) {
                Text(String(format: "%.1f", data.total_sleep_hours))
                    .font(.system(size: 42, weight: .bold, design: .rounded))
                    .foregroundStyle(AppleGlassStyle.textPrimary)
                Text("小时")
                    .font(.subheadline)
                    .foregroundStyle(AppleGlassStyle.textSecondary)
                Spacer()
                Text("不含清醒时长")
                    .font(.caption2)
                    .foregroundStyle(AppleGlassStyle.textTertiary)
            }

            Divider()

            // 四个睡眠阶段：核心 / 深睡 / REM / 夜间清醒
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: AppleGlassStyle.spacingSM) {
                stageItem(icon: "bed.double.fill", label: "核心睡眠", hours: data.core_sleep_hours, color: .blue)
                stageItem(icon: "zzz", label: "深睡", hours: data.deep_sleep_hours, color: .purple)
                stageItem(icon: "sparkles", label: "REM 睡眠", hours: data.rem_sleep_hours, color: .teal)
                stageItem(icon: "eye", label: "夜间清醒", hours: data.awake_hours, color: .gray)
            }
        }
        .fitCard()
    }

    /// 阶段条目：图标 + 名称 + 时长
    private func stageItem(icon: String, label: String, hours: Double?, color: Color) -> some View {
        HStack(spacing: AppleGlassStyle.spacingSM) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(color)
                .frame(width: 28, height: 28)
                .background(color.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(AppleGlassStyle.textTertiary)
                Text(hours.map { String(format: "%.1f 小时", $0) } ?? "未测量")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppleGlassStyle.textPrimary)
            }
            Spacer()
        }
    }

    private func sleepStageRatioCard(core: Double, deep: Double, rem: Double, awake: Double) -> some View {
        let total = core + deep + rem + awake
        let coreRatio = total > 0 ? core / total : 0
        let deepRatio = total > 0 ? deep / total : 0
        let remRatio = total > 0 ? rem / total : 0
        let awakeRatio = total > 0 ? awake / total : 0

        return VStack(alignment: .leading, spacing: AppleGlassStyle.spacingSM) {
            sectionHeader(icon: "chart.bar.fill", title: "睡眠时段占比（含清醒）", tint: .mint)

            // 分段比例条：核心(蓝) / 深睡(紫) / REM(青) / 清醒(灰)
            GeometryReader { geo in
                HStack(spacing: 3) {
                    ratioSegment(ratio: coreRatio, width: geo.size.width, color: .blue)
                    ratioSegment(ratio: deepRatio, width: geo.size.width, color: .purple)
                    ratioSegment(ratio: remRatio, width: geo.size.width, color: .teal)
                    ratioSegment(ratio: awakeRatio, width: geo.size.width, color: .gray)
                }
            }
            .frame(height: 16)

            // 图例
            HStack(spacing: AppleGlassStyle.spacingSM) {
                legendItem(color: .blue, label: "核心 \(String(format: "%.0f%%", coreRatio * 100))")
                legendItem(color: .purple, label: "深睡 \(String(format: "%.0f%%", deepRatio * 100))")
                legendItem(color: .teal, label: "REM \(String(format: "%.0f%%", remRatio * 100))")
                legendItem(color: .gray, label: "清醒 \(String(format: "%.0f%%", awakeRatio * 100))")
            }
        }
        .fitCard()
    }

    /// 单个比例段（占比 0 时隐藏；占比小但非 0 时保留最小可见宽度）
    @ViewBuilder
    private func ratioSegment(ratio: Double, width: CGFloat, color: Color) -> some View {
        if ratio > 0 {
            RoundedRectangle(cornerRadius: 5)
                .fill(color)
                .frame(width: max(6, width * ratio - 3))
        }
    }

    /// 图例条目
    private func legendItem(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(label)
                .font(.caption2)
                .foregroundStyle(AppleGlassStyle.textSecondary)
        }
    }

    private func heartVitalCard(_ data: SleepItemResponse) -> some View {
        return VStack(alignment: .leading, spacing: AppleGlassStyle.spacingSM) {
            sectionHeader(icon: "heart.text.square.fill", title: "心率指标", tint: .pink)

            HStack(spacing: AppleGlassStyle.spacingMD) {
                // 静息心率
                VStack(alignment: .leading, spacing: 4) {
                    Text("静息心率")
                        .font(.caption)
                        .foregroundStyle(AppleGlassStyle.textTertiary)
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(data.resting_heart_rate.map { String($0) } ?? "—")
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .foregroundStyle(AppleGlassStyle.textPrimary)
                        Text("bpm")
                            .font(.caption2)
                            .foregroundStyle(AppleGlassStyle.textSecondary)
                    }
                }
                Spacer()
                // HRV · SDNN
                VStack(alignment: .trailing, spacing: 4) {
                    Text("HRV · SDNN")
                        .font(.caption)
                        .foregroundStyle(AppleGlassStyle.textTertiary)
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(data.avg_hrv.map { String($0) } ?? "—")
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .foregroundStyle(AppleGlassStyle.textPrimary)
                        Text("ms")
                            .font(.caption2)
                            .foregroundStyle(AppleGlassStyle.textSecondary)
                    }
                }
            }

            // 指标参考说明（仅作趋势参考，不做诊断）
            ComplianceText(text: "静息心率与 HRV 仅作恢复趋势参考，单次数值波动受多种因素影响，不构成健康评估。")
        }
        .fitCard()
    }

    // MARK: - 评分说明入口
    private var suggestionButton: some View {
        Button {
            showSuggestion = true
        } label: {
            Label("了解评分含义", systemImage: "lightbulb.fill")
        }
        .buttonStyle(FitPrimaryButtonStyle())
    }

    // 【UI 01｜修正】用菜单代替五段长标签，避免截字。
    private var scenarioPicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("数据来源").font(.headline)
                Spacer()
                Picker("数据来源", selection: $selectedScenario) {
                    ForEach(SleepRecoveryMockScenario.allCases) { scenario in
                        Text(scenario.rawValue).tag(scenario)
                    }
                }
                .pickerStyle(.menu)
            }
            Group {
                if selectedScenario != .auto {
                    Text("演示场景，与个人睡眠和训练计划无关。")
                } else if let data = currentData {
                    Text(data.source == "manual" ? "上报来源 · 手动记录" : "上报来源 · HealthKit（由上传端标注）")
                    if let date = ISO8601DateFormatter().date(from: data.recorded_at) {
                        Text("记录更新于 \(date.formatted(date: .numeric, time: .shortened))")
                    }
                } else {
                    Text("本版本尚未连接 Apple Watch，只显示已同步的按夜记录。")
                }
            }
            .font(.footnote)
            .foregroundStyle(AppleGlassStyle.textSecondary)
        }
        .fitCard()
    }

    private var fixedDisclaimerSection: some View {
        VStack(alignment: .leading, spacing: AppleGlassStyle.spacingXS) {
            Text("数据说明")
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppleGlassStyle.textSecondary)
            ComplianceText(text: "本版本未直接读取 HealthKit。按设备本地醒来日显示记录，手动数据与其他来源分别建立基线。")
            ComplianceText(text: "后端自研评分只供趋势参考。此前 7 天至少需要 3 晚同来源的完整记录，这是产品规则，尚未经临床验证。")
            ComplianceText(text: "评分无法判断运动是否安全。长期失眠或身体不适时，请咨询专业医务人员。")
        }
    }

    // MARK: - 小节标题通用组件
    private func sectionHeader(icon: String, title: String, tint: Color) -> some View {
        HStack(spacing: AppleGlassStyle.spacingXS) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundStyle(tint)
            Text(title)
                .font(.headline)
                .foregroundStyle(AppleGlassStyle.textPrimary)
            Spacer()
        }
    }
}

// 【可靠性 03｜修正】尚未实现计划调整，只提供说明和关闭操作，避免误报训练计划已更新。
private struct SleepRecoverySuggestionSheet: View {
    @Environment(\.dismiss) private var dismiss
    let status: SleepRecoveryStatus
    let demo: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppleGlassStyle.spacingMD) {
                Label(demo ? "演示 · \(status.title)" : status.title, systemImage: status.icon)
                    .font(.title2.bold())
                    .foregroundStyle(status.color)
                Text(status.message)
                Text("评分结合睡着时长、睡眠分期、心率变异性和静息心率。心率指标与此前七天同来源的完整记录比较。")
                ComplianceText(text: "这里只提供趋势参考，不会修改训练计划。")
                Button("知道了") { dismiss() }
                    .buttonStyle(FitPrimaryButtonStyle())
            }
            .padding(AppleGlassStyle.spacingMD)
        }
        .background(AppleGlassStyle.groupedBackground)
        .presentationDetents([.medium, .large])
    }
}

#Preview {
    SleepRecoveryView()
}
