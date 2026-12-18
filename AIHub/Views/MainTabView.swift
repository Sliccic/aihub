import SwiftUI
import UIKit

struct MainTabView: View {
    @EnvironmentObject private var manager: ConsoleWebManager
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
                    SegmentedConsoleTab(
                        sections: ConsoleSection.workspaceItems,
                        initialSection: .dashboard
                    )
                case .api:
                    SegmentedConsoleTab(
                        sections: ConsoleSection.apiItems,
                        initialSection: .apiKeys
                    )
                case .billing:
                    BillingMenuView()
                case .mine:
                    MineMenuView(isDarkMode: $isDarkMode, selectedTab: $selectedTab)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                LiquidGlassTabDock(
                    selectedTab: $selectedTab,
                    namespace: dockNamespace
                )
            }
        }
        .tint(isDarkMode ? AIHubTheme.tealDarkHighlight : AIHubTheme.teal)
        .preferredColorScheme(activeScheme)
        .onChange(of: selectedTab) { _ in
            Haptics.selection()
        }
    }
}

// MARK: - Tab 1 & Tab 2: Floating Liquid Glass Segmented Pill + Seamless Console

private struct SegmentedConsoleTab: View {
    @EnvironmentObject private var manager: ConsoleWebManager
    @Namespace private var segNamespace

    let sections: [ConsoleSection]
    @State private var currentSection: ConsoleSection

    init(sections: [ConsoleSection], initialSection: ConsoleSection) {
        self.sections = sections
        _currentSection = State(initialValue: initialSection)
    }

    var body: some View {
        ConsoleWebSlot()
            .safeAreaInset(edge: .top, spacing: 0) {
                HStack {
                    Spacer()
                    LiquidGlassSegmentedPill(
                        sections: sections,
                        selection: $currentSection,
                        namespace: segNamespace
                    )
                    Spacer()
                }
                .padding(.top, 4)
                .padding(.bottom, 8)
            }
            .onAppear {
                manager.selectSection(currentSection)
            }
            .onChange(of: currentSection) { next in
                Haptics.selection()
                manager.selectSection(next)
            }
    }
}

// MARK: - Tab 3: Native InsetGrouped List flowing under Liquid Glass Dock

private struct BillingMenuView: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        NavigationStack {
            List {
                Section("订阅与充值") {
                    ForEach(ConsoleSection.subscriptionItems) { item in
                        SectionNavRow(item: item)
                            .listRowBackground(AIHubTheme.cardBackground(for: colorScheme))
                            .listRowSeparatorTint(AIHubTheme.separator(for: colorScheme))
                    }
                }

                Section("订单与权益") {
                    ForEach(ConsoleSection.orderItems) { item in
                        SectionNavRow(item: item)
                            .listRowBackground(AIHubTheme.cardBackground(for: colorScheme))
                            .listRowSeparatorTint(AIHubTheme.separator(for: colorScheme))
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.clear)
            .navigationTitle("资产")
            .navigationBarTitleDisplayMode(.large)
            .toolbarBackground(.hidden, for: .navigationBar)
        }
    }
}

// MARK: - Tab 4: Native InsetGrouped Account & Preferences

private struct MineMenuView: View {
    @EnvironmentObject private var manager: ConsoleWebManager
    @Environment(\.colorScheme) private var colorScheme
    @Binding var isDarkMode: Bool
    @Binding var selectedTab: ConsoleTab

