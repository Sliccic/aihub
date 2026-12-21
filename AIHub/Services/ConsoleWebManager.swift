import SwiftUI
import UIKit
import WebKit

private final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?
    init(_ delegate: WKScriptMessageHandler) {
        self.delegate = delegate
    }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

/// Route-driven console browser.
///
/// Every native button navigates the webview to the *exact* SPA path of the
/// same function on https://aihub.dog (paths lifted verbatim from the site's
/// vue-router table). After each navigation the manager verifies
/// `location.pathname` against the expected route and surfaces any mismatch,
/// so a wrong landing page can never pass silently.
@MainActor
final class ConsoleWebManager: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    @Published var activeSection: ConsoleSection = .dashboard
    @Published var canGoBack: Bool = false
    @Published var canGoForward: Bool = false
    @Published var currentURL: URL?
    @Published var currentPath: String = "/"
    @Published var isLoading: Bool = false
    @Published var loadErrorMessage: String?
    @Published var expectedPath: String?
    @Published var routeMismatchMessage: String?
    @Published var lastNavigationTitle: String = ""

    

    let webView: WKWebView
    private let refreshControl = UIRefreshControl()
    private var tokenObserver: NSObjectProtocol?
    private var lastReseedAt: Date?
    private var backObs: NSKeyValueObservation?
    private var forwardObs: NSKeyValueObservation?
    private var urlObs: NSKeyValueObservation?
    private var loadingObs: NSKeyValueObservation?

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.defaultWebpagePreferences.allowsContentJavaScript = true

        // 1) hide the site's own chrome that duplicates the native UI
        //    (top progress bar, off-canvas sidebar, its hamburger trigger and
        //    the drawer backdrop) — the app already has its own dock, so the
        //    website's mobile drawer would only double up.
        // 2) observe SPA route changes and stream the live localStorage
        //    session (auth_token / refresh_token) back to the native layer.
        let injectJS = """
        (function() {
            var style = document.createElement('style');
            style.textContent = [
                '.navigation-progress-bar{display:none !important;opacity:0 !important;}',
                '@media (max-width:1023px){',
                '  aside.sidebar{display:none !important;}',
                '  header button[class*="btn-icon"][class*="lg:hidden"]{display:none !important;}',
                '  div[class*="bg-black/50"][class*="fixed"]{display:none !important;}',
                '}'
            ].join('');
            (document.head || document.documentElement).appendChild(style);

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
                    window.webkit.messageHandlers.sessionSnapshot.postMessage(JSON.stringify(payload));
                } catch (e) {}
            }

            function notify() {
                try {
                    window.webkit.messageHandlers.routeChanged.postMessage(window.location.href);
                } catch (e) {}
                snapshot();
            }

            if (!window.__aihubRouteHooked) {
                window.__aihubRouteHooked = true;
                var origPush = history.pushState;
                history.pushState = function() {
                    var res = origPush.apply(this, arguments);
                    notify();
                    return res;
                };
                var origReplace = history.replaceState;
                history.replaceState = function() {
                    var res = origReplace.apply(this, arguments);
                    notify();
                    return res;
                };
                window.addEventListener('popstate', notify);
            }
            notify();
        })();
        """
        let userScript = WKUserScript(source: injectJS, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        config.userContentController.addUserScript(userScript)

        // 登录持久化：SPA 启动前先把 Keychain 里的 token 写回 localStorage，
        // 同时挂钩 fetch/XHR 抓取登录表单里的账号密码（用于换网后静默重登）。
        config.userContentController.addUserScript(
            WKUserScript(source: ConsoleWebManager.bootstrapScript(),
                         injectionTime: .atDocumentStart,
                         forMainFrameOnly: true)
        )

        self.webView = WKWebView(frame: .zero, configuration: config)
        super.init()

        config.userContentController.add(WeakScriptHandler(self), name: "routeChanged")
        config.userContentController.add(WeakScriptHandler(self), name: "sessionSnapshot")
        config.userContentController.add(WeakScriptHandler(self), name: "credentialsSnapshot")

        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.customUserAgent = APIClient.userAgent
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.bounces = true

        // token 换新（定时续期 / 静默重登）后把 localStorage 同步成同一份。
        tokenObserver = NotificationCenter.default.addObserver(
            forName: SessionStore.tokensChangedNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.syncTokensToWebView() }
        }

        refreshControl.addTarget(self, action: #selector(handleRefresh), for: .valueChanged)
        webView.scrollView.refreshControl = refreshControl

        backObs = webView.observe(\.canGoBack, options: [.new]) { [weak self] wv, _ in
            Task { @MainActor in self?.canGoBack = wv.canGoBack }
        }
        forwardObs = webView.observe(\.canGoForward, options: [.new]) { [weak self] wv, _ in
            Task { @MainActor in self?.canGoForward = wv.canGoForward }
        }
        urlObs = webView.observe(\.url, options: [.new]) { [weak self] wv, _ in
            Task { @MainActor in self?.currentURL = wv.url }
        }
        loadingObs = webView.observe(\.isLoading, options: [.new]) { [weak self] wv, _ in
            Task { @MainActor in self?.isLoading = wv.isLoading }
        }

        navigate(to: .dashboard)
    }

    // MARK: 会话注入（登录持久化）

    private static func jsLiteral(_ value: String) -> String {
        var escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
        escaped = escaped
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
        return "\"" + escaped + "\""
    }

    /// 页面启动前把 Keychain 的 token 写回 localStorage（系统的 WebKit 存储会
    /// 被回收，网页侧因此丢掉登录态，而原生侧 token 还是好的），并挂钩登录请求。
    static func bootstrapScript(includeTokens: Bool = true) -> String {
        let token = TokenStore.shared.accessToken ?? ""
        let refresh = TokenStore.shared.refreshToken ?? ""
        let expires = TokenStore.shared.expiresAt ?? 0

        return """
        (function() {
            try {
                if (\(includeTokens ? "true" : "false") && (\(jsLiteral(token)).length > 0) {
                    localStorage.setItem('auth_token', \(jsLiteral(token)));
                    localStorage.setItem('refresh_token', \(jsLiteral(refresh)));
                    localStorage.setItem('token_expires_at', String(\(Int64(expires))));
                }
            } catch (e) {}

            if (window.__aihubCredHooked) { return; }
            window.__aihubCredHooked = true;

            function report(email, password) {
                try {
                    window.webkit.messageHandlers.credentialsSnapshot.postMessage(
                        JSON.stringify({ email: email, password: password }));
                } catch (e) {}
            }
            function parseBody(body) {
                try {
                    if (typeof body === 'string') { return JSON.parse(body); }
                    if (body && typeof body === 'object' && body.email && body.password) {
                        return { email: body.email, password: body.password };
                    }
                } catch (e) {}
                return null;
            }
            var originalFetch = window.fetch;
            if (originalFetch) {
                window.fetch = function(input, init) {
                    try {
                        var url = (typeof input === 'string') ? input : ((input && input.url) || '');
                        if (url.indexOf('/auth/login') >= 0 && init && init.body) {
                            var body = parseBody(init.body);
                            if (body && body.email && body.password) { report(body.email, body.password); }
                        }
                    } catch (e) {}
                    return originalFetch.apply(this, arguments);
                };
            }
            var originalOpen = XMLHttpRequest.prototype.open;
            var originalSend = XMLHttpRequest.prototype.send;
            XMLHttpRequest.prototype.open = function(method, url) {
                this.__aihubURL = url;
                return originalOpen.apply(this, arguments);
            };
            XMLHttpRequest.prototype.send = function(body) {
                try {
                    if (this.__aihubURL && String(this.__aihubURL).indexOf('/auth/login') >= 0 && body) {
                        var parsed = parseBody(body);
                        if (parsed && parsed.email && parsed.password) { report(parsed.email, parsed.password); }
                    }
                } catch (e) {}
                return originalSend.apply(this, arguments);
            };
        })();
        """
    }

    /// token 换新之后把 localStorage 拉回同一份，避免网页侧还在用旧票。
    func syncTokensToWebView() {
        guard let token = TokenStore.shared.accessToken, !token.isEmpty else { return }
        let script = """
        try {
            localStorage.setItem('auth_token', \(Self.jsLiteral(token)));
            localStorage.setItem('refresh_token', \(Self.jsLiteral(TokenStore.shared.refreshToken ?? "")));
            localStorage.setItem('token_expires_at', String(\(Int64(TokenStore.shared.expiresAt ?? 0))));
        } catch (e) {}
        """
        webView.evaluateJavaScript(script, completionHandler: nil)
    }

    // MARK: Attachment

    func attach(to container: UIView) {
        if webView.superview !== container {
            webView.removeFromSuperview()
            container.addSubview(webView)
            NSLayoutConstraint.activate([
                webView.topAnchor.constraint(equalTo: container.topAnchor),
                webView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                webView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                webView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
            ])
        }
    }

    // MARK: Navigation (route-exact)

    /// Navigate to the site's own route for this section.
    func navigate(to section: ConsoleSection, force: Bool = false) {
        activeSection = section
        lastNavigationTitle = section.title
        navigate(path: section.path, title: section.title, force: force)
    }

    /// Navigate to any console path (e.g. "/login").
    func navigate(path: String, title: String, force: Bool = false) {
        loadErrorMessage = nil
        routeMismatchMessage = nil
        expectedPath = path

        let target = APIClient.siteURL(path: path)
        if !force,
           let current = webView.url,
           current.host?.lowercased() == "aihub.dog",
           current.path == path {
            return // already exactly there
        }
        webView.load(URLRequest(url: target))
    }

    // MARK: Login hand-off

    /// The login cover runs in its own WKWebView (same `WKWebsiteDataStore`, so
    /// the website's own localStorage tokens are shared). When it closes after a
    /// successful sign-in the underlying page is still the pre-login render —
    /// force a re-navigation of the *live route* so the SPA boots authenticated
    /// on exactly the page the user was looking at, instead of whatever the
    /// login flow redirected to.
    func refreshAfterLogin() {
        guard SessionStore.shared.isSignedIn else { return }
        let landing = ["/login", "/home", "/"]
        if let livePath = webView.url?.path, !landing.contains(livePath) {
            // Re-enter the page the user was actually on, now authenticated.
            navigate(path: livePath, title: lastNavigationTitle, force: true)
        } else {
            navigate(to: activeSection, force: true)
        }
    }

    func goBack() { webView.goBack() }

    func reload() {
        loadErrorMessage = nil
        if webView.url != nil {
            webView.reload()
        } else {
            navigate(to: .dashboard, force: true)
        }
    }

    func clearCacheAndReload() {
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast) { [weak self] in
            Task { @MainActor in
                TokenStore.shared.clearAll()
                SessionStore.shared.markSignedOut(preserveCredentials: false)
                // Reload a console route rather than pushing `/login` into the
                // console webview: the site performs that redirect itself when
                // the session is gone, and `verifyRoute` treats it as expected.
                self?.navigate(to: .dashboard, force: true)
            }
        }
    }

    // MARK: Route verification

    /// After a page settles, assert the live path equals the expected route.
    private func verifyRoute() {
        guard let expected = expectedPath else { return }
        webView.evaluateJavaScript("window.location.pathname", completionHandler: { [weak self] result, _ in
            let actual = result as? String ?? ""
            Task { @MainActor in
                guard let self = self else { return }
                self.currentPath = actual
                let redirectedToIntro = actual == "/" || actual == "/home" || actual == "/login"
                if actual != expected && !redirectedToIntro {
                    self.routeMismatchMessage = "期望路由 \(expected)，实际落在 \(actual)"
                } else {
                    self.routeMismatchMessage = nil
                }
            }
        })
    }

    @objc private func handleRefresh() {
        webView.reload()
    }

    // MARK: WKScriptMessageHandler

    nonisolated func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        let name = message.name
        let body = message.body
        Task { @MainActor in
            if name == "routeChanged", let urlStr = body as? String, let url = URL(string: urlStr) {
                self.currentURL = url
                self.currentPath = url.path
            } else if name == "sessionSnapshot", let raw = body as? String {
                SessionStore.shared.adoptWebSessionJSON(raw)
            } else if name == "credentialsSnapshot", let raw = body as? String {
                SessionStore.shared.captureCredentialsJSON(raw)
            }
        }
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        refreshControl.endRefreshing()
        loadErrorMessage = nil
        currentURL = webView.url
        if let url = webView.url { currentPath = url.path }
        verifyRoute()
        reseedIfKickedToLogin()
    }

    /// 站点把页面踢到 `/login`，但原生侧 token 还在：说明是 WebView 的
    /// localStorage 被系统清掉了。补种 token 后重新进入原路由（20 秒内只做一次，
    /// 防止 token 真的失效时来回弹）。
    private func reseedIfKickedToLogin() {
        guard currentPath == "/login",
              TokenStore.shared.accessToken?.isEmpty == false else { return }
        if let last = lastReseedAt, Date().timeIntervalSince(last) < 20 { return }
        lastReseedAt = Date()
        syncTokensToWebView()
        let target = expectedPath ?? activeSection.path
        navigate(path: target, title: lastNavigationTitle, force: true)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        refreshControl.endRefreshing()
        handleError(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        refreshControl.endRefreshing()
        handleError(error)
    }

    private func handleError(_ error: Error) {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            return
        }
        loadErrorMessage = error.localizedDescription
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url,
              let scheme = url.scheme?.lowercased() else {
            decisionHandler(.allow)
            return
        }
        if ["http", "https", "about", "blob", "data"].contains(scheme) {
            decisionHandler(.allow)
        } else {
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
        }
    }

    // MARK: WKUIDelegate

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if navigationAction.targetFrame == nil {
            webView.load(navigationAction.request)
        }
        return nil
    }

    private func topPresenter() -> UIViewController? {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController else {
            return nil
        }
        var current = root
        while let presented = current.presentedViewController {
            current = presented
        }
        return current
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler() })
        if let presenter = topPresenter() {
            presenter.present(alert, animated: true)
        } else {
            completionHandler()
        }
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler(true) })
        if let presenter = topPresenter() {
            presenter.present(alert, animated: true)
        } else {
            completionHandler(false)
        }
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (String?) -> Void
    ) {
        let alert = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        alert.addTextField { $0.text = defaultText }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(nil) })
        alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in
            completionHandler(alert.textFields?.first?.text)
        })
        if let presenter = topPresenter() {
            presenter.present(alert, animated: true)
        } else {
            completionHandler(nil)
        }
    }
}