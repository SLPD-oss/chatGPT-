import SwiftUI

// MARK: - RootView
// Root view that gates the app behind compliance agreement checks and login.
// 路由优先级：未签协议 → 免责协议页 → 登录页 → 主Tab页

struct RootView: View {
    // 【合规整改｜协议版本化】协议内容版本号：每次修改协议文案后递增，触发已装用户重新确认
    // 【可靠性 03｜修正】数据来源及同步说明有变，升级后重新确认。
    static let agreementVersion = "reliability-03"
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage("agreedLocalLaw") private var agreedLocalLaw: Bool = false
    @AppStorage("agreedApplePolicy") private var agreedApplePolicy: Bool = false
    // 【合规整改｜协议版本化】记录用户确认的协议版本号（与 RootView.agreementVersion 比对）
    @AppStorage("agreedLocalLawVersion") private var agreedLocalLawVersion: String = ""
    @AppStorage("agreedApplePolicyVersion") private var agreedApplePolicyVersion: String = ""
    @AppStorage("firstOpenFlag") private var firstOpenFlag: Bool = true
    // 新增：标记用户是否完成登录，控制首次启动页面路由流转
    @AppStorage("isUserLogined") private var isUserLogined: Bool = false

    var body: some View {
        Group {
            if allAgreed {
                // 【可靠性 03｜修正】登录状态、账号、钥匙串会话及有效期都符合才呈现业务页面。
                if isUserLogined, let session = APIClient.shared.sessionID {
                    MainTabContentView()
                        .id(session)
                        .task(id: session) {
                            guard let expiry = APIClient.shared.expiresAt else { return }
                            do {
                                try await Task.sleep(for: .seconds(max(0, expiry.timeIntervalSinceNow)))
                            } catch { return }
                            AuthService.shared.checkExpiration()
                        }
                } else {
                    LoginAuthView {
                        guard APIClient.shared.isLoggedIn else { return }
                        AccountScopedStore.accountDidChange()
                        isUserLogined = true
                    }
                }
            } else {
                // 未签协议（或协议版本已更新）→ 启动协议流程
                LaunchFlowView {
                    agreedLocalLaw = true
                    agreedApplePolicy = true
                    agreedLocalLawVersion = Self.agreementVersion
                    agreedApplePolicyVersion = Self.agreementVersion
                    firstOpenFlag = false
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { AuthService.shared.checkExpiration() }
        }
        .onAppear {
            AuthService.shared.checkExpiration()
            if firstOpenFlag {
                firstOpenFlag = false
            }
        }
    }

    /// 【合规整改｜协议版本化】已同意 且 已确认的版本号与当前协议版本一致 才视为通过
    private var allAgreed: Bool {
        agreedLocalLaw && agreedApplePolicy
            && agreedLocalLawVersion == Self.agreementVersion
            && agreedApplePolicyVersion == Self.agreementVersion
    }
}

// MARK: - Preview
// 【修复Preview预览崩溃｜故障根源：预览代码未注入GlobalCreatineManager环境对象】
#Preview {
    RootView()
        .environmentObject(GlobalCreatineManager.shared)
}
