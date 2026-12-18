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
        .tint(AIHubTheme.emerald)
        .preferredColorScheme(isDarkMode ? .dark : .light)
        .onChange(of: selectedTab) { _ in
            Haptics.selection()
        }
    }
}

// MARK: - Tab 1 & Tab 2: Centered UISegmentedControl + Full-bleed Console

private struct SegmentedConsoleTab: View {
    @EnvironmentObject private var manager: ConsoleWebManager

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

// MARK: - Tab 3: Native InsetGrouped List (Apple Settings / Wallet Style)

private struct BillingMenuView: View {
    var body: some View {
        NavigationStack {
            List {
                Section("订阅与充值") {
                    ForEach(ConsoleSection.subscriptionItems) { item in
                        SectionNavRow(item: item)
                    }
                }

                Section("订单与权益") {
                    ForEach(ConsoleSection.orderItems) { item in
                        SectionNavRow(item: item)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("资产")
            .navigationBarTitleDisplayMode(.large)
        }
    }
}

// MARK: - Tab 4: Native InsetGrouped Account & Preferences

private struct MineMenuView: View {
    @EnvironmentObject private var manager: ConsoleWebManager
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
                            .frame(width: 52, height: 52)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Color(uiColor: .separator).opacity(0.4), lineWidth: 0.5)
                            )

                        VStack(alignment: .leading, spacing: 3) {
                            Text("AIHub")
                                .font(.title3.weight(.semibold))
                            Text("aihub.dog · 买家控制台")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 4)
                }

                Section("服务与推广") {
                    ForEach(ConsoleSection.serviceItems) { item in
                        SectionNavRow(item: item)
                    }
                }

                Section {
                    HStack(spacing: 12) {
                        SettingsIconBadge(systemName: "moon.fill", color: .indigo)
                        Toggle("深色模式", isOn: $isDarkMode)
                            .tint(AIHubTheme.emerald)
                    }

                    Button {
                        Haptics.selection()
                        manager.loadHome()
                        selectedTab = .workspace
                    } label: {
                        HStack(spacing: 12) {
                            SettingsIconBadge(systemName: "house.fill", color: AIHubTheme.emerald)
                            Text("回到控制台首页")
                                .foregroundStyle(.primary)
                        }
                    }

                    Button {
                        if let url = manager.currentURL ?? URL(string: "https://aihub.dog") {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        HStack(spacing: 12) {
                            SettingsIconBadge(systemName: "safari.fill", color: .blue)
                            Text("在 Safari 中打开")
                                .foregroundStyle(.primary)
                        }
                    }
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
                            SettingsIconBadge(systemName: "trash.fill", color: .red)
                            Text("清除登录与网页缓存")
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("我的")
            .navigationBarTitleDisplayMode(.large)
        }
    }
}

// MARK: - Apple-HIG Reusable Components

private struct SectionNavRow: View {
    let item: ConsoleSection

    var body: some View {
        NavigationLink {
            ConsoleDetailWebView(section: item)
        } label: {
            HStack(spacing: 12) {
                SettingsIconBadge(systemName: item.systemImage, color: item.badgeColor)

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

private struct SettingsIconBadge: View {
    let systemName: String
    let color: Color

    var body: some View {
        RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(color.gradient)
            .frame(width: 29, height: 29)
            .overlay(
                Image(systemName: systemName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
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
