import SwiftUI

/// 使用记录 — 原生重做 `/usage`：记录 / 排行 / 失败转移三个 tab，
/// 数据全部来自 `/usage`、`/usage/stats`、`/usage/dashboard/models`、`/usage/failovers`。
struct UsageView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.colorScheme) private var colorScheme

    enum Tab: String, CaseIterable, Identifiable {
        case records = "记录"
        case ranking = "排行"
        case failover = "失败转移"
        var id: String { rawValue }
    }

    enum RangeFilter: String, CaseIterable, Identifiable {
        case all = "全部"
        case day = "24 小时"
        case week = "7 天"
        case month = "30 天"
        var id: String { rawValue }

        /// 对应网页 `start_date` / `end_date` 区间。
        var dates: (String, String)? {
            guard self != .all else { return nil }
            let calendar = Calendar(identifier: .gregorian)
            let days = self == .day ? 1 : (self == .week ? 7 : 30)
            let end = Date()
            let start = calendar.date(byAdding: .day, value: -days, to: end) ?? end
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd"
            return (formatter.string(from: start), formatter.string(from: end))
        }
    }

    @State private var tab: Tab = .records
    @State private var range: RangeFilter = .all
    @State private var keyFilter: Int64?
    @State private var modelFilter: String?

    @State private var stats: UsageStats?
    @State private var items: [UsageLogItem] = []
    @State private var page: Int = 1
    @State private var pages: Int = 0
    @State private var total: Int64 = 0
    @State private var isLoading: Bool = false
    @State private var isLoadingMore: Bool = false
    @State private var errorMessage: String?

    @State private var ranking: [UsageRankingRow] = []
    @State private var rankingLoading: Bool = false
    @State private var failovers: [FailoverLogItem] = []
    @State private var failoverLoaded: Bool = false
    @State private var failoverError: String?

    @State private var keyOptions: [APIKeyRef] = []
    @State private var selectedItem: UsageLogItem?

    private let pageSize = 20

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                Picker("视图", selection: $tab) {
                    ForEach(Tab.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.bottom, 2)

                switch tab {
                case .records:
                    recordsSection
                case .ranking:
                    rankingSection
                case .failover:
                    failoverSection
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .navigationTitle("使用记录")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await refreshCurrentTab() }
        .task {
            if stats == nil { await reload() }
            await loadKeyOptions()
        }
        .onChange(of: range) { _ in Task { await reload() } }
        .onChange(of: keyFilter) { _ in Task { await reload() } }
        .onChange(of: modelFilter) { _ in Task { await reload() } }
        .onChange(of: tab) { newTab in
            Task {
                if newTab == .ranking && ranking.isEmpty { await loadRanking() }
                if newTab == .failover && !failoverLoaded { await loadFailovers() }
            }
        }
        .sheet(item: $selectedItem) { item in
            UsageDetailSheet(item: item)
        }
    }

    // MARK: - 记录

    @ViewBuilder
    private var recordsSection: some View {
        if let stats = stats {
            statsCard(stats)
        }

        filterBar

        if let errorMessage = errorMessage {
            DataErrorCard(message: errorMessage) {
                Task { await reload() }
            }
        } else if isLoading && items.isEmpty {
            ProgressView().padding(.vertical, 40)
        } else if items.isEmpty {
            EmptyHint(text: "暂无使用记录", detail: "换个时间范围，或先在密钥页发起一次调用")
        } else {
            ForEach(items) { item in
                Button {
                    selectedItem = item
                } label: {
                    usageRow(item)
                }
                .buttonStyle(.plain)
            }
            if page < pages {
                LoadMoreRow(isLoading: isLoadingMore) {
                    Task { await loadMore() }
                }
            } else if total > 0 {
                Text("共 \(total) 条记录")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
            }
        }
    }

    private func statsCard(_ stats: UsageStats) -> some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text(range == .all ? "累计汇总" : range.rawValue + "汇总")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if let endpoints = stats.endpoints, !endpoints.isEmpty {
                        Text("\(endpoints.count) 个端点")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 16) {
                    metric("请求", value: compact(stats.totalRequests))
                    metric("Tokens", value: compact(stats.totalTokens))
                    metric("实付", value: Money.usd(stats.totalActualCost))
                    metric("原价", value: Money.usd(stats.totalCost))
                }
                HStack(spacing: 12) {
                    statChip("输入", compact(stats.totalInputTokens))
                    statChip("输出", compact(stats.totalOutputTokens))
                    statChip("缓存", compact(stats.totalCacheTokens ?? 0))
                    statChip("均价", String(format: "%.0f ms", stats.averageDurationMs))
                }
                if let endpoints = stats.endpoints, !endpoints.isEmpty {
                    Divider().opacity(0.4)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("端点分布")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ForEach(endpoints.prefix(4)) { endpoint in
                            HStack(spacing: 8) {
                                Text(endpoint.endpoint)
                                    .font(.caption2.monospaced())
                                    .lineLimit(1)
                                Spacer()
                                Text("\(endpoint.requests) 次")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text(Money.usd(endpoint.actualCost))
                                    .font(.caption2.weight(.semibold))
                            }
                        }
                    }
                }
            }
        }
    }

    private var filterBar: some View {
        HStack(spacing: 8) {
            Menu {
                Picker("时间范围", selection: $range) {
                    ForEach(RangeFilter.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
            } label: {
                filterChip(title: range.rawValue, active: range != .all)
            }

            Menu {
                Button {
                    keyFilter = nil
                } label: {
                    Label("全部密钥", systemImage: keyFilter == nil ? "checkmark" : "key")
                }
                ForEach(keyOptions) { key in
                    Button {
                        keyFilter = key.id
                    } label: {
                        Text(key.name ?? "密钥 #\(key.id)")
                    }
                }
            } label: {
                filterChip(title: keyFilter.flatMap { id in keyOptions.first { $0.id == id }?.name } ?? "全部密钥",
                           active: keyFilter != nil)
            }

            Menu {
                Button {
                    modelFilter = nil
                } label: {
                    Label("全部模型", systemImage: modelFilter == nil ? "checkmark" : "cpu")
                }
                ForEach(modelChoices, id: \.self) { model in
                    Button(model) { modelFilter = model }
                }
            } label: {
                filterChip(title: modelFilter ?? "全部模型", active: modelFilter != nil)
            }
        }
    }

    private var modelChoices: [String] {
        var seen: [String] = []
        for item in items where !seen.contains(item.model) {
            seen.append(item.model)
        }
        return seen
    }

    private func filterChip(title: String, active: Bool) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
            Image(systemName: "chevron.down")
                .font(.system(size: 8, weight: .bold))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            Capsule().fill(active
                           ? AIHubTheme.accent(for: colorScheme).opacity(0.16)
                           : Color.secondary.opacity(0.10))
        )
        .foregroundStyle(active ? AIHubTheme.accent(for: colorScheme) : Color.secondary)
    }

    private func metric(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundStyle(AIHubTheme.accent(for: colorScheme))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    private func statChip(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption2.weight(.semibold))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.secondary.opacity(0.08)))
    }

    private func usageRow(_ item: UsageLogItem) -> some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(item.model)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    if item.stream == true {
                        tag("流式", AIHubTheme.iconSky)
                    }
                    Spacer()
                    Text(Money.usd(item.actualCost))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AIHubTheme.accent(for: colorScheme))
                }

                HStack(spacing: 8) {
                    Text(DateParser.short(item.createdAt))
                    if let keyName = item.apiKey?.name ?? item.apiKey?.id.description {
                        Text("· " + keyName).lineLimit(1)
                    }
                    if let rate = item.rateMultiplier {
                        Text("· ×" + String(format: "%.3g", rate))
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)

                HStack(spacing: 6) {
                    statChip("入", compact(Int64(item.inputTokens)))
                    statChip("出", compact(Int64(item.outputTokens)))
                    if let cache = item.cacheReadTokens, cache > 0 {
                        statChip("缓存", compact(Int64(cache)))
                    }
                    if let ttft = item.firstTokenMs {
                        statChip("首字", String(format: "%.1fs", Double(ttft) / 1000))
                    }
                    if let duration = item.durationMs {
                        statChip("耗时", String(format: "%.1fs", Double(duration) / 1000))
                    }
                }

                if let endpoint = item.inboundEndpoint, !endpoint.isEmpty {
                    Text(endpoint + (item.requestType.map { " · " + $0 } ?? ""))
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }

    private func tag(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.16)))
            .foregroundStyle(color)
    }

    // MARK: - 排行

    @ViewBuilder
    private var rankingSection: some View {
        if rankingLoading && ranking.isEmpty {
            ProgressView().padding(.vertical, 40)
        } else if ranking.isEmpty {
            EmptyHint(text: "暂无排行数据", detail: "站点按模型汇总的近 30 天用量会出现在这里")
        } else {
            NativeCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("模型用量排行（实际花费）")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach(Array(ranking.enumerated()), id: \.element.id) { index, row in
                        VStack(spacing: 6) {
                            HStack(spacing: 8) {
                                Text("\(index + 1)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 18, alignment: .leading)
                                Text(row.model)
                                    .font(.caption.weight(.medium))
                                    .lineLimit(1)
                                Spacer()
                                Text(Money.usd(row.actualCost))
                                    .font(.caption.weight(.semibold))
                            }
                            HStack(spacing: 8) {
                                GeometryReader { geometry in
                                    let maxCost = ranking.map(\.actualCost).max() ?? 1
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(AIHubTheme.accent(for: colorScheme).opacity(0.7))
                                        .frame(width: max(2, geometry.size.width * (row.actualCost / max(maxCost, 0.000001))))
                                }
                                .frame(height: 4)
                                Text("\(row.requests) 次 · \(compact(row.totalTokens)) tk")
                                    .font(.system(size: 9))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 140, alignment: .trailing)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
    }

    // MARK: - 失败转移

    @ViewBuilder
    private var failoverSection: some View {
        if let failoverError = failoverError {
            DataErrorCard(message: failoverError) {
                Task { await loadFailovers() }
            }
        } else if failovers.isEmpty {
            EmptyHint(text: "没有失败转移记录",
                      detail: "站点这一栏当前为空；一旦上游失败并自动切组，这里会出现切换明细")
        } else {
            ForEach(failovers) { log in
                NativeCard {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(log.model ?? "—")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(log.status ?? "")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Text([log.reason, log.strategy, log.apiKey?.name].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(DateParser.short(log.createdAt))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    // MARK: - 数据

    private func query(page: Int) -> [URLQueryItem] {
        var items: [URLQueryItem] = [
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "page_size", value: String(pageSize))
        ]
        if let keyFilter = keyFilter {
            items.append(URLQueryItem(name: "api_key_id", value: String(keyFilter)))
        }
        if let modelFilter = modelFilter {
            items.append(URLQueryItem(name: "model", value: modelFilter))
        }
        if let dates = range.dates {
            items.append(URLQueryItem(name: "start_date", value: dates.0))
            items.append(URLQueryItem(name: "end_date", value: dates.1))
        }
        return items
    }

    private func statsQuery() -> [URLQueryItem] {
        var items: [URLQueryItem] = []
        if let keyFilter = keyFilter {
            items.append(URLQueryItem(name: "api_key_id", value: String(keyFilter)))
        }
        if let dates = range.dates {
            items.append(URLQueryItem(name: "start_date", value: dates.0))
            items.append(URLQueryItem(name: "end_date", value: dates.1))
        }
        if items.isEmpty {
            items.append(URLQueryItem(name: "period", value: "today"))
        }
        return items
    }

    private func reload() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        async let statsTask: UsageStats? = try? await APIClient.shared.get(UsageStats.self,
                                                                     path: "/usage/stats",
                                                                     query: statsQuery())
        do {
            let result = try await APIClient.shared.get(Page<UsageLogItem>.self, path: "/usage", query: query(page: 1))
            items = result.items
            page = result.page
            pages = result.pages
            total = Int64(result.total)
        } catch {
            errorMessage = error.localizedDescription
        }
        stats = await statsTask
        if tab == .ranking { await loadRanking() }
    }

    private func loadMore() async {
        guard !isLoadingMore, page < pages else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let result = try await APIClient.shared.get(Page<UsageLogItem>.self, path: "/usage", query: query(page: page + 1))
            items.append(contentsOf: result.items)
            page = result.page
            pages = result.pages
            total = Int64(result.total)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadRanking() async {
        rankingLoading = true
        defer { rankingLoading = false }
        do {
            let result = try await APIClient.shared.get(UsageRankingResponse.self, path: "/usage/dashboard/models")
            ranking = result.models
        } catch {
            ranking = []
        }
    }

    private func loadFailovers() async {
        failoverError = nil
        var query: [URLQueryItem] = [
            URLQueryItem(name: "page", value: "1"),
            URLQueryItem(name: "page_size", value: "50")
        ]
        if let keyFilter = keyFilter {
            query.append(URLQueryItem(name: "api_key_id", value: String(keyFilter)))
        }
        do {
            let result = try await APIClient.shared.get(Page<FailoverLogItem>.self, path: "/usage/failovers", query: query)
            failovers = result.items
            failoverLoaded = true
        } catch {
            failoverError = error.localizedDescription
            failoverLoaded = true
        }
    }

    private func refreshCurrentTab() async {
        switch tab {
        case .records:
            await reload()
        case .ranking:
            await loadRanking()
        case .failover:
            await loadFailovers()
        }
    }

    private func loadKeyOptions() async {
        guard keyOptions.isEmpty else { return }
        do {
            let result = try await APIClient.shared.get(PaginatedKeys.self,
                                                        path: "/keys",
                                                        query: [URLQueryItem(name: "page", value: "1"),
                                                                URLQueryItem(name: "page_size", value: "100")])
            keyOptions = result.items.map { APIKeyRef(id: $0.id, name: $0.name) }
        } catch {
            keyOptions = []
        }
    }

    private func compact(_ value: Int64) -> String {
        if value >= 1_000_000 { return String(format: "%.1fM", Double(value) / 1_000_000) }
        if value >= 1_000 { return String(format: "%.1fK", Double(value) / 1_000) }
        return "\(value)"
    }
}

// MARK: - 单条明细

struct UsageDetailSheet: View {
    let item: UsageLogItem
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        NavigationStack {
            List {
                Section("请求") {
                    labelled("记录 ID", "\(item.id)")
                    labelled("模型", item.model)
                    labelled("时间", DateParser.short(item.createdAt))
                    if let key = item.apiKey {
                        labelled("密钥", key.name ?? "#\(key.id)")
                    }
                    if let requestID = item.requestID {
                        labelled("请求 ID", requestID, mono: true)
                    }
                    if let endpoint = item.inboundEndpoint {
                        labelled("入站端点", endpoint, mono: true)
                    }
                    if let type = item.requestType {
                        labelled("类型", type + (item.stream == true ? " · 流式" : ""))
                    }
                    if let ip = item.ipAddress {
                        labelled("来源 IP", ip, mono: true)
                    }
                }

                Section("用量") {
                    labelled("输入", "\(item.inputTokens)")
                    labelled("输出", "\(item.outputTokens)")
                    if let cache = item.cacheReadTokens { labelled("缓存读取", "\(cache)") }
                    if let cache = item.cacheCreationTokens, cache > 0 { labelled("缓存写入", "\(cache)") }
                    labelled("合计", "\(item.totalTokens)")
                    if let ttft = item.firstTokenMs { labelled("首字耗时", String(format: "%.0f ms", Double(ttft))) }
                    if let duration = item.durationMs { labelled("总耗时", String(format: "%.0f ms", Double(duration))) }
                }

                Section("计费") {
                    labelled("原价", Money.usd(item.totalCost))
                    labelled("实付", Money.usd(item.actualCost))
                    if let rate = item.rateMultiplier {
                        labelled("倍率", "×" + String(format: "%.4g", rate))
                    }
                    if let value = item.inputCost { labelled("输入成本", Money.usd(value)) }
                    if let value = item.outputCost { labelled("输出成本", Money.usd(value)) }
                    if let value = item.cacheReadCost, value > 0 { labelled("缓存读取成本", Money.usd(value)) }
                    if let value = item.cacheCreationCost, value > 0 { labelled("缓存写入成本", Money.usd(value)) }
                    if let mode = item.billingMode { labelled("计费模式", mode) }
                }

                if let agent = item.userAgent {
                    Section("客户端") {
                        Text(agent)
                            .font(.caption2.monospaced())
                            .textSelection(.enabled)
                    }
                }
            }
            .navigationTitle("请求明细")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func labelled(_ title: String, _ value: String, mono: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value)
                .font(mono ? .caption2.monospaced() : .caption)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }
}
