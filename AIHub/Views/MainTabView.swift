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

            MineMenuView(isDarkMode: $isDarkMode)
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

// MARK: - Tab 1 & Tab 2: Native UISegmentedControl in Navigation Toolbar + Full-bleed WebView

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
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            manager.goBack()
                        } label: {
                            Image(systemName: "chevron.backward")
                        }
                        .disabled(!manager.canGoBack)
                    }

                    ToolbarItem(placement: .principal) {
                        Picker("", selection: $currentSection) {
                            ForEach(sections) { section in
                                Text(section.shortTitle).tag(section)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 200)
                        .onChange(of: currentSection) { next in
                            Haptics.selection()
                            manager.selectSection(next)
                        }
                    }

                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button {
                            manager.reload()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }

                        ConsoleMoreMenu()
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
    @EnvironmentObject private var manager: ConsoleWebManager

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
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ConsoleMoreMenu()
                }
            }
        }
    }
}

// MARK: - Tab 4: Native InsetGrouped Account & Preferences

private struct MineMenuView: View {
    @EnvironmentObject private var manager: ConsoleWebManager
    @Binding var isDarkMode: Bool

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

                Section("显示与会话") {
                    HStack(spacing: 12) {
                        SettingsIconBadge(systemName: "moon.fill", color: .indigo)
                        Toggle("深色模式", isOn: $isDarkMode)
                            .tint(AIHubTheme.emerald)
                    }

                    Button {
                        Haptics.selection()
                        manager.loadHome()
                    } label: {
                        HStack(spacing: 12) {
                            SettingsIconBadge(systemName: "house.fill", color: AIHubTheme.emerald)
                            Text("回到控制台首页")
                                .foregroundStyle(.primary)
                        }
                    }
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
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        manager.goBack()
                    } label: {
                        Image(systemName: "chevron.backward")
                    }
                    .disabled(!manager.canGoBack)

                    Button {
                        manager.reload()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }

                    ConsoleMoreMenu()
                }
            }
            .onAppear {
                manager.selectSection(section)
            }
    }
}

private struct ConsoleMoreMenu: View {
    @EnvironmentObject private var manager: ConsoleWebManager

    var body: some View {
        Menu {
            Button {
                manager.loadHome()
            } label: {
                Label("回到控制台首页", systemImage: "house")
            }
            Button {
                if let url = manager.currentURL ?? URL(string: "https://aihub.dog") {
                    UIApplication.shared.open(url)
                }
            } label: {
                Label("在 Safari 中打开", systemImage: "safari")
            }
            Divider()
            Button(role: .destructive) {
                manager.clearCacheAndReload()
            } label: {
                Label("清除登录与网页缓存", systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
    }
}

private enum Haptics {
    static func selection() {
        UISelectionFeedbackGenerator().selectionChanged()
    }
}
