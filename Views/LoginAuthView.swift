import SwiftUI

// MARK: - LoginAuthView
// 首次启动专属登录注册页面，对接后端 MySQL 认证
// 【UI 01｜更新】前置手机登录，明确标注演示入口；网络和认证仍走原有服务。

struct LoginAuthView: View {
    // 登录成功回调 → 标记已登录并跳转主页
    var onLoginSuccess: () -> Void

    // 账号密码登录
    @State private var account: String = ""
    @State private var password: String = ""

    @State private var signingIn = false
    @FocusState private var focusedField: Field?
    private enum Field { case phone, password }

    // 三方登录模拟弹窗
    @State private var showThirdPartyAlert: Bool = false
    @State private var thirdPartyTitle: String = ""

    // 【注册流程】注册页面弹窗控制
    @State private var showRegisterSheet: Bool = false

    // 【注册流程】励志引导页路由控制（新注册用户首次登录时弹出）
    @State private var showMotivationGuide: Bool = false

    // 【网络层对接】登录错误提示
    @State private var showLoginError: Bool = false
    @State private var loginErrorMessage: String = ""

    // 【网络层对接】后端连接状态
    @State private var backendStatus: BackendStatus = .checking

    enum BackendStatus: String {
        case checking = "检查中…"
        case connected = "已连接"
        case disconnected = "未连接"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 12) {
                    FitWordmark().foregroundStyle(AppleGlassStyle.mint)
                    Text("量化补充").font(.largeTitle.bold()).padding(.top, 18)
                    Text("记录每一餐、每次训练和身体的变化。")
                        .font(.subheadline).foregroundStyle(.white.opacity(0.86))
                }
                .fitHero()
                accountLoginSection
                HStack {
                    Spacer()
                    Text("没有账号？").foregroundStyle(AppleGlassStyle.textSecondary)
                    Button("注册账号") { showRegisterSheet = true }
                        .fontWeight(.bold).frame(minHeight: 44)
                    Spacer()
                }
                .font(.subheadline)
                Divider()
                Text("其他登录方式 · 仅限演示")
                    .font(.subheadline).foregroundStyle(AppleGlassStyle.textSecondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 86), spacing: 12)], spacing: 10) {
                    thirdPartyButton(icon: "message.fill", title: "微信", platform: "微信")
                    thirdPartyButton(icon: "bird.fill", title: "QQ", platform: "QQ")
                    thirdPartyButton(icon: "apple.logo", title: "Apple", platform: "Apple ID")
                }
                backendStatusBar
            }
            .disabled(signingIn)
            .fitPage()
        }
        .scrollDismissesKeyboard(.interactively)
        .background(AppleGlassStyle.groupedBackground)
        // 三方登录模拟授权弹窗
        .sheet(isPresented: $showThirdPartyAlert) {
            thirdPartyMockAlert
        }
        // 【注册流程】注册页面弹窗
        .sheet(isPresented: $showRegisterSheet) {
            RegisterView(onRegisterSuccess: {
                showRegisterSheet = false
                // 注册成功后跳转励志引导页（新用户首次引导）
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    showMotivationGuide = true
                }
            })
        }
        // 【注册流程】励志引导页 — 新用户注册成功后跳转
        .sheet(isPresented: $showMotivationGuide) {
            MotivationGuideView(onReady: {
                onLoginSuccess()
            })
        }
        // 【网络层对接】登录失败弹窗提示
        .alert("登录失败", isPresented: $showLoginError) {
            Button("确定", role: .cancel) {}
        } message: {
            Text(loginErrorMessage)
        }
        // 【网络层对接】页面加载时检查后端连接状态
        .task {
            backendStatus = .checking
            if let healthy = try? await APIClient.shared.healthCheck(), healthy {
                backendStatus = .connected
            } else {
                backendStatus = .disconnected
            }
        }
    }

    // 【UI 01｜修正】登录中显示进度并防止重复提交；密码键盘可直接提交。
    private var accountLoginSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("手机号登录").font(.title3.bold())
            TextField("手机号", text: $account)
                .textContentType(.username)
                .keyboardType(.phonePad)
                .focused($focusedField, equals: .phone)
                .fitField()
            SecureField("密码", text: $password)
                .textContentType(.password)
                .focused($focusedField, equals: .password)
                .submitLabel(.go)
                .onSubmit { performAccountLogin() }
                .fitField()
            Button(action: performAccountLogin) {
                if signingIn {
                    HStack { ProgressView().tint(AppleGlassStyle.textPrimary); Text("登录中…") }
                } else {
                    Label("登录", systemImage: "arrow.right")
                }
            }
            .buttonStyle(FitPrimaryButtonStyle())
            .disabled(account.isEmpty || password.isEmpty)
        }
        .fitCard()
    }

    private func thirdPartyButton(icon: String, title: String, platform: String) -> some View {
        Button {
            thirdPartyTitle = platform
            showThirdPartyAlert = true
        } label: {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.medium))
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(AppleGlassStyle.background, in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) 登录演示")
    }

    private var thirdPartyMockAlert: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("\(thirdPartyTitle) 登录演示").font(.title2.bold())
                Text("本次体验使用本地模拟登录，不会请求你的 \(thirdPartyTitle) 账号授权。")
                    .foregroundStyle(AppleGlassStyle.textSecondary)
                Button("进入演示") {
                    showThirdPartyAlert = false
                    onLoginSuccess()
                }
                .buttonStyle(FitPrimaryButtonStyle())
                Button("取消") { showThirdPartyAlert = false }
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .fitPage()
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder
    private var backendStatusBar: some View {
        switch backendStatus {
        case .checking:
            ProgressView("正在连接服务…").font(.footnote)
        case .connected:
            Label("服务已连接", systemImage: "checkmark.circle")
                .font(.footnote).foregroundStyle(AppleGlassStyle.textSecondary)
        case .disconnected:
            Label("暂时无法连接服务，当前仅可本地演示。", systemImage: "wifi.slash")
                .font(.footnote).foregroundStyle(AppleGlassStyle.amber)
        }
    }

    // MARK: - 登录逻辑函数

    /// 账号密码登录：调用后端 API 验证
    /// 后端不可用时降级到本地模拟登录
    private func performAccountLogin() {
        guard !account.isEmpty, !password.isEmpty, !signingIn else { return }
        focusedField = nil
        signingIn = true
        Task { @MainActor in
            let (success, message) = await AuthService.shared.login(phone: account, password: password)
            signingIn = false
            if success {
                onLoginSuccess()
            } else {
                loginErrorMessage = message ?? "登录失败，请重试"
                showLoginError = true
            }
        }
    }
}

