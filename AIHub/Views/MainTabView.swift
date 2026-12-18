import SwiftUI
import UIKit

struct MainTabView: View {
    @EnvironmentObject private var manager: ConsoleWebManager
    @AppStorage("aihub_dark_mode") private var isDarkMode: Bool = false
    @State private var selectedTab: ConsoleTab = .workspace

    var body: some View {
        TabView(selection: $selectedTab) {
            SegmentedConsoleTab(
                sections: ConsoleSection.workspaceItems,
                initialSection: .dashboard
            )
            .tabItem {
                Label(ConsoleTab.workspace.title, systemImage: ConsoleTab.workspace.systemImage)
            }
            .tag(ConsoleTab.workspace)

            SegmentedConsoleTab(
                sections: ConsoleSection.apiItems,
                initialSection: .apiKeys
            )
            .tabItem {
                Label(ConsoleTab.api.title, systemImage: ConsoleTab.api.systemImage)
            }
            .tag(ConsoleTab.api)

            BillingMenuView()
                .tabItem {
                    Label(ConsoleTab.billing.title, systemImage: ConsoleTab.billing.systemImage)
                }
                .tag(ConsoleTab.billing)

            MineMenuView(isDarkMode: $isDarkMode, selectedTab: $selectedTab)
                .tabItem {
                    Label(ConsoleTab.mine.title, systemImage: ConsoleTab.mine.systemImage)
                }
                .tag(ConsoleTab.mine)
        }
        .tint(isDarkMode ? AIHubTheme.tealDarkHighlight : AIHubTheme.teal)
        .preferredColorScheme(isDarkMode ? .dark : .light)
        .onChange(of: selectedTab) { _ in
            Haptics.selection()
        }
    }
}

// MARK: - Tab 1 & Tab 2: Centered UISegmentedControl + Full-bleed Console

private struct SegmentedConsoleTab: View {
    @EnvironmentObject private var manager: ConsoleWebManager
    @Environment(\.colorScheme) private var colorScheme

    let sections: [ConsoleSection]
    @State private var currentSection: ConsoleSection

    init(sections: [ConsoleSection], initialSection: ConsoleSection) {
        self.sections = sections
        _currentSection = State(initialValue: initialSection)
    }

    var body: some View {
        NavigationStack {
            ConsoleWebSlot()
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(AIHubTheme.cardBackground(for: colorScheme).opacity(0.94), for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        Picker("", selection: $currentSection) {
                            ForEach(sections) { section in
                                Text(section.shortTitle).tag(section)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 210)
                        .onChange(of: currentSection) { next in
                            Haptics.selection()
                            manager.selectSection(next)
                        }
                    }
                }
                .onAppear {
                    manager.selectSection(currentSection)
                }
        }
    }
}

// MARK: - Tab 3: Native InsetGrouped List with AIHub Teal/White/Slate Palette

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
            .background(AIHubTheme.pageBackground(for: colorScheme).ignoresSafeArea())
            .navigationTitle("资产")
            .navigationBarTitleDisplayMode(.large)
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
                        WebsiteIconBadge(systemName: "moon")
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
                            WebsiteIconBadge(systemName: "house")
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
                            WebsiteIconBadge(systemName: "safari")
                            Text("在 Safari 中打开")
                                .foregroundStyle(.primary)
                        }
                    }
                    .listRowBackground(AIHubTheme.cardBackground(for: colorScheme))
                    .listRowSeparatorTint(AIHubTheme.separator(for: colorScheme))
                } header: {
                    Text("显示与会话")
                } footer: {
                    Text("页面内支持下拉刷新，以及从屏幕左边缘右滑返回上一页。")
                }

                Section {
                    Button(role: .destructive) {
                        manager.clearCacheAndReload()
                    } label: {
                        HStack(spacing: 12) {
                            WebsiteIconBadge(systemName: "trash", isDestructive: true)
                            Text("清除登录与网页缓存")
                        }
                    }
                    .listRowBackground(AIHubTheme.cardBackground(for: colorScheme))
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(AIHubTheme.pageBackground(for: colorScheme).ignoresSafeArea())
            .navigationTitle("我的")
            .navigationBarTitleDisplayMode(.large)
        }
    }
}

// MARK: - Website-Aligned Reusable Components

private struct SectionNavRow: View {
    let item: ConsoleSection

    var body: some View {
        NavigationLink {
            ConsoleDetailWebView(section: item)
        } label: {
            HStack(spacing: 12) {
                WebsiteIconBadge(systemName: item.systemImage)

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

private struct WebsiteIconBadge: View {
    @Environment(\.colorScheme) private var colorScheme
    let systemName: String
    var isDestructive: Bool = false

    var body: some View {
        let bg = isDestructive
            ? Color.red.opacity(colorScheme == .dark ? 0.22 : 0.10)
            : AIHubTheme.activePill(for: colorScheme)
        let fg = isDestructive
            ? Color.red
            : AIHubTheme.accent(for: colorScheme)

        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(bg)
            .frame(width: 30, height: 30)
            .overlay(
                Image(systemName: systemName)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(fg)
            )
    }
}

private struct ConsoleDetailWebView: View {
    @EnvironmentObject private var manager: ConsoleWebManager
    @Environment(\.colorScheme) private var colorScheme
    let section: ConsoleSection

    var body: some View {
        ConsoleWebSlot()
            .navigationTitle(section.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(AIHubTheme.cardBackground(for: colorScheme).opacity(0.94), for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .onAppear {
                manager.selectSection(section)
            }
    }
}

private enum Haptics {
    static func selection() {
        UISelectionFeedbackGenerator().selectionChanged()
    }
}
