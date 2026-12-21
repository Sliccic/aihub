import SwiftUI
import WebKit

/// Mirrors the console webview's snapshot script: same localStorage keys, plus
/// a slow poll as a safety net for logins that do not go through
/// `history.pushState` (OAuth popups, plain form posts).
private let loginSnapshotScript = """
(function() {
    function snapshot() {
        var payload = {
            auth_token: localStorage.getItem('auth_token'),
            refresh_token: localStorage.getItem('refresh_token'),
            token_expires_at: Number(localStorage.getItem('token_expires_at')) || null,
            email: null,
            user_id: null
        };
        var raw = localStorage.getItem('auth_user');
        if (raw) {
            try {
                var user = JSON.parse(raw);
                payload.email = user.email || null;
                payload.user_id = user.id || null;
            } catch (e) {}
        }
        try {
            window.webkit.messageHandlers.loginSnapshot.postMessage(JSON.stringify(payload));
        } catch (e) {}
    }

    if (!window.__aihubLoginHooked) {
        window.__aihubLoginHooked = true;
        var origPush = history.pushState;
        history.pushState = function() {
            var res = origPush.apply(this, arguments);
            snapshot();
            return res;
        };
        var origReplace = history.replaceState;
        history.replaceState = function() {
            var res = origReplace.apply(this, arguments);
            snapshot();
            return res;
        };
        window.addEventListener('popstate', snapshot);
        setInterval(snapshot, 2000);
    }
    snapshot();
})();
"""

/// Runs the website's own `/login` page in a **dedicated** WKWebView.
///
/// Why not reuse the console webview: the shared instance is what renders the
/// page behind the cover. Handing it to `/login` means that after the site
/// redirects to `/dashboard` (or `/home`) the underlying screen is left on the
/// wrong route. A second webview keeps the console page intact.
///
/// Both webviews are built on `WKWebsiteDataStore.default()`, so the
/// `auth_token` / `refresh_token` values the site writes to localStorage land
/// in the same store — the console page only has to be re-navigated once to
/// boot authenticated. Same custom user agent as `APIClient` keeps the
/// backend's IP+User-Agent session binding intact.
struct LoginBrowser: UIViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.userContentController.add(context.coordinator, name: "loginSnapshot")
        config.userContentController.add(context.coordinator, name: "credentialsSnapshot")
        config.userContentController.addUserScript(
            WKUserScript(source: loginSnapshotScript,
                         injectionTime: .atDocumentEnd,
                         forMainFrameOnly: true)
        )
        // 登录页同样挂钩 `/auth/login` 请求，把账号密码留在 Keychain 里，
        // 供换网 / token 过期后静默重登（不往登录页回灌旧 token）。
        config.userContentController.addUserScript(
            WKUserScript(source: ConsoleWebManager.bootstrapScript(includeTokens: false),
                         injectionTime: .atDocumentStart,
                         forMainFrameOnly: true)
        )

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.customUserAgent = APIClient.userAgent
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.load(URLRequest(url: APIClient.siteURL(path: "/login")))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "loginSnapshot")
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "credentialsSnapshot")
        webView.stopLoading()
        webView.navigationDelegate = nil
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            guard let raw = message.body as? String else { return }
            switch message.name {
            case "loginSnapshot":
                Task { @MainActor in SessionStore.shared.adoptWebSessionJSON(raw) }
            case "credentialsSnapshot":
                Task { @MainActor in SessionStore.shared.captureCredentialsJSON(raw) }
            default:
                break
            }
        }
    }
}