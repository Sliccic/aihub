import SwiftUI
import UIKit
import WebKit

struct ConsoleView: View {
    @StateObject private var webModel = ConsoleWebViewModel()

    var body: some View {
        NavigationStack {
            ZStack {
                ConsoleWebViewRepresentable(
                    model: webModel,
                    initialURL: URL(string: "https://aihub.dog")!
                )
                .ignoresSafeArea(.container, edges: .bottom)

                if let err = webModel.loadErrorMessage {
                    VStack(spacing: 14) {
                        Image(systemName: "wifi.exclamationmark")
                            .font(.system(size: 36))
                            .foregroundStyle(.secondary)
                        Text("控制台加载失败")
                            .font(.headline)
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                        Button("重新加载") {
                            webModel.reloadOrHome()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color(red: 0.01, green: 0.43, blue: 0.72))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.systemBackground))
                }
            }
            .overlay(alignment: .top) {
                if webModel.isLoading {
                    ProgressView(value: webModel.estimatedProgress)
                        .progressViewStyle(.linear)
                        .tint(Color(red: 0.01, green: 0.43, blue: 0.72))
                }
            }
            .navigationTitle("AIHub")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button {
                        webModel.goBack()
                    } label: {
                        Image(systemName: "chevron.backward")
                    }
                    .disabled(!webModel.canGoBack)

                    Button {
                        webModel.goForward()
                    } label: {
                        Image(systemName: "chevron.forward")
                    }
                    .disabled(!webModel.canGoForward)
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        webModel.reload()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }

                    Menu {
                        Button {
                            webModel.loadURL(URL(string: "https://aihub.dog")!)
                        } label: {
                            Label("回到控制台首页", systemImage: "house")
                        }
                        Button {
                            if let url = webModel.currentURL ?? URL(string: "https://aihub.dog") {
                                UIApplication.shared.open(url)
                            }
                        } label: {
                            Label("在 Safari 中打开", systemImage: "safari")
                        }
                        Divider()
                        Button(role: .destructive) {
                            webModel.clearWebCache()
                        } label: {
                            Label("清除登录与网页缓存", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        }
    }
}

@MainActor
final class ConsoleWebViewModel: ObservableObject {
    @Published var canGoBack: Bool = false
    @Published var canGoForward: Bool = false
    @Published var isLoading: Bool = false
    @Published var estimatedProgress: Double = 0
    @Published var currentURL: URL?
    @Published var loadErrorMessage: String?

    weak var webView: WKWebView?

    func goBack() { webView?.goBack() }
    func goForward() { webView?.goForward() }

    func reload() {
        loadErrorMessage = nil
        webView?.reload()
    }

    func reloadOrHome() {
        loadErrorMessage = nil
        if webView?.url != nil {
            webView?.reload()
        } else {
            loadURL(URL(string: "https://aihub.dog")!)
        }
    }

    func loadURL(_ url: URL) {
        loadErrorMessage = nil
        webView?.load(URLRequest(url: url))
    }

    func clearWebCache() {
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast) { [weak self] in
            Task { @MainActor in
                self?.loadURL(URL(string: "https://aihub.dog")!)
            }
        }
    }
}

private struct ConsoleWebViewRepresentable: UIViewControllerRepresentable {
    let model: ConsoleWebViewModel
    let initialURL: URL

    func makeUIViewController(context: Context) -> ConsoleWebHostController {
        ConsoleWebHostController(model: model, initialURL: initialURL)
    }

    func updateUIViewController(_ uiViewController: ConsoleWebHostController, context: Context) {}
}

final class ConsoleWebHostController: UIViewController, WKNavigationDelegate, WKUIDelegate {
    private let model: ConsoleWebViewModel
    private let initialURL: URL
    private var webView: WKWebView!
    private let refreshControl = UIRefreshControl()
    private var progressObs: NSKeyValueObservation?
    private var backObs: NSKeyValueObservation?
    private var forwardObs: NSKeyValueObservation?
    private var urlObs: NSKeyValueObservation?

    init(model: ConsoleWebViewModel, initialURL: URL) {
        self.model = model
        self.initialURL = initialURL
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        progressObs?.invalidate()
        backObs?.invalidate()
        forwardObs?.invalidate()
        urlObs?.invalidate()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.defaultWebpagePreferences.allowsContentJavaScript = true

        webView = WKWebView(frame: .zero, configuration: config)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.bounces = true

        refreshControl.addTarget(self, action: #selector(handleRefresh), for: .valueChanged)
        webView.scrollView.refreshControl = refreshControl

        view.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.topAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        model.webView = webView

        progressObs = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in
            Task { @MainActor in
                self?.model.estimatedProgress = wv.estimatedProgress
                self?.model.isLoading = wv.estimatedProgress < 1.0
            }
        }
        backObs = webView.observe(\.canGoBack, options: [.new]) { [weak self] wv, _ in
            Task { @MainActor in self?.model.canGoBack = wv.canGoBack }
        }
        forwardObs = webView.observe(\.canGoForward, options: [.new]) { [weak self] wv, _ in
            Task { @MainActor in self?.model.canGoForward = wv.canGoForward }
        }
        urlObs = webView.observe(\.url, options: [.new]) { [weak self] wv, _ in
            Task { @MainActor in self?.model.currentURL = wv.url }
        }

        webView.load(URLRequest(url: initialURL))
    }

    @objc private func handleRefresh() {
        webView.reload()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        refreshControl.endRefreshing()
        Task { @MainActor in
            model.loadErrorMessage = nil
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
        Task { @MainActor in
            model.loadErrorMessage = error.localizedDescription
        }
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

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler() })
        present(alert, animated: true)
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
        present(alert, animated: true)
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
        present(alert, animated: true)
    }
}
