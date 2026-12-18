import SwiftUI
import UIKit

struct MainTabView: View {
    @EnvironmentObject private var manager: ConsoleWebManager
    @AppStorage("aihub_dark_mode") private var isDarkMode: Bool = false
    @State private var selectedTab: ConsoleTab = .workspace

    var body: some View {
        TabView(selection: $selectedTab) {
            ConsoleSegmentTabView(
                brandHeader: true,
                sections: ConsoleSection.workspaceItems,
                initialSection: .dashboard
            )
            .tabItem {
                Label(ConsoleTab.workspace.title, systemImage: ConsoleTab.workspace.systemImage)
            }
            .tag(ConsoleTab.workspace)

            ConsoleSegmentTabView(
                brandHeader: false,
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
    }
}

// MARK: - Tab 1 & Tab 2: Secondary Pill Menu + Shared Console WebView

private struct ConsoleSegmentTabView: View {
    @EnvironmentObject private var manager: ConsoleWebManager
    @Environment(\.colorScheme) private var colorScheme

    let brandHeader: Bool
    let sections: [ConsoleSection]
    @State private var currentSection: ConsoleSection

    init(brandHeader: Bool, sections: [ConsoleSection], initialSection: ConsoleSection) {
        self.brandHeader = brandHeader
        self.sections = sections
        _currentSection = State(initialValue: initialSection)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                secondaryMenuBar
                Divider()
                ConsoleWebSlot()
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if brandHeader {
                        BrandLogoHeader()
                    } else {
                        Text(currentSection.title)
                            .font(.headline)
                    }
                }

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
                manager.selectSection(currentSection)
            }
        }
    }

    private var secondaryMenuBar: some View {
        HStack(spacing: 10) {
            ForEach(sections) { section in
                let isSelected = currentSection == section
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        currentSection = section
                    }
                    manager.selectSection(section)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: section.systemImage)
                            .font(.subheadline)
                        Text(section.title)
                            .font(.subheadline.weight(isSelected ? .semibold : .regular))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(isSelected ? AIHubTheme.activePillBackground(for: colorScheme) : Color.clear)
                    .foregroundStyle(isSelected ? AIHubTheme.emerald : Color.secondary)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color(uiColor: .systemBackground))
    }
}

// MARK: - Tab 3: Billing & Orders Secondary Menu

private struct BillingMenuView: View {
    @EnvironmentObject private var manager: ConsoleWebManager
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    SectionCardGroup(
                        title: "订阅与充值",
                        items: ConsoleSection.subscriptionItems,
                        activeSection: manager.activeSection,
                        colorScheme: colorScheme
                    )

                    SectionCardGroup(
                        title: "订单、发票与兑换",
                        items: ConsoleSection.orderItems,
                        activeSection: manager.activeSection,
                        colorScheme: colorScheme
                    )
                }
                .padding(16)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("资产与订阅")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ConsoleMoreMenu()
                }
            }
        }
    }
}

// MARK: - Tab 4: Services & Mine Secondary Menu

private struct MineMenuView: View {
    @EnvironmentObject private var manager: ConsoleWebManager
    @Environment(\.colorScheme) private var colorScheme
    @Binding var isDarkMode: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Brand Header Card matching screenshot
                    HStack(spacing: 14) {
                        BrandBadge(size: 46)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("AIHub")
                                .font(.title3.weight(.bold))
                            Text("买家控制台 · aihub.dog")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(16)
                    .background(Color(uiColor: .secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                    SectionCardGroup(
                        title: "服务与推广",
                        items: ConsoleSection.serviceItems,
                        activeSection: manager.activeSection,
                        colorScheme: colorScheme
                    )

                    // Appearance & Session Settings
                    VStack(alignment: .leading, spacing: 10) {
                        Text("偏好设置")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)

                        VStack(spacing: 0) {
                            HStack(spacing: 12) {
                                Image(systemName: "moon")
                                    .font(.body)
                                    .foregroundStyle(.secondary)
                                    .frame(width: 24)
                                Text("深色模式")
                                    .font(.body)
                                Spacer()
                                Toggle("", isOn: $isDarkMode)
                                    .labelsHidden()
                                    .tint(AIHubTheme.emerald)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)

                            Divider().padding(.leading, 50)

                            Button {
                                manager.loadHome()
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "house")
                                        .font(.body)
                                        .foregroundStyle(.secondary)
                                        .frame(width: 24)
                                    Text("回到控制台首页")
                                        .font(.body)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                            }
                            .buttonStyle(.plain)

                            Divider().padding(.leading, 50)

                            Button(role: .destructive) {
                                manager.clearCacheAndReload()
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "trash")
                                        .font(.body)
                                        .frame(width: 24)
                                    Text("清除登录与网页缓存")
                                        .font(.body)
                                    Spacer()
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                            }
                        }
                        .background(Color(uiColor: .secondarySystemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
                .padding(16)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("服务与我的")
        }
    }
}

// MARK: - Shared Components

private struct SectionCardGroup: View {
    @EnvironmentObject private var manager: ConsoleWebManager
    let title: String
    let items: [ConsoleSection]
    let activeSection: ConsoleSection
    let colorScheme: ColorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            VStack(spacing: 6) {
                ForEach(items) { item in
                    let isSelected = activeSection == item
                    NavigationLink {
                        ConsoleDetailWebView(section: item)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: item.systemImage)
                                .font(.body)
                                .foregroundStyle(isSelected ? AIHubTheme.emerald : .secondary)
                                .frame(width: 24)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(.body.weight(isSelected ? .semibold : .regular))
                                    .foregroundStyle(isSelected ? AIHubTheme.emerald : .primary)
                                Text(item.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(isSelected ? AIHubTheme.emerald : Color(uiColor: .tertiaryLabel))
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .background(
                            isSelected
                            ? AIHubTheme.activePillBackground(for: colorScheme)
                            : Color(uiColor: .secondarySystemGroupedBackground)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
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

private struct BrandLogoHeader: View {
    var body: some View {
        HStack(spacing: 8) {
            BrandBadge(size: 26)
            Text("AIHub")
                .font(.headline.weight(.bold))
        }
    }
}

private struct BrandBadge: View {
    let size: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
            .fill(AIHubTheme.brandBlue)
            .frame(width: size, height: size)
            .overlay(
                Text("AH")
                    .font(.system(size: size * 0.42, weight: .bold))
                    .foregroundStyle(.white)
            )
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
