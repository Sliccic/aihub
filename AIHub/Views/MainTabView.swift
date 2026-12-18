import SwiftUI
import UIKit

struct MainTabView: View {
    @EnvironmentObject private var manager: ConsoleWebManager
    @EnvironmentObject private var session: SessionStore
    @AppStorage("aihub_dark_mode") private var isDarkMode: Bool = false
    @State private var selectedTab: ConsoleTab = .workspace
    @Namespace private var dockNamespace

    private var activeScheme: ColorScheme {
        isDarkMode ? .dark : .light
    }

    var body: some View {
        ZStack {
            AIHubTheme.pageGradient(for: activeScheme)
                .ignoresSafeArea()

            Group {
                switch selectedTab {
                case .workspace:
                    NavigationStack {
                        SegmentedConsoleTab(sections: ConsoleSection.workspaceItems,
                                            initialSection: .dashboard)
                    }
                case .api:
                    NavigationStack {
                        SegmentedConsoleTab(sections: ConsoleSection.apiItems,
                                            initialSection: .apiKeys)
                    }
                case .billing:
                    NavigationStack {
                        BillingMenuView()
                    }
                case .mine:
                    NavigationStack {
                        MineMenuView(isDarkMode: $isDarkMode)
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                LiquidGlassTabDock(selectedTab: $selectedTab, namespace: dockNamespace)
            }
        }
        .tint(isDarkMode ? AIHubTheme.tealDarkHighlight : AIHubTheme.teal)
        .preferredColorScheme(activeScheme)
        .onChange(of: selectedTab) { _ in
            Haptics.selection()
        }
    }
}

// MARK: - Segmented tabs (仪表盘/供应商 · 密钥/用量)

private struct SegmentedConsoleTab: View {
    @EnvironmentObject private var manager: ConsoleWebManager
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var segNamespace

    let sections: [ConsoleSection]
    @State private var currentSection: ConsoleSection

    init(sections: [ConsoleSection], initialSection: ConsoleSection) {
        self.sections = sections
        _currentSection = State(initialValue: initialSection)
    }

    var body: some View {
        ZStack {
            sectionContent
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                Spacer()
                LiquidGlassSegmentedPill(sections: sections,
                                         selection: $currentSection,
                                         namespace: segNamespace)
                Spacer()
            }
            .padding(.top, 4)
            .padding(.bottom, 8)
        }
    }

    @ViewBuilder
    private var sectionContent: some View {
        switch currentSection {
        case .dashboard:
            DashboardView()
        case .apiKeys:
            KeysView()
        default:
            EmbeddedWebRoute(section: currentSection)
        }
    }
}

/// Console webview embedded under the floating segmented pill.
private struct EmbeddedWebRoute: View {
    @EnvironmentObject private var manager: ConsoleWebManager
    let section: ConsoleSection

    var body: some View {
        ConsoleWebSlot()
            .ignoresSafeArea(edges: .bottom)
            .onAppear {
                manager.navigate(to: section)
            }
    }
}

// MARK: - Tab 3: 资产

private struct BillingMenuView: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        List {
            Section("订阅与充值") {
                ForEach(ConsoleSection.subscriptionItems) { item in
                    destinationRow(item)
                }
            }

            Section("订单与权益") {
                ForEach(ConsoleSection.orderItems) { item in
                    destinationRow(item)
                }
            }

            Section("扩展功能") {
                destinationRow(.keyUsage)
                destinationRow(.availableChannels)
                destinationRow(.channelStatus)
                destinationRow(.batchImage)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.clear)
        .navigationTitle("资产")
        .navigationBarTitleDisplayMode(.large)
        .toolbarBackground(.hidden, for: .navigationBar)
    }

    @ViewBuilder
    private func destinationRow(_ item: ConsoleSection) -> some View {
        switch item {
        case .redeem:
            SectionNavRow(item: item) {
                RedeemView()
            }
            .listRowBackground(AIHubTheme.cardBackground(for: colorScheme))
            .listRowSeparatorTint(AIHubTheme.separator(for: colorScheme))
        default:
            SectionNavRow(item: item) {
                WebRouteView(section: item)
            }
            .listRowBackground(AIHubTheme.cardBackground(for: colorScheme))
            .listRowSeparatorTint(AIHubTheme.separator(for: colorScheme))
        }
    }
}

// MARK: - Tab 4: 我的

private struct MineMenuView: View {
    @EnvironmentObject private var manager: ConsoleWebManager
    @EnvironmentObject private var session: SessionStore
    @Environment(\.colorScheme) private var colorScheme
    @Binding var isDarkMode: Bool
    @State private var showLoginCover: Bool = false

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    Image("BrandLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 54, height: 54)
                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .strokeBorder(AIHubTheme.separator(for: colorScheme), lineWidth: 0.5)
                        )

                    VStack(alignment: .leading, spacing: 3) {
                        Text(session.profile?.username ?? session.profile?.email ?? "未登录")
                            .font(.title3.weight(.bold))
                            .lineLimit(1)
                        if session.isSignedIn {
                            Text(String(format: "余额 $%.2f", session.profile?.balance ?? 0))
                                .font(.subheadline)
                                .foregroundStyle(AIHubTheme.accent(for: colorScheme))
                        } else {
                            Text("aihub.dog · API Gateway")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                }
                .padding(.vertical, 4)
                .listRowBackground(AIHubTheme.cardBackground(for: colorScheme))
            }

            if !session.isSignedIn {
                Section {
                    Button {
                        showLoginCover = true
                    } label: {
                        HStack(spacing: 12) {
                            PastelIconBadge(systemName: "person.badge.key", color: AIHubTheme.iconEmerald)
                            Text("登录账号")
                                .foregroundStyle(.primary)
                        }
                    }
                    .listRowBackground(AIHubTheme.cardBackground(for: colorScheme))
                } footer: {
                    Text("登录即接管网页会话，原生界面与网页功能同源同路由。")
                }
            }

