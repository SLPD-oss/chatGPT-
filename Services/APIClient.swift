import Foundation
import Security

enum APIError: LocalizedError {
    case invalidURL
    case networkUnavailable
    case serverError(statusCode: Int)
    case decodeFailed
    case unauthorized
    case storageUnavailable
    case businessError(code: Int, message: String)

    var errorDescription: String? {
        switch self {
        case .networkUnavailable: return "网络不可用，请检查连接后重试"
        case .unauthorized: return "登录已过期，请重新登录"
        case .storageUnavailable: return "无法安全保存登录凭据，请解锁设备后重新登录"
        case .serverError(503): return "服务器暂时不可用，请稍后重试"
        case .serverError(422): return "提交的数据有误，请检查后重试"
        case .serverError(let code): return "服务器错误（\(code)）"
        case .businessError(_, let msg): return msg
        case .invalidURL: return "服务地址未配置或不安全"
        case .decodeFailed: return "服务返回的数据无法读取，请检查版本或稍后重试"
        }
    }
}

struct APIResponse<T: Decodable>: Decodable {
    let code: Int
    let message: String
    let data: T?
}

// 【可靠性 03｜修正】凭据只放本机钥匙串。普通偏好只记录随机的本次登录标记，
// 重装后即使有残存的钥匙串条目，也不能据此恢复另一安装的登录状态。
private struct DeviceSession: Codable {
    let id: String
    let token: String
    let userID: String
    let server: String
    let expiresAt: Date

    private static let marker = "fitquant.session.id"
    private static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Bundle.main.bundleIdentifier ?? "com.quantref.fit",
            kSecAttrAccount as String: "FitQuant.session.v1"
        ]
    }

    func save() throws {
        var item = Self.query
        item[kSecValueData as String] = try JSONEncoder().encode(self)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        Self.remove()
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else {
            throw APIError.storageUnavailable
        }
        UserDefaults.standard.set(id, forKey: Self.marker)
    }

    static func load() -> DeviceSession? {
        guard let id = UserDefaults.standard.string(forKey: marker) else { return nil }
        var request = query
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let value = try? JSONDecoder().decode(DeviceSession.self, from: data),
              value.id == id else { return nil }
        return value
    }

    static func remove() {
        UserDefaults.standard.removeObject(forKey: marker)
        SecItemDelete(query as CFDictionary)
    }
}

// 【可靠性 03｜修正】服务地址应直接指向 API，避免带有口令或健康数据的请求被重定向。
private final class FitQuantTransport: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

