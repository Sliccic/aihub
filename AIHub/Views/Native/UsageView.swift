import SwiftUI
import UniformTypeIdentifiers

/// 使用记录 — 原生重做 `/usage`，与网页「使用记录」同源同功能：
/// 用量明细（`/usage` + `/usage/stats`）、错误请求（`/usage/errors`）、
/// 用户排行（`/usage/dashboard/models`）、故障转移（`/usage/failovers`），
/// 支持密钥/模型/请求类型/请求类别/计费模式筛选、时间范围（含自定义）、
/// 服务端排序，以及网页那套 17 列 CSV 导出。
struct UsageView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.colorScheme) private var colorScheme

    enum Tab: String, CaseIterable, Identifiable {
        case records = "用量明细"
        case errors = "错误请求"
        case ranking = "用户排行"
        case failover = "故障转移"
        var id: String { rawValue }
    }

    enum RangeFilter: String, CaseIterable, Identifiable {
        case all = "全部"
        case today = "今天"
        case day = "24 小时"
        case week = "7 天"
        case month = "30 天"
        case custom = "自定义"
        var id: String { rawValue }

        var dates: (String, String)? {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd"
            let now = Date()
            let calendar = Calendar(identifier: .gregorian)
            switch self {
            case .all, .custom:
                return nil
            case .today:
                let string = formatter.string(from: now)
                return (string, string)
            case .day, .week, .month:
                let days = self == .day ? 1 : (self == .week ? 7 : 30)
                let start = calendar.date(byAdding: .day, value: -days, to: now) ?? now
                return (formatter.string(from: start), formatter.string(from: now))
            }
        }
    }

    enum RequestTypeFilter: String, CaseIterable, Identifiable {
        case all = "全部类型"
        case stream = "流式"
        case sync = "同步"
        case ws = "WS"
        var id: String { rawValue }
        var value: String? { self == .all ? nil : rawValue == "WS" ? "ws_v2" : (self == .stream ? "stream" : "sync") }
    }

    enum SortOption: String, CaseIterable, Identifiable {
        case newest = "时间 新→旧"
        case oldest = "时间 旧→新"
        case modelAZ = "模型 A→Z"
        case modelZA = "模型 Z→A"
        var id: String { rawValue }
        var query: (String, String) {
            switch self {
            case .newest: return ("created_at", "desc")
            case .oldest: return ("created_at", "asc")
            case .modelAZ: return ("model", "asc")
            case .modelZA: return ("model", "desc")
            }
        }
    }

    @State private var tab: Tab = .records
    @State private var range: RangeFilter = .all
    @State private var customStart = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
    @State private var customEnd = Date()
    @State private var showCustomRange = false

    @State private var keyFilter: Int64?
    @State private var modelFilter: String = ""
    @State private var showModelSearch = false
    @State private var typeFilter: RequestTypeFilter = .all
    @State private var compactionOnly = false
    @State private var billingMode: String?
    @State private var sort: SortOption = .newest

    @State private var stats: UsageStats?
    @State private var items: [UsageLogItem] = []
    @State private var page = 1
    @State private var pages = 0
    @State private var total: Int64 = 0
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorMessage: String?

    @State private var ranking: [UsageRankingRow] = []
    @State private var rankingLoading = false
    @State private var failovers: [FailoverLogItem] = []
    @State private var failoverLoaded = false
    @State private var failoverError: String?

    @State private var errorItems: [UsageErrorItem] = []
    @State private var errorsDisabled = false
    @State private var errorsLoading = false
    @State private var errorsError: String?

    @State private var keyOptions: [APIKeyRef] = []
    @State private var selectedItem: UsageLogItem?
    @State private var selectedError: UsageErrorItem?

    @State private var exporting = false
    @State private var exportProgress: String?
    @State private var shareURL: URL?

    private let pageSize = 20

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                Picker("视图", selection: $tab) {
                    ForEach(Tab.allCases) { item in Text(item.rawValue).tag(item) }
                }
                .pickerStyle(.segmented)

                switch tab {
                case .records: recordsSection
                case .errors: errorsSection
                case .ranking: rankingSection
                case .failover: failoverSection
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
        .onChange(of: typeFilter) { _ in Task { await reload() } }
        .onChange(of: compactionOnly) { _ in Task { await reload() } }
        .onChange(of: billingMode) { _ in Task { await reload() } }
        .onChange(of: sort) { _ in Task { await reload() } }
        .onChange(of: tab) { newTab in
            Task {
                switch newTab {
                case .errors: if errorItems.isEmpty && !errorsDisabled { await loadErrors() }
                case .ranking: if ranking.isEmpty { await loadRanking() }
                case .failover: if !failoverLoaded { await loadFailovers() }
                default: break
                }
            }
        }
        .sheet(item: $selectedItem) { item in
            UsageDetailSheet(item: item)
        }
        .sheet(item: $selectedError) { item in
            UsageErrorDetailSheet(item: item)
        }
        .sheet(isPresented: $showCustomRange) {
            customRangeSheet
        }
        .sheet(isPresented: $showModelSearch) {
            modelSearchSheet
        }
        .sheet(item: Binding(get: { shareURL.map(ShareFile.init) },
                             set: { if $0 == nil { shareURL = nil } })) { file in
            ShareSheet(items: [file.url])
        }
    }

    // MARK: - 用量明细

    @ViewBuilder
    private var recordsSection: some View {
        if let stats { statsCard(stats) }
        filterBar

        if let errorMessage {
            DataErrorCard(message: errorMessage) { Task { await reload() } }
        } else if isLoading && items.isEmpty {
            ProgressView().padding(.vertical, 40)
        } else if items.isEmpty {
            EmptyHint(text: "未找到使用记录", detail: "请尝试调整筛选条件")
        } else {
            ForEach(items) { item in
                Button { selectedItem = item } label: { usageRow(item) }
                    .buttonStyle(.plain)
            }
            if page < pages {
                LoadMoreRow(isLoading: isLoadingMore) { Task { await loadMore() } }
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
                    Text("所选范围内 · \(rangeLabel)")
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
                    metric("总请求数", compact(stats.totalRequests))
                    metric("总 Token", compact(stats.totalTokens))
                    metric("总消费", Money.usd(stats.totalActualCost))
                    metric("标准价", Money.usd(stats.totalCost))
                }
                HStack(spacing: 12) {
                    statChip("输入", compact(stats.totalInputTokens))
                    statChip("输出", compact(stats.totalOutputTokens))
                    statChip("缓存", compact(stats.totalCacheTokens ?? 0))
                    statChip("平均耗时", String(format: "%.0f ms", stats.averageDurationMs))
                }
                HStack(spacing: 12) {
                    statChip("每次请求", String(format: "%@ · %@ tk", Money.usd(perRequestCost(stats)),
                                              compact(perRequestTokens(stats))))
                    if let cacheRate = cacheHitRate(stats) {
                        statChip("缓存命中率", String(format: "%.1f%%", cacheRate * 100))
                    }
                    Spacer(minLength: 0)
                }
                if let endpoints = stats.endpoints, !endpoints.isEmpty {
                    Divider().opacity(0.4)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("端点分布")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ForEach(endpoints.prefix(5)) { endpoint in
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

    private func perRequestCost(_ stats: UsageStats) -> Double {
        guard stats.totalRequests > 0 else { return 0 }
        return stats.totalActualCost / Double(stats.totalRequests)
    }

    private func perRequestTokens(_ stats: UsageStats) -> Int64 {
        guard stats.totalRequests > 0 else { return 0 }
        return stats.totalTokens / stats.totalRequests
    }

    private func cacheHitRate(_ stats: UsageStats) -> Double? {
        let cache = stats.totalCacheTokens ?? 0
        guard cache > 0, stats.totalInputTokens + cache > 0 else { return nil }
        return Double(cache) / Double(stats.totalInputTokens + cache)
    }

    private var rangeLabel: String {
        if range == .custom {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd"
            return formatter.string(from: customStart) + " ~ " + formatter.string(from: customEnd)
        }
        return range.rawValue
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                Menu {
                    Picker("时间范围", selection: $range) {
                        ForEach(RangeFilter.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    Divider()
                    Button("选择日期区间…") { showCustomRange = true }
                } label: {
                    chip(rangeLabel, active: range != .all)
                }

                Menu {
                    Button { keyFilter = nil } label: {
                        Label("全部密钥", systemImage: keyFilter == nil ? "checkmark" : "key")
                    }
                    ForEach(keyOptions) { key in
                        Button {
                            keyFilter = key.id
                        } label: {
                            Label(key.name ?? "#\(key.id)", systemImage: keyFilter == key.id ? "checkmark" : "key.fill")
                        }
                    }
                } label: {
                    chip(keyName ?? "全部密钥", active: keyFilter != nil)
                }

                Button { showModelSearch = true } label: {
                    chip(modelFilter.isEmpty ? "全部模型" : modelFilter, active: !modelFilter.isEmpty)
                }
                .buttonStyle(.plain)

                Menu {
                    Picker("类型", selection: $typeFilter) {
                        ForEach(RequestTypeFilter.allCases) { item in Text(item.rawValue).tag(item) }
                    }
                } label: {
                    chip(typeFilter.rawValue, active: typeFilter != .all)
                }

                Button { compactionOnly.toggle() } label: {
                    chip(compactionOnly ? "仅原生压缩" : "全部请求", active: compactionOnly)
                }
                .buttonStyle(.plain)

                Menu {
                    Button { billingMode = nil } label: {
                        Label("全部计费", systemImage: billingMode == nil ? "checkmark" : "creditcard")
                    }
                    Button { billingMode = "token" } label: {
                        Label("按 Token", systemImage: billingMode == "token" ? "checkmark" : "creditcard")
                    }
                    Button { billingMode = "request" } label: {
                        Label("按次", systemImage: billingMode == "request" ? "checkmark" : "creditcard")
                    }
                    Button { billingMode = "image" } label: {
                        Label("按图", systemImage: billingMode == "image" ? "checkmark" : "creditcard")
                    }
                } label: {
                    chip(billingModeLabel, active: billingMode != nil)
                }

                Menu {
                    Picker("排序", selection: $sort) {
                        ForEach(SortOption.allCases) { item in Text(item.rawValue).tag(item) }
                    }
                } label: {
                    chip(sort.rawValue, active: sort != .newest)
                }

                Button { Task { await exportCSV() } } label: {
                    chip(exporting ? (exportProgress ?? "导出中…") : "导出 CSV", active: exporting)
                }
                .buttonStyle(.plain)
                .disabled(exporting || total == 0)

                if hasActiveFilters {
                    Button { resetFilters() } label: { chip("重置", active: true) }
                        .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var hasActiveFilters: Bool {
        keyFilter != nil || !modelFilter.isEmpty || typeFilter != .all
            || compactionOnly || billingMode != nil || range != .all
    }

    private var keyName: String? {
        guard let keyFilter else { return nil }
        return keyOptions.first { $0.id == keyFilter }?.name ?? "#\(keyFilter)"
    }

    private var billingModeLabel: String {
        switch billingMode {
        case "token": return "按 Token"
        case "request": return "按次"
        case "image": return "按图"
        default: return "全部计费"
        }
    }

    private func resetFilters() {
        range = .all
        keyFilter = nil
        modelFilter = ""
        typeFilter = .all
        compactionOnly = false
        billingMode = nil
        Task { await reload() }
    }

    private func chip(_ title: String, active: Bool) -> some View {
        Text(title)
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(active
                                       ? AIHubTheme.accent(for: colorScheme).opacity(0.16)
                                       : Color.secondary.opacity(0.10)))
            .foregroundStyle(active ? AIHubTheme.accent(for: colorScheme) : .secondary)
    }

    private func metric(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .lineLimit(1)
            Text(title)
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
        }
    }

    private func statChip(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.system(size: 11, weight: .semibold))
            Text(title).font(.system(size: 8)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color.secondary.opacity(0.08)))
    }

    // MARK: 单行

    private func usageRow(_ item: UsageLogItem) -> some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(item.model)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    if item.stream == true { tag("流式", AIHubTheme.iconSky) }
                    if item.requestType == "ws_v2" || item.openaiWSMode != nil { tag("WS", AIHubTheme.iconIndigo) }
                    if item.nativeCompactionV2 == true { tag("压缩", AIHubTheme.iconPurple) }
                    Spacer(minLength: 4)
                    Text(Money.usd(item.actualCost))
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                }
                HStack(spacing: 6) {
                    Text(DateParser.short(item.createdAt))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    if let key = item.apiKey { Text("· " + (key.name ?? "#\(key.id)"))
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                    Spacer(minLength: 0)
                    if let rate = item.rateMultiplier {
                        Text("×" + String(format: "%.3g", rate))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 6) {
                    statChip("入", compact(Int64(item.inputTokens)))
                    statChip("出", compact(Int64(item.outputTokens)))
                    if let cache = item.cacheReadTokens { statChip("缓存读", compact(Int64(cache))) }
                    if let create = item.cacheCreationTokens, create > 0 { statChip("缓存写", compact(Int64(create))) }
                    if let ttft = item.firstTokenMs { statChip("首字", String(format: "%.1fs", Double(ttft) / 1000)) }
                    if let duration = item.durationMs { statChip("耗时", String(format: "%.1fs", Double(duration) / 1000)) }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 6) {
                    Text(item.inboundEndpoint ?? "—")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if let group = item.group?.name {
                        Text(group).font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1)
                    }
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

    // MARK: - 错误请求

    @ViewBuilder
    private var errorsSection: some View {
        if errorsDisabled {
            NativeCard {
                VStack(alignment: .leading, spacing: 6) {
                    Text("该部署已关闭错误请求视图").font(.subheadline.weight(.semibold))
                    Text("`GET /usage/errors` 返回 403 Error requests view is disabled，网页上这一栏同样打不开。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else if let errorsError {
            DataErrorCard(message: errorsError) { Task { await loadErrors() } }
        } else if errorsLoading && errorItems.isEmpty {
            ProgressView().padding(.vertical, 40)
        } else if errorItems.isEmpty {
            EmptyHint(text: "暂无错误请求", detail: "失败的上游调用会出现在这里")
        } else {
            ForEach(errorItems) { item in
                Button { selectedError = item } label: {
                    NativeCard {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 6) {
                                Text(item.model ?? "—").font(.subheadline.weight(.semibold)).lineLimit(1)
                                if let code = item.statusCode {
                                    Text("\(code)")
                                        .font(.system(size: 9, weight: .bold))
                                        .padding(.horizontal, 5).padding(.vertical, 1)
                                        .background(Capsule().fill(AIHubTheme.iconRose.opacity(0.15)))
                                        .foregroundStyle(AIHubTheme.iconRose)
                                }
                                Spacer()
                                Text(DateParser.short(item.createdAt))
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            if let message = item.message {
                                Text(message).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                            }
                            HStack(spacing: 6) {
                                if let category = item.category { tag(category, AIHubTheme.iconAmber) }
                                if let platform = item.platform { tag(platform.uppercased(), AIHubTheme.iconSky) }
                                if let key = item.keyName { Text(key).font(.system(size: 9)).foregroundStyle(.secondary) }
                                Spacer(minLength: 0)
                            }
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - 排行

    @ViewBuilder
    private var rankingSection: some View {
        if rankingLoading && ranking.isEmpty {
            ProgressView().padding(.vertical, 40)
        } else if ranking.isEmpty {
            EmptyHint(text: "暂无排行数据", detail: "站点按模型汇总的用量会出现在这里")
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
                                Text(row.model).font(.caption.weight(.medium)).lineLimit(1)
                                Spacer()
                                Text(Money.usd(row.actualCost)).font(.caption.weight(.semibold))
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
        if let failoverError {
            DataErrorCard(message: failoverError) { Task { await loadFailovers() } }
        } else if failovers.isEmpty {
            EmptyHint(text: "没有故障转移记录",
                      detail: "站点这一栏当前为空；一旦上游失败并自动切组，这里会出现切换明细")
        } else {
            ForEach(failovers) { log in
                NativeCard {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(log.model ?? "—").font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(log.status ?? "").font(.caption2).foregroundStyle(.secondary)
                        }
                        Text([log.reason, log.strategy, log.apiKey?.name].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption2).foregroundStyle(.secondary)
                        Text(DateParser.short(log.createdAt))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    // MARK: - 查询

    private var effectiveDates: (String, String)? {
        if range == .custom {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd"
            return (formatter.string(from: customStart), formatter.string(from: customEnd))
        }
        return range.dates
    }

    private func query(page: Int, pageSize: Int = 20) -> [URLQueryItem] {
        var items: [URLQueryItem] = [
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "page_size", value: String(pageSize))
        ]
        if let keyFilter { items.append(URLQueryItem(name: "api_key_id", value: String(keyFilter))) }
        if !modelFilter.isEmpty { items.append(URLQueryItem(name: "model", value: modelFilter)) }
        if let dates = effectiveDates {
            items.append(URLQueryItem(name: "start_date", value: dates.0))
            items.append(URLQueryItem(name: "end_date", value: dates.1))
        }
        if let type = typeFilter.value { items.append(URLQueryItem(name: "request_type", value: type)) }
        if compactionOnly { items.append(URLQueryItem(name: "native_compaction_v2", value: "true")) }
        if let billingMode { items.append(URLQueryItem(name: "billing_mode", value: billingMode)) }
        let (sortBy, order) = sort.query
        items.append(URLQueryItem(name: "sort_by", value: sortBy))
        items.append(URLQueryItem(name: "sort_order", value: order))
        return items
    }

    private func statsQuery() -> [URLQueryItem] {
        var items: [URLQueryItem] = []
        if let keyFilter { items.append(URLQueryItem(name: "api_key_id", value: String(keyFilter))) }
        if let dates = effectiveDates {
            items.append(URLQueryItem(name: "start_date", value: dates.0))
            items.append(URLQueryItem(name: "end_date", value: dates.1))
        }
        if items.isEmpty { items.append(URLQueryItem(name: "period", value: "today")) }
        return items
    }

    // MARK: - 数据加载

    private func reload() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let result = try await APIClient.shared.get(Page<UsageLogItem>.self, path: "/usage",
                                                        query: query(page: 1, pageSize: pageSize))
            items = result.items
            page = result.page
            pages = result.pages
            total = Int64(result.total)
        } catch {
            errorMessage = error.localizedDescription
        }
        stats = try? await APIClient.shared.get(UsageStats.self, path: "/usage/stats", query: statsQuery())
    }

    private func loadMore() async {
        guard !isLoadingMore, page < pages else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let result = try await APIClient.shared.get(Page<UsageLogItem>.self, path: "/usage",
                                                        query: query(page: page + 1, pageSize: pageSize))
            items.append(contentsOf: result.items)
            page = result.page
            pages = result.pages
            total = Int64(result.total)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadErrors() async {
        errorsLoading = true
        errorsError = nil
        defer { errorsLoading = false }
        var query: [URLQueryItem] = [
            URLQueryItem(name: "page", value: "1"),
            URLQueryItem(name: "page_size", value: "50")
        ]
        if let dates = effectiveDates {
            query.append(URLQueryItem(name: "start_date", value: dates.0))
            query.append(URLQueryItem(name: "end_date", value: dates.1))
        }
        if let keyFilter { query.append(URLQueryItem(name: "api_key_id", value: String(keyFilter))) }
        do {
            let result = try await APIClient.shared.get(Page<UsageErrorItem>.self, path: "/usage/errors", query: query)
            errorItems = result.items
            errorsDisabled = false
        } catch {
            if error.localizedDescription.contains("403") || error.localizedDescription.contains("disabled") {
                errorsDisabled = true
            } else {
                errorsError = error.localizedDescription
            }
        }
    }

    private func loadRanking() async {
        rankingLoading = true
        defer { rankingLoading = false }
        ranking = (try? await APIClient.shared.get(UsageRankingResponse.self, path: "/usage/dashboard/models"))?.models ?? []
    }

    private func loadFailovers() async {
        failoverError = nil
        var query: [URLQueryItem] = [
            URLQueryItem(name: "page", value: "1"),
            URLQueryItem(name: "page_size", value: "50")
        ]
        if let keyFilter { query.append(URLQueryItem(name: "api_key_id", value: String(keyFilter))) }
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
        case .records: await reload()
        case .errors: await loadErrors()
        case .ranking: await loadRanking()
        case .failover: await loadFailovers()
        }
    }

    private func loadKeyOptions() async {
        guard keyOptions.isEmpty else { return }
        let page = try? await APIClient.shared.get(PaginatedKeys.self, path: "/keys",
                                                   query: [URLQueryItem(name: "page", value: "1"),
                                                           URLQueryItem(name: "page_size", value: "100")])
        keyOptions = (page?.items ?? []).map { APIKeyRef(id: $0.id, name: $0.name) }
    }

    // MARK: - 导出 CSV（网页那 17 列）

    private func exportCSV() async {
        guard !exporting else { return }
        exporting = true
        exportProgress = "准备导出…"
        defer {
            exporting = false
            exportProgress = nil
        }
        var rows: [UsageLogItem] = []
        var currentPage = 1
        let pageSize = 100
        while true {
            guard let result = try? await APIClient.shared.get(Page<UsageLogItem>.self, path: "/usage",
                                                               query: query(page: currentPage, pageSize: pageSize))
            else { break }
            rows.append(contentsOf: result.items)
            exportProgress = "已导出 \(rows.count)/\(result.total) 条"
            if currentPage >= result.pages || result.items.isEmpty || rows.count >= result.total { break }
            currentPage += 1
            if currentPage > 200 { break }
        }
        guard !rows.isEmpty else {
            exportProgress = "没有可导出的数据"
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            return
        }

        let header = ["Time", "API Key Name", "Model", "Reasoning Effort", "Inbound Endpoint",
                      "IP Address", "Type", "Billing Mode", "Input Tokens", "Output Tokens",
                      "Cache Read Tokens", "Cache Creation Tokens", "Rate Multiplier",
                      "Billed Cost", "Original Cost", "First Token (ms)", "Duration (ms)"]
        func esc(_ value: String) -> String {
            if value.contains(",") || value.contains("\"") || value.contains("\n") {
                return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            }
            return value
        }
        var lines = [header.map(esc).joined(separator: ",")]
        for row in rows {
            let fields = [
                row.createdAt ?? "",
                row.apiKey?.name ?? "",
                row.model,
                "",
                row.inboundEndpoint ?? "",
                row.ipAddress ?? "",
                Self.typeLabel(row),
                row.billingMode ?? "",
                String(row.inputTokens),
                String(row.outputTokens),
                row.cacheReadTokens.map(String.init) ?? "",
                row.cacheCreationTokens.map(String.init) ?? "",
                row.rateMultiplier.map { String(format: "%g", $0) } ?? "",
                String(format: "%.8f", row.actualCost),
                String(format: "%.8f", row.totalCost),
                row.firstTokenMs.map(String.init) ?? "",
                row.durationMs.map(String.init) ?? ""
            ]
            lines.append(fields.map(esc).joined(separator: ","))
        }
        let csv = "\u{FEFF}" + lines.joined(separator: "\n")
        let name = "usage_\(effectiveDates?.0 ?? "all")_to_\(effectiveDates?.1 ?? "all").csv"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try csv.data(using: .utf8)?.write(to: url)
            shareURL = url
            exportProgress = "已导出 \(rows.count) 条"
        } catch {
            exportProgress = "导出失败：" + error.localizedDescription
            try? await Task.sleep(nanoseconds: 2_000_000_000)
        }
    }

    static func typeLabel(_ row: UsageLogItem) -> String {
        switch row.requestType {
        case "cyber": return "Cyber"
        case "live": return "Live"
        case "ws_v2": return "WS"
        case "stream": return "Stream"
        case "sync": return "Sync"
        default: return row.stream == true ? "Stream" : "Unknown"
        }
    }

    private func compact(_ value: Int64) -> String {
        if value >= 1_000_000 { return String(format: "%.1fM", Double(value) / 1_000_000) }
        if value >= 1_000 { return String(format: "%.1fK", Double(value) / 1_000) }
        return "\(value)"
    }

    // MARK: - 小 sheet

    private var customRangeSheet: some View {
        NavigationStack {
            Form {
                DatePicker("开始", selection: $customStart, displayedComponents: .date)
                DatePicker("结束", selection: $customEnd, displayedComponents: .date)
            }
            .navigationTitle("自定义时间范围")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { showCustomRange = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("应用") {
                        range = .custom
                        showCustomRange = false
                        Task { await reload() }
                    }
                }
            }
        }
    }

    private var modelSearchSheet: some View {
        NavigationStack {
            Form {
                TextField("模型名（支持前缀/精确）", text: $modelFilter)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Section {
                    Button("清空") { modelFilter = "" }
                }
            }
            .navigationTitle("模型筛选")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("应用") {
                        showModelSearch = false
                        Task { await reload() }
                    }
                }
            }
        }
    }
}

// MARK: - 单条明细

struct UsageDetailSheet: View {
    let item: UsageLogItem
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("请求") {
                    labelled("记录 ID", "\(item.id)")
                    labelled("模型", item.model)
                    labelled("时间", DateParser.short(item.createdAt))
                    if let group = item.group?.name { labelled("分组", group) }
                    if let key = item.apiKey { labelled("密钥", key.name ?? "#\(key.id)") }
                    if let requestID = item.requestID { labelled("请求 ID", requestID, mono: true) }
                    if let endpoint = item.inboundEndpoint { labelled("入站端点", endpoint, mono: true) }
                    labelled("类型", UsageView.typeLabel(item) + (item.stream == true ? " · 流式" : ""))
                    if let mode = item.billingMode { labelled("计费模式", mode) }
                    if let rate = item.rateMultiplier { labelled("倍率", String(format: "%.4g", rate)) }
                    if let rateMode = item.rateMode { labelled("倍率来源", rateMode + (item.ratePeriod.map { " · " + $0 } ?? "")) }
                    if item.nativeCompactionV2 == true { labelled("原生压缩", "是") }
                    if item.longContextBillingApplied == true { labelled("长上下文计费", "已应用") }
                }

                Section("Token 明细") {
                    labelled("输入", "\(item.inputTokens)")
                    labelled("输出", "\(item.outputTokens)")
                    if let read = item.cacheReadTokens { labelled("缓存读取", "\(read)") }
                    if let create = item.cacheCreationTokens { labelled("缓存创建", "\(create)") }
                    if let ttl = item.cacheTTLOverridden, ttl {
                        labelled("缓存 TTL", "已 Override")
                    }
                    let breakdown: [(String, Int?)] = [
                        ("5m 档", item.cacheCreation5mTokens),
                        ("30m 档", item.cacheCreation30mTokens),
                        ("1h 档", item.cacheCreation1hTokens),
                        ("12h 档", item.cacheCreation12hTokens)
                    ]
                    ForEach(Array(breakdown.enumerated()), id: \.offset) { _, entry in
                        if let value = entry.1, value > 0 {
                            labelled(entry.0, "\(value)")
                        }
                    }
                    labelled("合计", "\(item.totalTokens)")
                }

                Section("费用明细") {
                    labelled("实际扣费", Money.usd(item.actualCost))
                    labelled("标准价", Money.usd(item.totalCost))
                    if let cost = item.inputCost { labelled("输入费用", Money.usd(cost)) }
                    if let cost = item.outputCost { labelled("输出费用", Money.usd(cost)) }
                    if let cost = item.cacheReadCost { labelled("缓存读取费用", Money.usd(cost)) }
                    if let cost = item.cacheCreationCost { labelled("缓存创建费用", Money.usd(cost)) }
                    if let cost = item.imageInputCost { labelled("图片输入费用", Money.usd(cost)) }
                    if let cost = item.imageOutputCost { labelled("图片输出费用", Money.usd(cost)) }
                    if let pricing = item.pricingAt { labelled("计价依据", pricing, mono: true) }
                }

                if item.mediaType != nil || item.imageCount != nil {
                    Section("图片") {
                        if let media = item.mediaType { labelled("媒体类型", media) }
                        if let count = item.imageCount { labelled("张数", "\(count)") }
                        if let size = item.imageSize { labelled("计费尺寸", size) }
                        if let size = item.imageInputSize { labelled("输入尺寸", size) }
                        if let size = item.imageOutputSize { labelled("输出尺寸", size) }
                        if let tokens = item.imageInputTokens { labelled("图片输入 Token", "\(tokens)") }
                        if let tokens = item.imageOutputTokens { labelled("图片输出 Token", "\(tokens)") }
                        if let source = item.imageSizeSource { labelled("尺寸来源", source) }
                    }
                }

                Section("时延") {
                    if let ttft = item.firstTokenMs { labelled("首字", "\(ttft) ms") }
                    if let duration = item.durationMs { labelled("总耗时", "\(duration) ms") }
                    if let duration = item.durationMs, duration > 0 {
                        let tps = Double(item.outputTokens) / (Double(duration) / 1000)
                        labelled("输出 TPS", String(format: "%.1f tok/s", tps))
                    }
                }

                Section("客户端") {
                    if let ip = item.ipAddress { labelled("IP", ip, mono: true) }
                    if let ua = item.userAgent { labelled("User-Agent", ua) }
                    if let account = item.accountID { labelled("账号 ID", "\(account)") }
                    if let user = item.userID { labelled("用户 ID", "\(user)") }
                }
            }
            .navigationTitle("使用记录详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("关闭") { dismiss() } }
            }
        }
    }

    @ViewBuilder
    private func labelled(_ title: String, _ value: String, mono: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value)
                .font(mono ? .system(size: 11, design: .monospaced) : .caption)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }
}

// MARK: - 错误请求详情

struct UsageErrorDetailSheet: View {
    let item: UsageErrorItem
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("请求") {
                    row("记录 ID", "\(item.id)")
                    row("模型", item.model ?? "—")
                    row("时间", DateParser.short(item.createdAt))
                    if let key = item.keyName { row("密钥", key) }
                    if let group = item.group?.name { row("分组", group) }
                    row("类型", item.requestType ?? "—")
                }
                Section("错误") {
                    row("状态码", item.statusCode.map(String.init) ?? "—")
                    if let upstream = item.upstreamStatusCode { row("上游状态码", "\(upstream)") }
                    if let category = item.category { row("分类", category) }
                    if let platform = item.platform { row("平台", platform) }
                    if let message = item.message { row("信息", message) }
                }
                Section("客户端") {
                    if let ip = item.ipAddress { row("IP", ip) }
                    if let ua = item.userAgent { row("User-Agent", ua) }
                }
            }
            .navigationTitle("错误请求详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("关闭") { dismiss() } }
            }
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value).font(.caption).multilineTextAlignment(.trailing)
        }
    }
}

// MARK: - 分享

struct ShareFile: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
