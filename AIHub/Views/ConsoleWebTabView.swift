import SwiftUI
import UIKit
import WebKit

struct ConsoleWebTabView: View {
    @EnvironmentObject private var store: ChatStore
    @Binding var selectedTab: Int

    @StateObject private var webModel = ConsoleWebViewModel()
    @State private var showImportSheet: Bool = false
    @State private var clipboardKeyCandidate: String = ""
    @State private var showGuideAlert: Bool = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if webModel.isLoading {
                    ProgressView(value: webModel.estimatedProgress)
                        .progressViewStyle(.linear)
                        .tint(Color(red: 0.01, green: 0.43, blue: 0.72))
                }

                ConsoleWebViewRepresentable(model: webModel, initialURL: URL(string: "https://aihub.dog")!)
            }
            .navigationTitle("AIHub 控制台")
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
                        let clip = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        clipboardKeyCandidate = clip
                        showImportSheet = true
                    } label: {
                        Label("导入Key", systemImage: "key.viewfinder")
                    }

                    Button {
                        webModel.reload()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }

                    Menu {
                        Button {
                            webModel.loadURL(URL(string: "https://aihub.dog")!)
                        } label: {
                            Label("回到首页 (aihub.dog)", systemImage: "house")
                        }
                        Button {
                            webModel.loadURL(URL(string: "https://aihub.top/tutorial")!)
                        } label: {
                            Label("打开接入教程", systemImage: "book")
                        }
                        Button {
                            showGuideAlert = true
                        } label: {
                            Label("控制台全部模块说明", systemImage: "list.bullet.rectangle")
                        }
                        Divider()
                        Button {
                            if let url = webModel.currentURL {
                                UIApplication.shared.open(url)
                            }
                        } label: {
                            Label("在 Safari 中打开", systemImage: "safari")
                        }
                        Button(role: .destructive) {
                            webModel.clearWebCache()
                        } label: {
                            Label("清除网页缓存", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .sheet(isPresented: $showImportSheet) {
                AddAPIKeySheet(prefilledKey: clipboardKeyCandidate)
            }
            .alert("控制台包含全部 11 项功能", isPresented: $showGuideAlert) {
                Button("知道了", role: .cancel) {}
            } message: {
                Text("通过网页左上角菜单可直达：仪表盘、供应商大厅、API 密钥、支持工单、使用记录、我的订阅、充值/订阅、我的订单、自助发票、兑换、邀请返利。\n\n在「API 密钥」页面复制令牌后，点击本页右上角钥匙图标即可一键导入原生对话。")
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

    weak var webView: WKWebView?

    func goBack() { webView?.goBack() }
    func goForward() { webView?.goForward() }
    func reload() { webView?.reload() }

    func loadURL(_ url: URL) {
        webView?.load(URLRequest(url: url))
    }

    func clearWebCache() {
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast) { [weak self] in
            Task { @MainActor in
                self?.reload()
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

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.defaultWebpagePreferences.allowsContentJavaScript = true

        webView = WKWebView(frame: .zero, configuration: config)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true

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
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        refreshControl.endRefreshing()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        refreshControl.endRefreshing()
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
