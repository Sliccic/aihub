import Foundation
import SwiftUI

/// Central session state: the app is "logged in" exactly when the same
/// `auth_token` the website stores in localStorage is present.
///
/// 掉登录的三个真实原因，这里逐条处理：
/// 1. `auth_token` 只有 24 小时寿命 —— 前台每分钟检查一次，剩余不足 10 分钟就换票；
/// 2. 站点把会话绑在 IP + User-Agent 上 —— 换网后 refresh 也会被拒，于是用
///    Keychain 里保存的登录凭据静默重登一次；
/// 3. WebView 的 localStorage 被系统清掉 —— 旧逻辑会把这个"空快照"当成登出，
///    顺手清掉 Keychain 里的有效 token。现在空快照一律忽略，并在每次页面启动前
///    把 Keychain 里的 token 重新写回 localStorage。
@MainActor
final class SessionStore: ObservableObject {
    static let shared = SessionStore()

    @Published var isSignedIn: Bool
    @Published var profile: UserProfile?
    @Published var lastError: String?
    @Published var needsRelogin: Bool = false

    /// 「掉线自动重登」开关。关闭时会立刻抹掉已保存的密码。
    @Published var autoRenewLogin: Bool {
        didSet {
            UserDefaults.standard.set(autoRenewLogin, forKey: Self.autoRenewKey)
            if !autoRenewLogin { TokenStore.shared.savedPassword = nil }
        }
    }

    private static let autoRenewKey = "aihub.autoRenewLogin"

    /// token 换新后通知 WebView 把 localStorage 同步成同一份。
    static let tokensChangedNotification = Notification.Name("aihub.session.tokensChanged")
    private var autoRenewTask: Task<Void, Never>?
    private var isRefreshing = false
    private var isSilentRelogin = false

    private init() {
        let hasToken = TokenStore.shared.accessToken?.isEmpty == false
        let hasRefresh = TokenStore.shared.refreshToken?.isEmpty == false
        self.isSignedIn = hasToken || hasRefresh
        if let stored = UserDefaults.standard.object(forKey: Self.autoRenewKey) as? Bool {
            self.autoRenewLogin = stored
        } else {
            self.autoRenewLogin = true
        }
    }

    // MARK: Web login bridge

    struct WebSessionSnapshot: Decodable {
        let auth_token: String?
        let refresh_token: String?
        let token_expires_at: Double?
        let email: String?
        let user_id: Int64?
    }

    struct CapturedCredentials: Decodable {
        let email: String?
        let password: String?
    }

    /// Called by the webview bridge with the live localStorage session.
    ///
    /// **空快照不再等于登出**：WebView 的 localStorage 可能被系统回收，或者当前
    /// 就停在 `/login`（那里本来就没有 token）。只有显式 `signOut()` 才会清票。
    func adoptWebSessionJSON(_ raw: String) {
        let decoder = JSONDecoder()
        guard let data = raw.data(using: .utf8),
              let snapshot = try? decoder.decode(WebSessionSnapshot.self, from: data) else {
            return
        }

        guard let token = snapshot.auth_token, !token.isEmpty else {
            return
        }

        let changed = TokenStore.shared.accessToken != token
        TokenStore.shared.accessToken = token
        if let refresh = snapshot.refresh_token, !refresh.isEmpty {
            TokenStore.shared.refreshToken = refresh
        }
        if let expiresAt = snapshot.token_expires_at, expiresAt > 0 {
            TokenStore.shared.expiresAt = expiresAt
        }
        if let email = snapshot.email, !email.isEmpty {
            TokenStore.shared.savedEmail = email
        }

        if !isSignedIn { isSignedIn = true }
        needsRelogin = false
        NotificationCenter.default.post(name: Self.tokensChangedNotification, object: nil)
        if changed || profile == nil {
            Task { await loadProfile() }
        }
    }

    /// 网页登录表单提交时把账号密码留在 Keychain，供换网/过期后静默重登。
    func captureCredentialsJSON(_ raw: String) {
        guard autoRenewLogin else { return }
        guard let data = raw.data(using: .utf8),
              let captured = try? JSONDecoder().decode(CapturedCredentials.self, from: data),
              let email = captured.email?.trimmingCharacters(in: .whitespacesAndNewlines),
              let password = captured.password,
              !email.isEmpty, !password.isEmpty else { return }
        TokenStore.shared.savedEmail = email
        TokenStore.shared.savedPassword = password
    }

    var hasSavedCredentials: Bool { TokenStore.shared.hasSavedCredentials }
    var savedEmail: String? { TokenStore.shared.savedEmail }

    // MARK: Profile

