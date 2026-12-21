import Foundation

enum APIError: LocalizedError {
    case notAuthenticated
    case sessionExpired
    case server(code: Int, message: String, reason: String?)
    case badResponse
    case network(String)

    var errorDescription: String? {
        switch self {
        case .notAuthenticated:
            return "尚未登录：请先在工作台完成网页登录"
        case .sessionExpired:
            return "登录状态已过期，请重新登录"
        case .server(_, let message, let reason):
            if let reason = reason, !reason.isEmpty { return "\(message)（\(reason)）" }
            return message
        case .badResponse:
            return "服务端返回了无法解析的数据"
        case .network(let message):
            return "网络错误：\(message)"
        }
    }
}

/// Native HTTP client for the *live* aihub.dog JSON API.
///
/// Base URL, envelope `{code, message, data}` and Bearer auth are byte-for-byte
/// what the website's own axios instance uses (baseURL `/api/v1` on the same
/// origin, `Authorization: Bearer <localStorage.auth_token>`).
final class APIClient {
    static let shared = APIClient()

    static let siteBaseURL = URL(string: "https://aihub.dog")!
    static let apiPrefix = "https://aihub.dog/api/v1"

    /// 供应商大厅在 v2 命名空间下（站点自己的 `baseURL` 选择器 `k(2)` 就是
    /// 把 `/api/v1` 换成 `/api/v2`）。
    static let apiV2Prefix = "https://aihub.dog/api/v2"

