import SwiftUI

@main
struct AIHubApp: App {
    @StateObject private var manager = ConsoleWebManager()
    @StateObject private var session = SessionStore.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(manager)
                .environmentObject(session)
                .task {
                    // 冷启动：token 已过期就先换票再渲染，避免第一屏闪一下登录态。
                    await session.ensureSession()
                    manager.syncTokensToWebView()
                }
                .onChange(of: scenePhase) { phase in
                    switch phase {
                    case .active:
                        session.startAutoRenewLoop()
                        Task {
                            await session.ensureSession()
                            manager.syncTokensToWebView()
                        }
                    case .background, .inactive:
                        session.stopAutoRenewLoop()
                    @unknown default:
                        break
                    }
                }
        }
    }
}