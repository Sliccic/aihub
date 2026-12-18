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

@MainActor
final class ConsoleWebManager: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    @Published var activeSection: ConsoleSection = .dashboard
    @Published var canGoBack: Bool = false
    @Published var canGoForward: Bool = false
    @Published var currentURL: URL?
    @Published var loadErrorMessage: String?
    @Published var routeBindings: [String: String] = [:]

    let webView: WKWebView
    private let refreshControl = UIRefreshControl()
    private var backObs: NSKeyValueObservation?
    private var forwardObs: NSKeyValueObservation?
    private var urlObs: NSKeyValueObservation?
    private var pendingAutoLearnSection: ConsoleSection?

    private let homeURL = URL(string: "https://aihub.dog")!
    private let bindingsStorageKey = "aihub_section_route_bindings"

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.defaultWebpagePreferences.allowsContentJavaScript = true

        // Hide the website's own top loading bar and observe SPA route changes
        let injectJS = """
        (function() {
            var style = document.createElement('style');
            style.textContent = '.navigation-progress-bar { display: none !important; opacity: 0 !important; }';
            (document.head || document.documentElement).appendChild(style);

            if (!window.__aihubRouteHooked) {
                window.__aihubRouteHooked = true;
                var notify = function() {
                    try {
                        window.webkit.messageHandlers.routeChanged.postMessage(window.location.href);
                    } catch (e) {}
                };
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
        })();
        """
        let userScript = WKUserScript(source: injectJS, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        config.userContentController.addUserScript(userScript)

        self.webView = WKWebView(frame: .zero, configuration: config)
        super.init()

        if let saved = UserDefaults.standard.dictionary(forKey: bindingsStorageKey) as? [String: String] {
            self.routeBindings = saved
        }

        config.userContentController.add(WeakScriptHandler(self), name: "routeChanged")

        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.bounces = true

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

        webView.load(URLRequest(url: homeURL))
    }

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

    func selectSection(_ section: ConsoleSection) {
        activeSection = section

        if let savedURLString = routeBindings[section.rawValue],
           let targetURL = URL(string: savedURLString) {
            if webView.url?.absoluteString != targetURL.absoluteString {
                webView.load(URLRequest(url: targetURL))
            }
            return
        }

        triggerWebMenuSelection(for: section)
    }

    func bindCurrentURL(to section: ConsoleSection) {
        guard let url = currentURL ?? webView.url,
              let host = url.host?.lowercased(),
              host == "aihub.dog" || host.hasSuffix(".aihub.dog") else {
            return
        }
        routeBindings[section.rawValue] = url.absoluteString
        UserDefaults.standard.set(routeBindings, forKey: bindingsStorageKey)
    }

    func clearRouteBindings() {
        routeBindings.removeAll()
        UserDefaults.standard.removeObject(forKey: bindingsStorageKey)
    }

    func goBack() { webView.goBack() }

    func reload() {
        loadErrorMessage = nil
        if webView.url != nil {
            webView.reload()
        } else {
            webView.load(URLRequest(url: homeURL))
        }
    }

    func loadHome() {
        loadErrorMessage = nil
        activeSection = .dashboard
        webView.load(URLRequest(url: homeURL))
    }

    func clearCacheAndReload() {
        clearRouteBindings()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast) { [weak self] in
            Task { @MainActor in
                self?.loadHome()
            }
        }
    }

    private func triggerWebMenuSelection(for section: ConsoleSection) {
        guard let host = webView.url?.host?.lowercased(),
              host == "aihub.dog" || host.hasSuffix(".aihub.dog"),
              let jsonData = try? JSONSerialization.data(withJSONObject: section.matchKeywords),
              let jsonArray = String(data: jsonData, encoding: .utf8) else {
            return
        }

        pendingAutoLearnSection = section

        // 1) Try clicking a matching menu item if mounted in DOM;
        // 2) If hidden inside a collapsed mobile drawer, open the drawer toggle first, click, and close.
        let script = """
        (function() {
            var targets = \(jsonArray);
            function norm(s) { return (s || '').replace(/\\s+/g, ' ').trim(); }
            function findAndClick() {
                var nodes = document.querySelectorAll('a, button, li, [role="menuitem"], nav span, aside span');
                for (var i = 0; i < nodes.length; i++) {
                    var el = nodes[i];
                    var txt = norm(el.innerText || el.textContent);
                    if (targets.indexOf(txt) !== -1) {
                        var clickable = el.closest('a, button, [role="menuitem"], li') || el;
                        clickable.click();
                        return true;
                    }
                }
                return false;
            }

            if (findAndClick()) { return 'clicked_direct'; }

            var toggles = document.querySelectorAll('header button, nav button, button[aria-label*="menu" i], button[aria-label*="菜单"]');
            for (var j = 0; j < toggles.length; j++) {
                var btn = toggles[j];
                if (btn.offsetParent !== null && btn.querySelector('svg')) {
                    btn.click();
                    setTimeout(function() {
                        var ok = findAndClick();
                        if (ok) {
                            setTimeout(function() {
                                var backdrop = document.querySelector('.fixed.inset-0, [data-drawer-backdrop]');
                                if (backdrop) { backdrop.click(); }
                            }, 80);
                        }
                    }, 160);
                    return 'opened_drawer';
                }
            }
            return 'not_found';
        })();
        """
        webView.evaluateJavaScript(script, completionHandler: nil)
    }

    @objc private func handleRefresh() {
        webView.reload()
    }

    // MARK: - WKScriptMessageHandler

    nonisolated func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "routeChanged",
              let urlStr = message.body as? String,
              let newURL = URL(string: urlStr) else {
            return
        }
        Task { @MainActor in
            self.currentURL = newURL
            if let pending = self.pendingAutoLearnSection,
               let host = newURL.host?.lowercased(),
               (host == "aihub.dog" || host.hasSuffix(".aihub.dog")),
               newURL.path != "/" && !newURL.path.isEmpty {
                self.routeBindings[pending.rawValue] = newURL.absoluteString
                UserDefaults.standard.set(self.routeBindings, forKey: self.bindingsStorageKey)
                self.pendingAutoLearnSection = nil
            }
        }
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        refreshControl.endRefreshing()
        loadErrorMessage = nil
        currentURL = webView.url

        if let pending = pendingAutoLearnSection,
           let url = webView.url,
           let host = url.host?.lowercased(),
           (host == "aihub.dog" || host.hasSuffix(".aihub.dog")),
           url.path != "/" && !url.path.isEmpty {
            routeBindings[pending.rawValue] = url.absoluteString
            UserDefaults.standard.set(routeBindings, forKey: bindingsStorageKey)
            pendingAutoLearnSection = nil
        } else if activeSection != .dashboard {
            triggerWebMenuSelection(for: activeSection)
        }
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

    // MARK: - WKUIDelegate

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
