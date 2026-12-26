import SwiftUI

// MARK: - MainTabContentView
// 【UI 01｜更新】保留原生五栏与标签顺序，选中项和内容操作使用同一主题色。

struct MainTabContentView: View {
    // 【可靠性 03｜修正】本地记录先显示，云端只能补入更晚且同账号的数据。
    @State private var localError = false
    @State private var bodyData = BodyDataRepository.load()
    @State private var selectedTab: Int = 0
    // 【UI 02｜更新】摘要与训练共用同一份界面状态，训练页合并、添加或删除记录后刷新圆环。
    // 首屏只读原有本地仓库，不为摘要新发训练请求。
    @State private var trainingLog = TrainingRecordRepository.loadAll()
    @State private var day = Calendar.current.startOfDay(for: Date())
    @Environment(\.scenePhase) private var scenePhase
    // 【网络层对接】是否已从后端加载身体数据
    @State private var didLoadBodyFromAPI = false

    var body: some View {
        TabView(selection: $selectedTab) {
            // 【UI 02｜更新】点摘要右上角字标跳转到「我的」，沿用原生标签栏和现有选中状态。
            SupplementView(bodyData: $bodyData, day: day, activity: todayActivity,
                           openProfile: { selectedTab = 4 })
                .tabItem {
                    Image(systemName: "capsule.fill")
                    Text("补剂")
                }
                .tag(0)

            MedicineView()
                .tabItem {
                    Image(systemName: "cross.case.fill")
                    Text("用药")
                }
                .tag(1)

            TrainView(trainingLog: $trainingLog, day: day)
                .tabItem {
                    Image(systemName: "dumbbell.fill")
                    Text("训练")
                }
                .tag(2)

            DietView(bodyData: $bodyData, day: day)
                .tabItem {
                    Image(systemName: "fork.knife")
                    Text("饮食")
                }
                .tag(3)

            MineView(bodyData: $bodyData)
                .tabItem {
                    Image(systemName: "person.fill")
                    Text("我的")
                }
                .tag(4)
        }
        .tint(AppleGlassStyle.accent)
        .onReceive(NotificationCenter.default.publisher(for: AccountScopedStore.storageError)) { _ in
            localError = true
        }
        .alert("本机记录读写失败", isPresented: $localError) {
            Button("知道了", role: .cancel) {}
        } message: { Text("请检查设备空间与解锁状态。最近的修改可能尚未保存。") }
        // 【UI 02｜修正】跨日或回到前台时更新统计日期，不改写历史记录及饮水总量。
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            GlobalCreatineManager.shared.reloadForCurrentAccount()
            day = Calendar.current.startOfDay(for: Date())
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                GlobalCreatineManager.shared.reloadForCurrentAccount()
                day = Calendar.current.startOfDay(for: Date())
                Task { await BodyDataRepository.retryPending() }
            }
        }
        // 【网络层对接】页面出现时从后端加载最新身体数据
        .task {
            // 【可靠性 03｜修正】先重试本机档案，查询发出时记录会话和版本，避免回写过期数据。
            guard !didLoadBodyFromAPI, let uid = LoginUserStorage.userId, !uid.isEmpty,
                  let session = APIClient.shared.sessionID else { return }
            await BodyDataRepository.retryPending()
            guard !Task.isCancelled, session == APIClient.shared.sessionID,
                  LoginUserStorage.userId == uid, !BodyDataRepository.pending else { return }
            let version = BodyDataRepository.modified
            do {
                let resp: BodyLatestResponse = try await APIClient.shared.get("/api/body/latest?user_id=\(uid)")
                guard !Task.isCancelled, session == APIClient.shared.sessionID, LoginUserStorage.userId == uid,
                      !BodyDataRepository.pending, version == BodyDataRepository.modified,
                      let raw = resp.recorded_at else { return }
                let precise = ISO8601DateFormatter()
                precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                guard let measured = precise.date(from: raw) ?? ISO8601DateFormatter().date(from: raw) else { return }
                if let h = resp.height_cm, let w = resp.weight_kg, h > 0, w > 0 {
                    var model = BodyDataModel()
                    model.heightCm = h
                    model.weightKg = w
                    model.age = resp.age ?? 0
                    if let s = resp.sex { model.sex = Sex(rawValue: s) ?? .male }
                    model.waistCm = resp.waist_cm ?? 0
                    model.neckCm = resp.neck_cm ?? 0
                    model.hipCm = resp.hip_cm ?? 0
                    model.chestCm = resp.chest_cm ?? 0
                    model.bodyFatPercent = resp.body_fat_percent ?? 0
                    if let al = resp.activity_level { model.activityLevel = ActivityLevel(rawValue: al) ?? .sedentary }
                    guard BodyDataRepository.acceptRemote(model, measuredAt: measured) else { return }
                    bodyData = model
                    didLoadBodyFromAPI = true
                    print("[MainTab] 从后端加载身体数据成功")
                }
            } catch {
                print("[MainTab] 后端加载身体数据失败: \(error.localizedDescription)，使用本地数据")
                guard session == APIClient.shared.sessionID, LoginUserStorage.userId == uid else { return }
                let local = BodyDataRepository.load()
                if local.heightCm > 0 || local.weightKg > 0 {
                    bodyData = local
                }
                didLoadBodyFromAPI = true
            }
        }
        .onChange(of: selectedTab) { _, newValue in
            GlobalViewManager.shared.selectedTab = newValue
        }
    }
    private var todayActivity: FitActivity {
        let calendar = Calendar.current
        return FitActivity(records: trainingLog.filter { calendar.isDate($0.createdAt, inSameDayAs: day) })
    }
}

// 【UI 01｜修正】收窄筛选项留白，保留 44 点热区和 VoiceOver 选中状态。
struct FilterChip: View {
    let label: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.subheadline.weight(isSelected ? .bold : .medium))
                .foregroundStyle(isSelected ? AppleGlassStyle.onAction : AppleGlassStyle.textSecondary)
                .padding(.horizontal, 13).padding(.vertical, 8)
                .background(isSelected ? AppleGlassStyle.action : AppleGlassStyle.background, in: Capsule())
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Preview
// 【修复Preview预览崩溃｜故障根源：预览代码未注入GlobalCreatineManager环境对象】
#Preview {
    MainTabContentView()
        .environmentObject(GlobalCreatineManager.shared)
}
