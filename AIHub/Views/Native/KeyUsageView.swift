import SwiftUI
import Charts

/// 额度使用 — 原生渲染 `/key-usage`
/// 数据：`GET /keys`（选令牌）+ `GET /user/api-keys/:id/usage/daily?days=30`。
struct KeyUsageView: View {
    @Environment(\.colorScheme) private var colorScheme

    @State private var keys: [APIKeyItem] = []
    @State private var selectedKeyID: Int64?
    @State private var usage: KeyDailyUsage?
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if let errorMessage = errorMessage {
                    DataErrorCard(message: errorMessage) {
                        Task { await load(force: true) }
                    }
                }

                if keys.isEmpty && isLoading {
                    ProgressView().padding(.vertical, 40)
                } else if keys.isEmpty {
                    EmptyHint(text: "还没有 API 密钥", detail: "先到「API 密钥」页创建一个令牌")
                } else {
                    keyPicker
                    if let usage = usage {
                        summaryCard(usage)
                        if usage.items.isEmpty {
                            EmptyHint(text: "近 \(usage.days) 天没有用量")
                        } else {
                            chartCard(usage)
                            listCard(usage)
                        }
                    } else if isLoading {
                        ProgressView().padding(.vertical, 30)
                    }
                }
            }
            .padding(16)
        }
        .navigationTitle("额度使用")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { SafariToolbar(section: .keyUsage) }
        .refreshable { await load(force: true) }
        .task { await load() }
        .onChange(of: selectedKeyID) { _ in
            Task { await loadUsage() }
        }
    }

    // MARK: 选择密钥

    private var selectedKey: APIKeyItem? {
        keys.first { $0.id == selectedKeyID }
    }

    private var keyPicker: some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 6) {
                Text("选择 API 密钥")
                    .font(.caption.weight(.semibold))
                Menu {
                    ForEach(keys, id: \.id) { key in
                        Button {
                            selectedKeyID = key.id
                        } label: {
                            Text("\(key.name) · #\(key.id)")
                        }
                    }
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(selectedKey?.name ?? "未选择")
                                .font(.subheadline.weight(.semibold))
                            if let key = selectedKey {
                                Text("#\(key.id) · \(key.status)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(AIHubTheme.pageBackground(for: colorScheme).opacity(0.7))
                    )
                }
            }
        }
    }

    // MARK: 汇总

    private func summaryCard(_ usage: KeyDailyUsage) -> some View {
        let requests = usage.items.reduce(0) { $0 + $1.requests }
        let tokens = usage.items.reduce(0) { $0 + $1.totalTokens }
        let cost = usage.items.reduce(0.0) { $0 + $1.actualCost }
        return NativeCard {
            VStack(alignment: .leading, spacing: 8) {
                Text("\(usage.startDate) ~ \(usage.endDate)（\(usage.days) 天）")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                HStack(spacing: 18) {
                    metric("请求", value: "\(requests)")
                    metric("Tokens", value: compact(Int64(tokens)))
                    metric("实际花费", value: Money.usd(cost))
                }
            }
        }
    }

    private func metric(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.subheadline.weight(.semibold))
        }
    }

    // MARK: 图表

    private func chartCard(_ usage: KeyDailyUsage) -> some View {
        let points = usage.items.compactMap { item -> (date: Date, cost: Double)? in
            guard let date = KeyUsageView.dayFormatter.date(from: item.date) else { return nil }
            return (date, item.actualCost)
        }
        return NativeCard {
            VStack(alignment: .leading, spacing: 6) {
                Text("每日花费")
                    .font(.caption.weight(.semibold))
                Chart(points, id: \.date) { point in
                    BarMark(x: .value("日期", point.date, unit: .day),
                            y: .value("花费", point.cost))
                        .foregroundStyle(AIHubTheme.accent(for: colorScheme))
                }
                .frame(height: 170)
                .chartYAxis { AxisMarks(position: .leading) }
            }
        }
    }

    private func listCard(_ usage: KeyDailyUsage) -> some View {
        VStack(spacing: 6) {
            ForEach(usage.items.reversed()) { item in
                NativeCard {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.date)
                                .font(.caption.weight(.semibold))
                            Text("\(item.requests) 次 · \(compact(Int64(item.totalTokens))) tokens")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(Money.usd(item.actualCost))
                                .font(.caption.weight(.semibold))
                            if item.cost != item.actualCost {
                                Text("原价 \(Money.usd(item.cost))")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: 数据

    private func compact(_ value: Int64) -> String {
        if value >= 1_000_000 { return String(format: "%.1fM", Double(value) / 1_000_000) }
        if value >= 1_000 { return String(format: "%.1fK", Double(value) / 1_000) }
        return "\(value)"
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private func load(force: Bool = false) async {
        if !force && !keys.isEmpty { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let page = try await APIClient.shared.get(
                PaginatedKeys.self, path: "/keys",
                query: [URLQueryItem(name: "page", value: "1"),
                        URLQueryItem(name: "page_size", value: "100")])
            keys = page.items
            if selectedKeyID == nil || !keys.contains(where: { $0.id == selectedKeyID }) {
                selectedKeyID = keys.first?.id
            }
            await loadUsage()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadUsage() async {
        guard let id = selectedKeyID else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            usage = try await APIClient.shared.get(
                KeyDailyUsage.self,
                path: "/user/api-keys/\(id)/usage/daily",
                query: [URLQueryItem(name: "days", value: "30")])
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}