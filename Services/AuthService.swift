import Foundation

// 【可靠性 03｜修正】只有服务器确认且钥匙串保存成功后才能进入个人主页。
// 登录、注册、退出和过期在主线程串行更新，连接异常不再生成模拟身份。
@MainActor
final class AuthService {
    static let shared = AuthService()
    private init() {}

    func login(phone: String, password: String) async -> (success: Bool, message: String?) {
        let body = LoginRequest(phone: phone, password: password, device_id: UUID().uuidString)
        return await authenticate("/api/auth/login", body: body)
    }

    func register(phone: String, password: String, nickname: String?) async -> (success: Bool, message: String?) {
        let body = RegisterRequest(phone: phone, password: password, nickname: nickname, identity: "enthusiast")
        return await authenticate("/api/auth/register", body: body)
    }

    private func authenticate<B: Encodable>(
        _ path: String, body: B
    ) async -> (success: Bool, message: String?) {
        do {
            let response: LoginResponse = try await APIClient.shared.post(path, body: body)
            try Task.checkCancellation()
            try APIClient.shared.saveSession(response)
            UserDefaults.standard.set(false, forKey: "fitquant.session.expired")
            return (true, nil)
        } catch {
            return (false, error.localizedDescription)
        }
    }

    func logout() {
        APIClient.shared.revokeSession()
    }

    func checkExpiration() {
        guard UserDefaults.standard.bool(forKey: "isUserLogined"), !APIClient.shared.isLoggedIn else { return }
        endExpiredSession()
    }

    func expire(sessionID: String) {
        guard APIClient.shared.sessionID == sessionID else { return }
        endExpiredSession()
    }

    private func endExpiredSession() {
        APIClient.shared.clearToken()
        LoginUserStorage.clear()
        UserDefaults.standard.set(false, forKey: "isUserLogined")
        UserDefaults.standard.set(true, forKey: "fitquant.session.expired")
        GlobalViewManager.shared.resetToDefaults()
        AccountScopedStore.accountDidChange()
    }
}
