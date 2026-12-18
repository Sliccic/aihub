import SwiftUI
import UIKit
import WebKit

@MainActor
final class ConsoleWebManager: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    @Published var activeSection: ConsoleSection = .dashboard
    @Published var canGoBack: Bool = false
    @Published var canGoForward: Bool = false
    @Published var isLoading: Bool = false
    @Published var estimatedProgress: Double = 0
    @Published var currentURL: URL?
    @Published var loadErrorMessage: String?

    let webView: WKWebView
    private let refreshControl = UIRefreshControl()
    private var progressObs: NSKeyValueObservation?
    private var backObs: NSKeyValueObservation?
    private var forwardObs: NSKeyValueObservation?
    private var urlObs: NSKeyValueObservation?

    private let homeURL = URL(string: "https://aihub.dog")!

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.defaultWebpagePreferences.allowsContentJavaScript = true

        self.webView = WKWebView(frame: .zero, configuration: config)
        super.init()

        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.isOpaque = false
        webView.backgroundColor = .systemBackground
        webView.scrollView.backgroundColor = .systemBackground
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.bounces = true

        refreshControl.addTarget(self, action: #selector(handleRefresh), for: .valueChanged)
        webView.scrollView.refreshControl = refreshControl

        progressObs = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in
            Task { @MainActor in
                self?.estimatedProgress = wv.estimatedProgress
                self?.isLoading = wv.estimatedProgress < 1.0
            }
        }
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
        triggerWebMenuSelection(keywords: section.matchKeywords)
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
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast) { [weak self] in
            Task { @MainActor in
                self?.loadHome()
            }
        }
    }

    private func triggerWebMenuSelection(keywords: [String]) {
        guard let host = webView.url?.host?.lowercased(),
              host == "aihub.dog" || host.hasSuffix(".aihub.dog"),
              let jsonData = try? JSONSerialization.data(withJSONObject: keywords),
              let jsonArray = String(data: jsonData, encoding: .utf8) else {
            return
        }

        let script = """
        (function() {
            var targets = \(jsonArray);
            var nodes = document.querySelectorAll('a, button, li, [role="menuitem"], nav span, aside span');
            for (var i = 0; i < nodes.length; i++) {
                var el = nodes[i];
                var txt = (el.innerText || el.textContent || '').trim();
                if (targets.indexOf(txt) !== -1) {
                    var clickable = el.closest('a, button, li, [role="menuitem"]') || el;
                    clickable.click();
                    return true;
                }
            }
            return false;
        })();
        """
        webView.evaluateJavaScript(script, completionHandler: nil)
    }

    @objc private func handleRefresh() {
        webView.reload()
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        refreshControl.endRefreshing()
        loadErrorMessage = nil
        if activeSection != .dashboard {
            triggerWebMenuSelection(keywords: activeSection.matchKeywords)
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
