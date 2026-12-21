import SwiftUI

/// 我的订阅 — native rendering of `/subscriptions` (`GET /subscriptions`,
/// `GET /subscriptions/summary`, `GET /subscriptions/progress`).
struct SubscriptionsView: View {
    @Environment(\.colorScheme) private var colorScheme

    @State private var items: [UserSubscription] = []
    @State private var progress: [SubscriptionProgress] = []
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if let errorMessage = errorMessage {
                    DataErrorCard(message: errorMessage) {
                        Task { await reload() }
                    }
                } else if isLoading && items.isEmpty {
                    ProgressView().padding(.vertical, 40)
                } else if items.isEmpty {
                    EmptyHint(text: "暂无订阅", detail: "订阅套餐可在「资产 → 订阅与充值」购买")
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(items, id: \.id) { item in
                            row(item)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .navigationTitle("我的订阅")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { SafariToolbar(section: .mySubscriptions) }
        .refreshable { await reload() }
        .task {
            if items.isEmpty { await reload() }
        }
    }

    private func row(_ item: UserSubscription) -> some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(item.group?.name ?? "订阅 #\(item.id)")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    StatusChip(text: StatusTone.label(item.status), tone: StatusTone.color(item.status))
                    Spacer()
                }

                HStack(spacing: 10) {
                    Text("开始 \(DateParser.short(item.startsAt))")
                    Text("到期 \(DateParser.short(item.expiresAt))")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)

                if let progress = progress.first(where: { $0.subscriptionId == item.id }) {
                    usageBar("日", used: progress.dailyUsageUSD, limit: progress.dailyLimitUSD)
                    usageBar("周", used: progress.weeklyUsageUSD, limit: progress.weeklyLimitUSD)
                    usageBar("月", used: progress.monthlyUsageUSD, limit: progress.monthlyLimitUSD)
                } else {
                    HStack(spacing: 14) {
                        Text("日 \(Money.usd(item.dailyUsageUSD))")
                        Text("周 \(Money.usd(item.weeklyUsageUSD))")
                        Text("月 \(Money.usd(item.monthlyUsageUSD))")
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func usageBar(_ label: String, used: Double?, limit: Double?) -> some View {
        let usedValue = used ?? 0
        let limitValue = limit ?? 0
        let ratio: Double = limitValue > 0 ? min(1, usedValue / limitValue) : 0

        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("\(label)额度")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(Money.usd(usedValue)) / \(limitValue > 0 ? Money.usd(limitValue) : "不限")")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(AIHubTheme.separator(for: colorScheme))
                    Capsule()
                        .fill(ratio > 0.85 ? AIHubTheme.iconAmber : AIHubTheme.accent(for: colorScheme))
                        .frame(width: max(2, geo.size.width * ratio))
                }
            }
            .frame(height: 5)
        }
    }

    private func reload() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let payload = try await APIClient.shared.request(
                "GET", "/subscriptions",
                query: [URLQueryItem(name: "page", value: "1"),
                        URLQueryItem(name: "page_size", value: "50")])
            if let paged = try? APIClient.decode(Page<UserSubscription>.self, from: payload) {
                items = paged.items
            } else if let plain = try? APIClient.decode([UserSubscription].self, from: payload) {
                items = plain
            } else {
                items = []
            }
        } catch {
            errorMessage = error.localizedDescription
        }

        if let list = try? await APIClient.shared.get(SubscriptionProgressList.self, path: "/subscriptions/progress") {
            progress = list.items
        }
    }
}

/// `GET /subscriptions/progress` payload.
struct SubscriptionProgressList: Decodable {
    let items: [SubscriptionProgress]

    enum CodingKeys: String, CodingKey { case items }

    init(from decoder: Decoder) throws {
        if let container = try? decoder.singleValueContainer(),
           let array = try? container.decode([SubscriptionProgress].self) {
            items = array
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        items = (try? container.decode([SubscriptionProgress].self, forKey: .items)) ?? []
    }
}

struct SubscriptionProgress: Decodable, Identifiable {
    let subscriptionId: Int64
    let dailyUsageUSD: Double?
    let dailyLimitUSD: Double?
    let weeklyUsageUSD: Double?
    let weeklyLimitUSD: Double?
    let monthlyUsageUSD: Double?
    let monthlyLimitUSD: Double?

    var id: Int64 { subscriptionId }

    enum CodingKeys: String, CodingKey {
        case subscriptionId = "subscription_id"
        case dailyUsageUSD = "daily_usage_usd"
        case dailyLimitUSD = "daily_limit_usd"
        case weeklyUsageUSD = "weekly_usage_usd"
        case weeklyLimitUSD = "weekly_limit_usd"
        case monthlyUsageUSD = "monthly_usage_usd"
        case monthlyLimitUSD = "monthly_limit_usd"
    }
}