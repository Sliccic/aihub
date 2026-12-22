import SwiftUI

/// 全局导航：让「工作台」里的入口能切到「接口」下的对应页面，
/// 而不是在工作台导航栈里再压一份同名页面。
final class ConsoleRouter: ObservableObject {
    static let shared = ConsoleRouter()

    @Published var tab: ConsoleTab = .workspace
    @Published var workspaceSection: ConsoleSection = .dashboard
    @Published var apiSection: ConsoleSection = .apiKeys

    /// 打开某个网站路由对应的原生页：自动选到它所属的底部 tab 与分段。
    func open(_ section: ConsoleSection) {
        if ConsoleSection.apiItems.contains(section) {
            apiSection = section
            tab = .api
        } else if ConsoleSection.workspaceItems.contains(section) {
            workspaceSection = section
            tab = .workspace
        } else if ConsoleSection.subscriptionItems.contains(section)
                    || ConsoleSection.orderItems.contains(section) {
            tab = .billing
        } else {
            tab = .mine
        }
        Haptics.selection()
    }

    /// 接口 → 用量（与工作台「使用记录」同一张表）。
    func openUsage() {
        open(.usageLogs)
    }
}
