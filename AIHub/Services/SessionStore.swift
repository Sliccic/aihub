import Foundation
import SwiftUI

/// Central session state: the app is "logged in" exactly when the same
/// `auth_token` the website stores in localStorage is present.
@MainActor
final class SessionStore: ObservableObject {
    static let shared = SessionStore()

    @Published var isSignedIn: Bool
    @Published var profile: UserProfile?
    @Published var lastError: String?

    private init() {
        let hasToken = TokenStore.shared.accessToken?.isEmpty == false
        self.isSignedIn = hasToken
    }

    // MARK: Web login bridge

    struct WebSessionSnapshot: Decodable {
        let auth_token: String?
        let refresh_token: String?
        let token_expires_at: Double?
        let email: String?
        let user_id: Int64?
    }

    /// Called by the webview bridge with the live localStorage session.
    func adoptWebSessionJSON(_ raw: String) {
        let decoder = JSONDecoder()
        guard let data = raw.data(using: .utf8),
              let snapshot = try? decoder.decode(WebSessionSnapshot.self, from: data) else {
            return
        }

        guard let token = snapshot.auth_token, !token.isEmpty else {
            // The website dropped its session (expired / logged out elsewhere).
            if isSignedIn {
                TokenStore.shared.clearAll()
                isSignedIn = false
                profile = nil
            }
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

        if !isSignedIn {
            isSignedIn = true
        }
        if changed || profile == nil {
            Task { await loadProfile() }
        }
    }

    // MARK: Profile

    func loadProfile() async {
        do {
            profile = try await APIClient.shared.get(UserProfile.self, path: "/user/profile")
            lastError = nil
        } catch APIError.notAuthenticated {
            isSignedIn = false
            profile = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: Sign out

    func markSignedOut() {
        TokenStore.shared.clearAll()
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
        markSignedOut()
    }
}