import SwiftUI

/// 使用记录 — native rendering of `/usage` (`GET /usage`, `GET /usage/stats`).
struct UsageView: View {
    @Environment(\.colorScheme) private var colorScheme

    @State private var stats: UsageStats?
    @State private var items: [UsageLogItem] = []
    @State private var page: Int = 1
    @State private var pages: Int = 0
    @State private var isLoading: Bool = false
    @State private var isLoadingMore: Bool = false
    @State private var errorMessage: String?

    private let pageSize = 20

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if let stats = stats {
                    statsCard(stats)
                }

                if let errorMessage = errorMessage {
                    DataErrorCard(message: errorMessage) {
                        Task { await reload() }
                    }
                } else if isLoading && items.isEmpty {
                    ProgressView().padding(.vertical, 40)
                } else if items.isEmpty {
                    EmptyHint(text: "暂无使用记录", detail: "发起一次 API 调用后这里就会出现明细")
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(items) { item in
                            row(item)
                        }
                        if page < pages {
                            LoadMoreRow(isLoading: isLoadingMore) {
                                Task { await loadMore() }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .navigationTitle("使用记录")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { SafariToolbar(section: .usageLogs) }
        .refreshable { await reload() }
        .task {
            if items.isEmpty { await reload() }
        }
    }

    // MARK: Cards

    private func statsCard(_ stats: UsageStats) -> some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("本期汇总")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                HStack(spacing: 18) {
                    metric("请求", value: "\(stats.totalRequests)")
                    metric("Tokens", value: compact(stats.totalTokens))
                    metric("实付", value: Money.usd(stats.totalActualCost))
                }
                HStack(spacing: 18) {
                    Text("输入 \(compact(stats.totalInputTokens))")
                    Text("输出 \(compact(stats.totalOutputTokens))")
                    Text("均价 \(String(format: "%.0f", stats.averageDurationMs)) ms")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
    }

    private func metric(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(AIHubTheme.accent(for: colorScheme))
        }
    }

    // MARK: Rows

    private func row(_ item: UsageLogItem) -> some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(item.model)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Spacer()
                    Text(Money.usd(item.actualCost))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AIHubTheme.accent(for: colorScheme))
                }
                HStack(spacing: 10) {
                    Text(DateParser.short(item.createdAt))
                    Text("入 \(item.inputTokens) · 出 \(item.outputTokens)")
                    if let duration = item.durationMs {
                        Text("\(duration) ms")
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                if let keyName = item.apiKey?.name, !keyName.isEmpty {
                    Text("密钥 \(keyName)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }

    // MARK: Data

    private func query(page: Int) -> [URLQueryItem] {
        [
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "page_size", value: String(pageSize))
        ]
    }

    private func reload() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            stats = try await APIClient.shared.get(UsageStats.self, path: "/usage/stats")
        } catch {
            // 汇总不可用不影响明细
            stats = nil
        }
        do {
            let result = try await APIClient.shared.get(Page<UsageLogItem>.self, path: "/usage", query: query(page: 1))
            items = result.items
            page = result.page
            pages = result.pages
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadMore() async {
        guard !isLoadingMore, page < pages else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let next = page + 1
            let result = try await APIClient.shared.get(Page<UsageLogItem>.self, path: "/usage", query: query(page: next))
            items.append(contentsOf: result.items)
            page = result.page
            pages = result.pages
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func compact(_ value: Int64) -> String {
        if value >= 1_000_000 { return String(format: "%.1fM", Double(value) / 1_000_000) }
        if value >= 1_000 { return String(format: "%.1fK", Double(value) / 1_000) }
        return "\(value)"
    }
}