// MARK: - RegisterView — 用户注册页面

/// 新用户注册页面，包含手机号、密码、确认密码、昵称
/// 注册成功后自动跳转励志引导页（MotivationGuideView）
struct RegisterView: View {
    /// 注册成功回调：关闭注册页 → 弹出引导页
    var onRegisterSuccess: () -> Void

    // 注册表单字段
    @State private var phone: String = ""
    @State private var password: String = ""
    @State private var confirmPassword: String = ""
    @State private var nickname: String = ""

    // 错误提示
    @State private var registering = false
    @State private var showError: Bool = false
    @State private var errorMessage: String = ""

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: AppleGlassStyle.spacingMD) {
                    // 【UI 01｜更新】注册使用相同输入组件，密码不一致即时提示。
                    VStack(alignment: .leading, spacing: 14) {
                        Text("注册新账号").font(.title.bold())
                        TextField("11 位手机号", text: $phone).keyboardType(.numberPad)
                            .textContentType(.telephoneNumber).fitField()
                        SecureField("设置密码（至少 6 位）", text: $password)
                            .textContentType(.newPassword).fitField()
                        SecureField("确认密码", text: $confirmPassword)
                            .textContentType(.newPassword).fitField()
                        if !confirmPassword.isEmpty && password != confirmPassword {
                            Text("两次输入的密码不一致").font(.footnote).foregroundStyle(.red)
                        }
                        TextField("昵称（选填）", text: $nickname).textContentType(.nickname).fitField()
                        Button(registering ? "注册中…" : "注册账号") { performRegister() }
                            .buttonStyle(FitPrimaryButtonStyle())
                            .disabled(!canRegister)
                    }
                    .fitCard()
                    .disabled(registering)
                    Button("已有账号，返回登录") { dismiss() }.disabled(registering)
                    ComplianceText(text: "注册即表示同意服务条款和隐私政策，数据将加密存储在云端服务器。")
                }
                .fitPage()
            }
            .scrollDismissesKeyboard(.interactively)
            .interactiveDismissDisabled(registering)
            .background(AppleGlassStyle.groupedBackground)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.disabled(registering)
                }
            }
            .alert("注册失败", isPresented: $showError) {
                Button("确定", role: .cancel) {}
            } message: {
                Text(errorMessage)
            }
        }
    }

    /// 表单是否可提交
    private var canRegister: Bool {
        phone.count == 11
            && password.count >= 6
            && confirmPassword == password
    }

    /// 执行注册请求
    private func performRegister() {
        // 前端校验
        guard phone.count == 11 else {
            errorMessage = "请输入正确的11位手机号"
            showError = true
            return
        }
        guard password.count >= 6 else {
            errorMessage = "密码至少6位"
            showError = true
            return
        }
        guard password == confirmPassword else {
            errorMessage = "两次密码不一致"
            showError = true
            return
        }

        guard !registering else { return }
        registering = true
        // 调用后端注册 API
        let finalNickname = nickname.trimmingCharacters(in: .whitespaces).isEmpty ? nil : nickname.trimmingCharacters(in: .whitespaces)
        Task {
            let (success, message) = await AuthService.shared.register(
                phone: phone,
                password: password,
                nickname: finalNickname
            )
            await MainActor.run {
                registering = false
                if success {
                    // 注册成功 → 回调关闭当前页 → 弹出 MotivationGuideView
                    onRegisterSuccess()
                } else {
                    errorMessage = message ?? "注册失败，请重试"
                    showError = true
                }
            }
        }
    }
}

#Preview {
    LoginAuthView(onLoginSuccess: {})
}