final class APIClient {
    static let shared = APIClient()
    private let http: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        return URLSession(configuration: config, delegate: FitQuantTransport(), delegateQueue: nil)
    }()
    private let baseURL: String

    private init() {
        // 【可靠性 03｜修正】旧版演示凭据不迁移，升级后必须重新登录。
        UserDefaults.standard.removeObject(forKey: "api_token")
        let configured = Bundle.main.object(forInfoDictionaryKey: "FitQuantAPIBaseURL") as? String ?? ""
        #if DEBUG
        let custom = ProcessInfo.processInfo.environment["FITQUANT_API_BASE_URL"] ?? configured
        baseURL = custom.isEmpty ? "http://localhost:8000" : custom
        #else
        baseURL = configured
        #endif
    }

    private var current: DeviceSession? {
        guard let session = DeviceSession.load(), session.userID == LoginUserStorage.userId,
              session.server == baseURL, session.expiresAt > Date() else { return nil }
        return session
    }

    var sessionID: String? { current?.id }
    var isLoggedIn: Bool { current != nil }
    var expiresAt: Date? { current?.expiresAt }

    @MainActor
    func saveSession(_ response: LoginResponse) throws {
        guard response.token.hasPrefix("fq3_"), response.expires_in > 0,
              !response.user.user_id.isEmpty else { throw APIError.decodeFailed }
        let session = DeviceSession(
            id: UUID().uuidString, token: response.token, userID: response.user.user_id,
            server: baseURL, expiresAt: Date().addingTimeInterval(Double(response.expires_in))
        )
        try session.save()
        LoginUserStorage.save(from: response.user)
    }

    @MainActor
    func clearToken() { DeviceSession.remove() }

    // 【可靠性 03｜修正】退出立即清掉本机凭据。仅撤销退出时捕获的旧会话，
    // 断网时由服务器按有效期回收，绝不利用稍后登录的新凭据重试。
    @MainActor
    func revokeSession() {
        let session = DeviceSession.load()
        clearToken()
        guard let session, session.server == baseURL,
              let request = try? buildRequest(method: "POST", path: "/api/auth/logout", session: session)
        else { return }
        Task { _ = try? await http.data(for: request) }
    }

    private func buildRequest(
        method: String,
        path: String,
        body: (any Encodable)? = nil,
        session: DeviceSession? = nil
    ) throws -> URLRequest {
        // 【可靠性 03｜修正】仅调试版本支持本机回环 HTTP。发布版必须明确配置 HTTPS。
        guard let base = URLComponents(string: baseURL), let host = base.host, !host.isEmpty,
              base.user == nil, base.password == nil, base.query == nil, base.fragment == nil,
              path.hasPrefix("/"), !path.hasPrefix("//") else { throw APIError.invalidURL }
        var allowed = base.scheme?.lowercased() == "https"
        #if DEBUG
        if base.scheme == "http", ["localhost", "127.0.0.1"].contains(host.lowercased()) {
            allowed = true
        }
        #endif
        let prefix = baseURL.hasSuffix("/") ? String(baseURL.dropLast()) : baseURL
        guard allowed, let url = URL(string: prefix + path) else { throw APIError.invalidURL }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 10
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if let session {
            request.setValue("Bearer \(session.token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        return request
    }

    func request<T: Decodable>(
        method: String = "GET", path: String, body: (any Encodable)? = nil
    ) async throws -> T {
        let publicRoute = path == "/api/auth/login" || path == "/api/auth/register"
        let session = publicRoute ? nil : current
        if !publicRoute && session == nil {
            await AuthService.shared.checkExpiration()
            throw APIError.unauthorized
        }
        let request = try buildRequest(method: method, path: path, body: body, session: session)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await http.data(for: request)
        } catch {
            throw APIError.networkUnavailable
        }
        guard let response = response as? HTTPURLResponse else {
            throw APIError.serverError(statusCode: 0)
        }
        // 【可靠性 03｜修正】先核对发起请求的会话。过时的 401 也不能退出新账号。
        if let session {
            guard session.id == sessionID else { throw APIError.unauthorized }
            if response.statusCode == 401 {
                await AuthService.shared.expire(sessionID: session.id)
                throw APIError.unauthorized
            }
        }
        guard (200...299).contains(response.statusCode) else {
            throw APIError.serverError(statusCode: response.statusCode)
        }
        guard let envelope = try? JSONDecoder().decode(APIResponse<T>.self, from: data) else {
            throw APIError.decodeFailed
        }
        guard envelope.code == 0 else {
            throw APIError.businessError(code: envelope.code, message: envelope.message)
        }
        guard let result = envelope.data else { throw APIError.decodeFailed }
        return result
    }

    func get<T: Decodable>(_ path: String) async throws -> T {
        try await request(path: path)
    }

    func post<T: Decodable, B: Encodable>(_ path: String, body: B) async throws -> T {
        try await request(method: "POST", path: path, body: body)
    }

    func put<T: Decodable, B: Encodable>(_ path: String, body: B) async throws -> T {
        try await request(method: "PUT", path: path, body: body)
    }

    func delete<T: Decodable>(_ path: String) async throws -> T {
        try await request(method: "DELETE", path: path)
    }

    func healthCheck() async throws -> Bool {
        var request = try buildRequest(method: "GET", path: "/health")
        request.timeoutInterval = 3
        let (_, response) = try await http.data(for: request)
        return (response as? HTTPURLResponse)?.statusCode == 200
    }
}