    func loadProfile() async {
        do {
            profile = try await APIClient.shared.get(UserProfile.self, path: "/user/profile")
            lastError = nil
            needsRelogin = false
        } catch APIError.notAuthenticated {
            isSignedIn = false
            profile = nil
        } catch APIError.sessionExpired {
            needsRelogin = true
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: 会话续期

    /// 前台定时调用：token 快过期就换票，换不动就静默重登。
    func ensureSession() async {
        guard isSignedIn else {
            // 已经掉线但本机还留着凭据：直接尝试静默重登，用户无感。
            if hasSavedCredentials { await silentRelogin() }
            return
        }
        if let remaining = TokenStore.shared.secondsRemaining, remaining > 600 {
            if profile == nil { await loadProfile() }
            return
        }
        await renewSession(reason: "preemptive")
    }

    /// 换票 →（失败则）静默重登。返回是否拿到了可用 token。
    @discardableResult
    func renewSession(reason: String) async -> Bool {
        guard !isRefreshing else { return isSignedIn }
        isRefreshing = true
        defer { isRefreshing = false }

        if TokenStore.shared.refreshToken?.isEmpty == false {
            do {
                let result = try await APIClient.shared.performRefresh()
                TokenStore.shared.accessToken = result.accessToken
                TokenStore.shared.refreshToken = result.refreshToken
                TokenStore.shared.expiresAt = Date().timeIntervalSince1970 * 1000 + Double(result.expiresIn) * 1000
                isSignedIn = true
                needsRelogin = false
                NotificationCenter.default.post(name: Self.tokensChangedNotification, object: nil)
                await loadProfile()
                return true
            } catch {
                // 继续走静默重登
            }
        }

        if await silentRelogin() { return true }

        isSignedIn = TokenStore.shared.refreshToken?.isEmpty == false
        needsRelogin = true
        lastError = "登录已失效（\(reason)），需要重新登录"
        return false
    }

    /// 用 Keychain 里的凭据直接打 `/auth/login`。成功就把新 token 落库。
    @discardableResult
    func silentRelogin() async -> Bool {
        guard !isSilentRelogin else { return isSignedIn }
        isSilentRelogin = true
        defer { isSilentRelogin = false }
        guard autoRenewLogin,
              let email = TokenStore.shared.savedEmail,
              let password = TokenStore.shared.savedPassword,
              !email.isEmpty, !password.isEmpty else {
            return false
        }
        do {
            let tokens = try await SessionStore.login(email: email, password: password)
            TokenStore.shared.accessToken = tokens.accessToken
            TokenStore.shared.refreshToken = tokens.refreshToken
            TokenStore.shared.expiresAt = Date().timeIntervalSince1970 * 1000 + Double(tokens.expiresIn) * 1000
            if let user = tokens.user { profile = user }
            isSignedIn = true
            needsRelogin = false
            lastError = nil
            NotificationCenter.default.post(name: Self.tokensChangedNotification, object: nil)
            await loadProfile()
            return true
        } catch {
            lastError = "自动重登失败：\(error.localizedDescription)"
            return false
        }
    }

    /// 与站点 `POST /api/v1/auth/login` 完全一致的登录调用（不经过 APIClient，
    /// 避免 401 处理递归）。
    static func login(email: String, password: String) async throws -> LoginResponse {
        guard let url = URL(string: APIClient.apiPrefix + "/auth/login") else {
            throw APIError.badResponse
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(APIClient.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["email": email, "password": password])

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
        let object = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any]
        let code = object?["code"] as? Int
        guard (200..<300).contains(http.statusCode), code == 0,
              let payload = object?["data"] else {
            let message = (object?["message"] as? String) ?? "HTTP \(http.statusCode)"
            throw APIError.server(code: http.statusCode, message: message, reason: object?["reason"] as? String)
        }
        let payloadData = try JSONSerialization.data(withJSONObject: payload, options: [.fragmentsAllowed])
        return try JSONDecoder().decode(LoginResponse.self, from: payloadData)
    }

    // MARK: 自动续期循环

    func startAutoRenewLoop() {
        guard autoRenewTask == nil else { return }
        autoRenewTask = Task { [weak self] in
            var ticks = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60 * 1_000_000_000)
                guard let self = self else { return }
                ticks += 1
                if !self.isSignedIn {
                    // 每 5 分钟给一次静默重登机会（有凭据的情况下）。
                    if ticks % 5 == 0, self.hasSavedCredentials { await self.silentRelogin() }
                    continue
                }
                if let remaining = TokenStore.shared.secondsRemaining, remaining < 600 {
                    await self.renewSession(reason: "timer")
                }
            }
        }
    }

    func stopAutoRenewLoop() {
        autoRenewTask?.cancel()
        autoRenewTask = nil
    }

    // MARK: Sign out

    func markSignedOut(preserveCredentials: Bool = true) {
        if preserveCredentials {
            let email = TokenStore.shared.savedEmail
            let password = TokenStore.shared.savedPassword
            TokenStore.shared.clearAll()
            TokenStore.shared.savedEmail = email
            TokenStore.shared.savedPassword = password
        } else {
            TokenStore.shared.clearAll()
        }
        isSignedIn = false
        profile = nil
    }

    func signOut() async {
        let refreshToken = TokenStore.shared.refreshToken
        if TokenStore.shared.accessToken?.isEmpty == false {
            _ = try? await APIClient.shared.request("POST", "/auth/logout",
                                                     body: ["refresh_token": refreshToken ?? ""],
                                                     allowRefresh: false)
        }
        markSignedOut(preserveCredentials: false)
        needsRelogin = false
    }
}