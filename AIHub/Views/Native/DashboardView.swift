import SwiftUI

/// 原生仪表盘 — data comes from the exact endpoints the website's dashboard
/// calls (`/usage/dashboard/stats`, `/user/profile`, `/subscriptions/active`).
struct DashboardView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var manager: ConsoleWebManager
    @Environment(\.colorScheme) private var colorScheme

    @State private var stats: DashboardStats?
    @State private var activeSubscriptions: [UserSubscription] = []
    @State private var errorMessage: String?
    @State private var showLoginCover: Bool = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if !session.isSignedIn {
                    LoginPromptCard { showLoginCover = true }
                } else if let errorMessage = errorMessage {
                    DataErrorCard(message: errorMessage) {
                        Task { await load() }
                    }
                } else {
                    balanceCard
                    statsGrid
                    if !activeSubscriptions.isEmpty {
                        subscriptionCard
                    }
                    quickActions
                    webFallbackLink
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 28)
        }
        .background(Color.clear)
        .navigationTitle("仪表盘")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .refreshable { await load() }
        .task {
            if session.isSignedIn {
                await load()
            } else {
                await session.loadProfile()
            }
        }
        .onChange(of: session.isSignedIn) { signedIn in
            if signedIn {
                Task { await load() }
            }
        }
        .fullScreenCover(isPresented: $showLoginCover) {
            LoginWebCover(isPresented: $showLoginCover)
        }
    }

    // MARK: Cards

    private var balanceCard: some View {
        HStack {
            VStack(alignment: .leading, spacing: 6) {
                Text("账户余额")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(Money.usd(session.profile?.balance))
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(AIHubTheme.accent(for: colorScheme))
                if let frozen = session.profile?.frozenBalance, frozen > 0 {
                    Text("冻结 \(Money.usd(frozen))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 6) {
                Text(session.profile?.email ?? "")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text("并发上限 \(session.profile?.concurrency ?? 0)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            AIHubTheme.tealLightTint,
                            AIHubTheme.cardBackground(for: colorScheme)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(AIHubTheme.separator(for: colorScheme), lineWidth: 0.8)
        )
    }

    private var statsGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            StatCard(title: "今日消耗",
                     value: Money.usd(stats?.todayActualCost),
                     caption: "计费口径 \(Money.usd(stats?.todayCost))",
                     tint: AIHubTheme.iconEmerald)
            StatCard(title: "今日请求",
                     value: "\(stats?.todayRequests ?? 0)",
                     caption: "今日 tokens \(stats?.todayTokens ?? 0)",
                     tint: AIHubTheme.iconBlue)
            StatCard(title: "近 5 分钟 RPM",
                     value: "\(stats?.rpm ?? 0)",
                     caption: "TPM \(stats?.tpm ?? 0)",
                     tint: AIHubTheme.iconIndigo)
            StatCard(title: "活跃密钥",
                     value: "\(stats?.activeAPIKeys ?? 0) / \(stats?.totalAPIKeys ?? 0)",
                     caption: "平均耗时 \(Int(stats?.averageDurationMs ?? 0))ms",
                     tint: AIHubTheme.iconPurple)
        }
    }

    private var subscriptionCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("生效中的订阅")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(activeSubscriptions, id: \.id) { subscription in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(subscription.group?.name ?? "分组 #\(subscription.groupID)")
                            .font(.subheadline.weight(.semibold))
                        Text("到期 \(DateParser.short(subscription.expiresAt)) · 本期已用 \(Money.usd(subscription.monthlyUsageUSD))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(subscription.status)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(AIHubTheme.activePill(for: colorScheme))
                        .foregroundStyle(AIHubTheme.accent(for: colorScheme))
                        .clipShape(Capsule())
                }
                .padding(.vertical, 2)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(AIHubTheme.cardBackground(for: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(AIHubTheme.separator(for: colorScheme), lineWidth: 0.8)
        )
    }

    private var quickActions: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("快捷操作")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                quickLink(.topUp, "arrow.up.circle", AIHubTheme.iconAmber)
                quickLink(.myOrders, "doc.text", AIHubTheme.iconBlue)
                quickLink(.redeem, "gift", AIHubTheme.iconPurple)
                quickLink(.tickets, "ticket", AIHubTheme.iconSky)
                quickLink(.usageLogs, "chart.bar", AIHubTheme.iconIndigo)
                quickLink(.affiliate, "person.2", AIHubTheme.iconRose)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(AIHubTheme.cardBackground(for: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(AIHubTheme.separator(for: colorScheme), lineWidth: 0.8)
        )
    }

    /// 「接口」下的入口（密钥 / 用量）直接切到接口 tab 的对应分段，不在工作台栈里再压一份；
    /// 其余入口保持普通 push。
    @ViewBuilder
    private func quickLink(_ section: ConsoleSection, _ icon: String, _ tint: Color) -> some View {
        if ConsoleSection.apiItems.contains(section) {
            Button {
                router.open(section)
            } label: {
                quickTile(section, icon, tint)
            }
            .buttonStyle(.plain)
        } else {
            NavigationLink {
                if section.hasNativeScreen {
                    SectionDestination(section: section)
                } else {
                    WebRouteView(section: section)
                }
            } label: {
                quickTile(section, icon, tint)
            }
            .buttonStyle(.plain)
        }
    }

    private func quickTile(_ section: ConsoleSection, _ icon: String, _ tint: Color) -> some View {
        VStack(spacing: 6) {
            PastelIconBadge(systemName: icon, color: tint)
            Text(section.title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(AIHubTheme.pageBackground(for: colorScheme).opacity(0.6))
        )
    }

    /// 跳到「接口 → 用量」：与工作台「使用记录」是同一张表、同一个界面。
    private var webFallbackLink: some View {
        Button {
            router.openUsage()
        } label: {
            Label("前往 接口 → 用量（同一页）", systemImage: "chart.bar.doc.horizontal")
                .font(.footnote.weight(.medium))
                .foregroundStyle(AIHubTheme.accent(for: colorScheme))
        }
        .buttonStyle(.plain)
    }

    private var router: ConsoleRouter { ConsoleRouter.shared }

    // MARK: Data

    @MainActor
    private func load() async {
        errorMessage = nil
        do {
            stats = try await APIClient.shared.get(DashboardStats.self, path: "/usage/dashboard/stats")
        } catch {
            errorMessage = error.localizedDescription
        }

        do {
            let payload = try await APIClient.shared.request("GET", "/subscriptions/active")
            var found: [UserSubscription] = []
            if let array = payload as? [[String: Any]] {
                for entry in array {
                    if let item = try? APIClient.decode(UserSubscription.self, from: entry) {
                        found.append(item)
                    }
                }
            } else if let object = payload as? [String: Any],
                      let items = object["items"] as? [[String: Any]] {
                for entry in items {
                    if let item = try? APIClient.decode(UserSubscription.self, from: entry) {
                        found.append(item)
                    }
                }
            }
            if !found.isEmpty {
                activeSubscriptions = found
            }
        } catch {
            // 订阅接口不可用（例如站点未开启订阅）不影响仪表盘其它数据
        }

        await session.loadProfile()
    }
}