            Section("账户") {
                SectionNavRow(item: .profile) {
                    ProfileView()
                }
                .listRowBackground(AIHubTheme.cardBackground(for: colorScheme))
                .listRowSeparatorTint(AIHubTheme.separator(for: colorScheme))
            }

            Section("服务与推广") {
                ForEach(ConsoleSection.serviceItems) { item in
                    SectionNavRow(item: item) {
                        WebRouteView(section: item)
                    }
                    .listRowBackground(AIHubTheme.cardBackground(for: colorScheme))
                    .listRowSeparatorTint(AIHubTheme.separator(for: colorScheme))
                }
            }

            Section {
                NavigationLink {
                    RouteInspectorView()
                } label: {
                    HStack(spacing: 12) {
                        PastelIconBadge(systemName: "checkmark.seal", color: AIHubTheme.iconEmerald)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("路由自检")
                                .foregroundStyle(.primary)
                            Text("核对每个按钮对应的网站原路径")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .listRowBackground(AIHubTheme.cardBackground(for: colorScheme))
                .listRowSeparatorTint(AIHubTheme.separator(for: colorScheme))
            } header: {
                Text("正确性保障")
            }

            Section {
                HStack(spacing: 12) {
                    PastelIconBadge(systemName: "moon", color: AIHubTheme.iconPurple)
                    Toggle("深色模式", isOn: $isDarkMode)
                        .tint(AIHubTheme.accent(for: colorScheme))
                }
                .listRowBackground(AIHubTheme.cardBackground(for: colorScheme))
                .listRowSeparatorTint(AIHubTheme.separator(for: colorScheme))

                if session.isSignedIn {
                    Button(role: .destructive) {
                        Task {
                            await session.signOut()
                            manager.clearCacheAndReload()
                        }
                    } label: {
                        HStack(spacing: 12) {
                            PastelIconBadge(systemName: "rectangle.portrait.and.arrow.right", color: .red)
                            Text("退出登录")
                        }
                    }
                    .listRowBackground(AIHubTheme.cardBackground(for: colorScheme))
                    .listRowSeparatorTint(AIHubTheme.separator(for: colorScheme))
                }

                Button(role: .destructive) {
                    manager.clearCacheAndReload()
                } label: {
                    HStack(spacing: 12) {
                        PastelIconBadge(systemName: "trash", color: .red)
                        Text("清除登录与网页缓存")
                    }
                }
                .listRowBackground(AIHubTheme.cardBackground(for: colorScheme))
            } header: {
                Text("显示与会话")
            } footer: {
                Text("所有入口路径均来自 aihub.dog 官方路由表，按钮与网页功能一一对应。")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.clear)
        .navigationTitle("我的")
        .navigationBarTitleDisplayMode(.large)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task {
            if session.isSignedIn {
                await session.loadProfile()
            }
        }
        // Dismissal + post-login route refresh live in `LoginWebCover` so every
        // entry point behaves identically; duplicating it here would race the
        // cover's own `onChange` and skip `refreshAfterLogin()`.
        .fullScreenCover(isPresented: $showLoginCover) {
            LoginWebCover(isPresented: $showLoginCover)
        }
    }
}

// MARK: - Apple Liquid Glass Floating Components

private struct LiquidGlassSegmentedPill: View {
    @Environment(\.colorScheme) private var colorScheme
    let sections: [ConsoleSection]
    @Binding var selection: ConsoleSection
    let namespace: Namespace.ID

    var body: some View {
        HStack(spacing: 4) {
            ForEach(sections) { section in
                let isSelected = selection == section
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                        selection = section
                    }
                    Haptics.selection()
                } label: {
                    Text(section.shortTitle)
                        .font(.subheadline.weight(isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? AIHubTheme.accent(for: colorScheme) : Color.primary.opacity(0.68))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 8)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(colorScheme == .dark ? Color.white.opacity(0.14) : Color.white.opacity(0.88))
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.22 : 0.95), lineWidth: 0.8)
                                    )
                                    .shadow(color: Color.black.opacity(0.06), radius: 6, x: 0, y: 2)
                                    .matchedGeometryEffect(id: "segHighlight", in: namespace)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(LiquidGlassCapsuleBackground())
    }
}

private struct LiquidGlassTabDock: View {
    @Environment(\.colorScheme) private var colorScheme
    @Binding var selectedTab: ConsoleTab
    let namespace: Namespace.ID

    var body: some View {
        HStack(spacing: 4) {
            ForEach(ConsoleTab.allCases) { tab in
                let isSelected = selectedTab == tab
                Button {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                        selectedTab = tab
                    }
                    Haptics.selection()
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 18, weight: isSelected ? .semibold : .regular))
                        Text(tab.title)
                            .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                    }
                    .foregroundStyle(isSelected ? AIHubTheme.accent(for: colorScheme) : Color.primary.opacity(0.55))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(colorScheme == .dark ? Color.white.opacity(0.14) : Color.white.opacity(0.82))
                                .overlay(
                                    Capsule()
                                        .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.22 : 0.95), lineWidth: 0.8)
                                )
                                .shadow(color: AIHubTheme.teal.opacity(0.10), radius: 8, x: 0, y: 2)
                                .matchedGeometryEffect(id: "dockHighlight", in: namespace)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(5)
        .background(LiquidGlassCapsuleBackground())
        .padding(.horizontal, 18)
        .padding(.top, 6)
        .padding(.bottom, 6)
    }
}