    /// Must stay identical to the WKWebView user agent: the backend binds the
    /// session to an IP+User-Agent fingerprint and rejects mismatches.
    static let userAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) " +
        "AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148"

    private let session: URLSession
    private let refresher = TokenRefresher()

    private init() {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 20
        configuration.httpAdditionalHeaders = [
            "User-Agent": APIClient.userAgent,
            "Accept-Language": "zh-CN,zh;q=0.9"
        ]
        self.session = URLSession(configuration: configuration)
    }

    // MARK: URLs

    static func siteURL(path: String) -> URL {
        if path.hasPrefix("https://") || path.hasPrefix("http://") {
            return URL(string: path) ?? siteBaseURL
        }
        let normalized = path.hasPrefix("/") ? path : "/" + path
        return URL(string: siteBaseURL.absoluteString + normalized) ?? siteBaseURL
    }

    // MARK: Core request

    @discardableResult
    func request(_ method: String,
                 _ path: String,
                 query: [URLQueryItem] = [],
                 body: [String: Any]? = nil,
                 base: String = APIClient.apiPrefix,
                 allowRefresh: Bool = true) async throws -> Any {
        guard var components = URLComponents(string: base + path) else {
            throw APIError.badResponse
        }
        if !query.isEmpty {
            components.queryItems = query
        }
        guard let url = components.url else {
            throw APIError.badResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let body = body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
        }

        let payload: Any = try await send(request, allowRefresh: allowRefresh)
        return payload
    }

    private func send(_ request: URLRequest, allowRefresh: Bool) async throws -> Any {
        guard let token = TokenStore.shared.accessToken, !token.isEmpty else {
            throw APIError.notAuthenticated
        }
        var authorized = request
        authorized.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let result: (Data, URLResponse)
        do {
            result = try await session.data(for: authorized)
        } catch {
            throw APIError.network(error.localizedDescription)
        }
        let data = result.0
        guard let http = result.1 as? HTTPURLResponse else {
            throw APIError.badResponse
        }

        let object = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any]
        let code = object?["code"] as? Int
        let message = (object?["message"] as? String) ?? ""
        let reason = object?["reason"] as? String

        if http.statusCode == 401 {
            if allowRefresh {
                // 1) 正常换票；2) 换不动（换网/IP 变更导致 refresh 被拒）时用
                //    Keychain 里的凭据静默重登；3) 都不行才标记需要重新登录。
                if (try? await refresher.refresh(using: self)) != nil {
                    return try await resend(authorized)
                }
                if await SessionStore.shared.silentRelogin() {
                    return try await resend(authorized)
                }
            }
            // 保留 Keychain 里的凭据，下次前台还能自动重登。
            await MainActor.run { SessionStore.shared.markSignedOut(preserveCredentials: true) }
            throw APIError.sessionExpired
        }
        guard (200..<300).contains(http.statusCode), code == 0 else {
            throw APIError.server(code: http.statusCode, message: message, reason: reason)
        }
        return object?["data"] ?? NSNull()
    }

    private func resend(_ request: URLRequest) async throws -> Any {
        guard let token = TokenStore.shared.accessToken, !token.isEmpty else {
            throw APIError.sessionExpired
        }
        var authorized = request
        authorized.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: authorized)
        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
        let object = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any]
        let code = object?["code"] as? Int
        let message = (object?["message"] as? String) ?? ""
        let reason = object?["reason"] as? String
        if http.statusCode == 401 {
            await MainActor.run { SessionStore.shared.markSignedOut(preserveCredentials: true) }
            throw APIError.sessionExpired
        }
        guard (200..<300).contains(http.statusCode), code == 0 else {
            throw APIError.server(code: http.statusCode, message: message, reason: reason)
        }
        return object?["data"] ?? NSNull()
    }

    /// Raw refresh exchange — also used by the session bridge when the website
    /// rotates tokens after login.
    func performRefresh() async throws -> RefreshTokenResponse {
        guard let refreshToken = TokenStore.shared.refreshToken, !refreshToken.isEmpty else {
            throw APIError.sessionExpired
        }
        guard let url = URL(string: APIClient.apiPrefix + "/auth/refresh") else {
            throw APIError.badResponse
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(
            withJSONObject: ["refresh_token": refreshToken], options: [])

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw APIError.sessionExpired
        }
        let object = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any]
        guard (object?["code"] as? Int) == 0, let payload = object?["data"] else {
            throw APIError.badResponse
        }
        let payloadData = try JSONSerialization.data(withJSONObject: payload, options: [.fragmentsAllowed])
        return try JSONDecoder().decode(RefreshTokenResponse.self, from: payloadData)
    }

    // MARK: Typed helpers

    func get<T: Decodable>(_ type: T.Type,
                           path: String,
                           query: [URLQueryItem] = []) async throws -> T {
        let payload = try await request("GET", path, query: query)
        return try APIClient.decode(type, from: payload)
    }

    func post<T: Decodable>(_ type: T.Type,
                            path: String,
                            body: [String: Any]) async throws -> T {
        let payload = try await request("POST", path, body: body)
        return try APIClient.decode(type, from: payload)
    }

    /// `multipart/form-data` POST — required by the ticket endpoints, which are
    /// declared as `Content-Type: undefined` + `FormData` in the website's own
    /// API module (so attachments can ride along).
    func postMultipart<T: Decodable>(_ type: T.Type,
                                     path: String,
                                     fields: [String: String],
                                     idempotencyKey: String? = nil) async throws -> T {
        let boundary = "Boundary-\(UUID().uuidString)"
        var body = Data()
        for (key, value) in fields {
            body.append(Data("--\(boundary)\r\n".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"\(key)\"\r\n\r\n".utf8))
            body.append(Data("\(value)\r\n".utf8))
        }
        body.append(Data("--\(boundary)--\r\n".utf8))

        guard let url = URL(string: APIClient.apiPrefix + path) else {
            throw APIError.badResponse
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        if let idempotencyKey = idempotencyKey {
            request.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key")
        }
        request.httpBody = body

        let payload: Any = try await send(request, allowRefresh: true)
        return try APIClient.decode(type, from: payload)
    }

    static func decode<T: Decodable>(_ type: T.Type, from payload: Any) throws -> T {
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.fragmentsAllowed])
        return try JSONDecoder().decode(T.self, from: data)
    }
}

/// Serializes token refreshes so two 401s can never race each other.
actor TokenRefresher {
    private var inFlight: Task<RefreshTokenResponse, Error>?

    func refresh(using client: APIClient) async throws -> RefreshTokenResponse {
        if let existing = inFlight {
            return try await existing.value
        }
        let task = Task<RefreshTokenResponse, Error> {
            let result = try await client.performRefresh()
            TokenStore.shared.accessToken = result.accessToken
            TokenStore.shared.refreshToken = result.refreshToken
            TokenStore.shared.expiresAt = Date().timeIntervalSince1970 * 1000 + Double(result.expiresIn) * 1000
            return result
        }
        inFlight = task
        let value = try await task.value
        inFlight = nil
        return value
    }
}