    var body: some View {
        NavigationStack {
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
                            HStack(spacing: 6) {
                                Text("AIHub")
                                    .font(.title3.weight(.bold))
                                Text("买家")
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(AIHubTheme.activePill(for: colorScheme))
                                    .foregroundStyle(AIHubTheme.accent(for: colorScheme))
                                    .clipShape(Capsule())
                            }
                            Text("aihub.dog · API Gateway")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(AIHubTheme.cardBackground(for: colorScheme))
                }

                Section("服务与推广") {
                    ForEach(ConsoleSection.serviceItems) { item in
                        SectionNavRow(item: item)
                            .listRowBackground(AIHubTheme.cardBackground(for: colorScheme))
                            .listRowSeparatorTint(AIHubTheme.separator(for: colorScheme))
                    }
                }

                Section {
                    HStack(spacing: 12) {
                        PastelIconBadge(systemName: "moon", color: AIHubTheme.iconPurple)
                        Toggle("深色模式", isOn: $isDarkMode)
                            .tint(AIHubTheme.accent(for: colorScheme))
                    }
                    .listRowBackground(AIHubTheme.cardBackground(for: colorScheme))
                    .listRowSeparatorTint(AIHubTheme.separator(for: colorScheme))

                    Button {
                        Haptics.selection()
                        manager.loadHome()
                        selectedTab = .workspace
                    } label: {
                        HStack(spacing: 12) {
                            PastelIconBadge(systemName: "house", color: AIHubTheme.iconEmerald)
                            Text("回到控制台首页")
                                .foregroundStyle(.primary)
                        }
                    }
                    .listRowBackground(AIHubTheme.cardBackground(for: colorScheme))
                    .listRowSeparatorTint(AIHubTheme.separator(for: colorScheme))

                    Button {
                        if let url = manager.currentURL ?? URL(string: "https://aihub.dog") {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        HStack(spacing: 12) {
                            PastelIconBadge(systemName: "safari", color: AIHubTheme.iconBlue)
                            Text("在 Safari 中打开")
                                .foregroundStyle(.primary)
                        }
                    }
                    .listRowBackground(AIHubTheme.cardBackground(for: colorScheme))
                    .listRowSeparatorTint(AIHubTheme.separator(for: colorScheme))

                    NavigationLink {
                        RouteBindingsView()
                    } label: {
                        HStack(spacing: 12) {
                            PastelIconBadge(systemName: "link", color: AIHubTheme.iconIndigo)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("页面直达绑定")
                                    .foregroundStyle(.primary)
                                Text("已记住 \(manager.routeBindings.count)/\(ConsoleSection.allCases.count) 个页面地址")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .listRowBackground(AIHubTheme.cardBackground(for: colorScheme))
                    .listRowSeparatorTint(AIHubTheme.separator(for: colorScheme))
                } header: {
                    Text("显示与会话")
                } footer: {
                    Text("首次打开请先在「工作台」登录；登录后各菜单会自动跳转并记住对应页面地址。支持下拉刷新及左边缘右滑返回。")
                }

                Section {
                    Button(role: .destructive) {
                        manager.clearCacheAndReload()
                    } label: {
                        HStack(spacing: 12) {
                            PastelIconBadge(systemName: "trash", color: .red)
                            Text("清除登录与网页缓存")
                        }
                    }
                    .listRowBackground(AIHubTheme.cardBackground(for: colorScheme))
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.clear)
            .navigationTitle("我的")
            .navigationBarTitleDisplayMode(.large)
            .toolbarBackground(.hidden, for: .navigationBar)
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
        .liquidGlassCapsule(colorScheme: colorScheme)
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
        .liquidGlassCapsule(colorScheme: colorScheme)
        .padding(.horizontal, 18)
        .padding(.top, 6)
        .padding(.bottom, 6)
    }
}

private extension View {
    func liquidGlassCapsule(colorScheme: ColorScheme) -> some View {
        self
            .background {
                Capsule()
                    .fill(.ultraThinMaterial)
                    .overlay(
                        Capsule()
                            .fill(Color.white.opacity(colorScheme == .dark ? 0.05 : 0.32))
                    )
            }
            .overlay {
                Capsule()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(colorScheme == .dark ? 0.28 : 0.92),
                                Color.white.opacity(colorScheme == .dark ? 0.06 : 0.28),
                                AIHubTheme.accent(for: colorScheme).opacity(colorScheme == .dark ? 0.20 : 0.14)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            }
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.45 : 0.08), radius: 18, x: 0, y: 8)
            .shadow(color: AIHubTheme.teal.opacity(colorScheme == .dark ? 0.12 : 0.07), radius: 6, x: 0, y: 2)
    }
}

// MARK: - Website Pastel-Vivid Icon Badges & Detail View

private struct SectionNavRow: View {
    let item: ConsoleSection

    var body: some View {
        NavigationLink {
            ConsoleDetailWebView(section: item)
        } label: {
            HStack(spacing: 12) {
                PastelIconBadge(systemName: item.systemImage, color: item.iconColor)

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.body)
                        .foregroundStyle(.primary)
                    Text(item.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 2)
        }
    }
}

private struct PastelIconBadge: View {
    @Environment(\.colorScheme) private var colorScheme
    let systemName: String
    let color: Color

    var body: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(color.opacity(colorScheme == .dark ? 0.20 : 0.13))
            .frame(width: 34, height: 34)
            .overlay(
                Image(systemName: systemName)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(color)
            )
    }
}

private struct ConsoleDetailWebView: View {
    @EnvironmentObject private var manager: ConsoleWebManager
    let section: ConsoleSection

    var body: some View {
        ConsoleWebSlot()
            .navigationTitle(section.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
            .onAppear {
                manager.selectSection(section)
            }
    }
}

private struct RouteBindingsView: View {
    @EnvironmentObject private var manager: ConsoleWebManager
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("当前打开的网页地址")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(manager.currentURL?.absoluteString ?? "https://aihub.dog")
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }
                .padding(.vertical, 2)
                .listRowBackground(AIHubTheme.cardBackground(for: colorScheme))
            }

            Section {
                ForEach(ConsoleSection.allCases) { section in
                    HStack(spacing: 12) {
                        PastelIconBadge(systemName: section.systemImage, color: section.iconColor)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(section.title)
                                .font(.body)
                            Text(manager.routeBindings[section.rawValue] ?? "尚未绑定（将自动尝试匹配菜单）")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Button("设为当前页") {
                            manager.bindCurrentURL(to: section)
                        }
                        .font(.caption.weight(.medium))
                        .buttonStyle(.bordered)
                        .tint(AIHubTheme.accent(for: colorScheme))
                    }
                    .listRowBackground(AIHubTheme.cardBackground(for: colorScheme))
                    .listRowSeparatorTint(AIHubTheme.separator(for: colorScheme))
                }
            } header: {
                Text("各模块页面地址")
            } footer: {
                Text("如果在网页中已手动进入某个模块但未能自动跳转，点对应行的「设为当前页」即可永久直达。")
            }

            if !manager.routeBindings.isEmpty {
                Section {
                    Button("重置全部页面绑定", role: .destructive) {
                        manager.clearRouteBindings()
                    }
                    .listRowBackground(AIHubTheme.cardBackground(for: colorScheme))
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(AIHubTheme.pageGradient(for: colorScheme).ignoresSafeArea())
        .navigationTitle("页面直达绑定")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private enum Haptics {
    static func selection() {
        UISelectionFeedbackGenerator().selectionChanged()
    }
}
