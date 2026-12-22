import SwiftUI

/// 供应商大厅 — 原生渲染 `/providers`，与网页一致：**每个分组一张 monitor-panel 卡片**。
///
/// 数据：`GET /api/v2/public/providers?view=catalogue`、
/// `GET /api/v1/groups/available`（独占/订阅/图像属性）、
/// `GET /api/v1/provider-hall/blacklist`（服务器黑名单，上限 200）、
/// `GET /api/v1/provider-hall/group-tests`（可测试分组）、
/// `GET /api/v2/public/providers/series?range=&group_ids=`（卡片曲线）。
struct ProviderHallView: View {
    @Environment(\.colorScheme) private var colorScheme

    /// 与网页 monitor 面板上的排序头一一对应：默认 / 倍率 / 真实价格 / 用户平均 /
    /// 缓存命中 / 成功率 / TPS / 热度 / 评分。点同一个头在「最优↔最差」间切换。
    enum HallSortKey: String, CaseIterable, Identifiable {
        case defaultScore
        case priceMultiplier
        case effectivePrice
        case userAverage
        case cacheHitRate
        case successRate
        case tps
        case popularity
        case reviewScore

        var id: String { rawValue }

        var title: String {
            switch self {
            case .defaultScore: return "默认"
            case .priceMultiplier: return "倍率"
            case .effectivePrice: return "真实价格"
            case .userAverage: return "用户平均"
            case .cacheHitRate: return "缓存命中"
            case .successRate: return "成功率"
            case .tps: return "TPS"
            case .popularity: return "热度"
            case .reviewScore: return "评分"
            }
        }

        /// 数值小的更优（价格/倍率/延迟）。
        var lowerIsBetter: Bool {
            switch self {
            case .priceMultiplier, .effectivePrice, .userAverage: return true
            default: return false
            }
        }
    }

    enum SortDirection { case best, worst }

    private static let ranges = ["5m", "1h", "6h", "24h", "7d"]

    @State private var groups: [ProviderGroupRow] = []
    @State private var attributes: [Int64: ProviderGroupAttributes] = [:]
    @State private var blocked: Set<Int64> = []
    @State private var testable: Set<Int64> = []
    @State private var series: [Int64: GroupSeries] = [:]
    @State private var media: [Int64: ProviderImage] = [:]
    @State private var range: String = "1h"
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var loadedAt: Date?
    @State private var seriesLoading = false

    @State private var search = ""
    @State private var platform = ""
    @State private var sortKey: HallSortKey = .defaultScore
    @State private var sortDirection: SortDirection = .best
    @State private var minStars: Double = 0
    @State private var onlyDetected = false
    @State private var hideLongContext = false
    @State private var onlyAvailable = false
    @State private var onlyFavorite = false
    @State private var onlyBlocked = false
    @State private var favorites: Set<Int64> = ProviderFavorites.favorites()

    @State private var useGroupTarget: ProviderGroupRow?
    @State private var testTarget: ProviderGroupRow?
    @State private var detailTarget: ProviderGroupRow?
    @State private var showBlacklist = false
    @State private var galleryTarget: ProviderGroupRow?
    @State private var toast: String?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                if let errorMessage {
                    DataErrorCard(message: errorMessage) { Task { await reload() } }
                } else if isLoading && groups.isEmpty {
                    ProgressView().padding(.vertical, 40)
                } else if displayed.isEmpty {
                    EmptyHint(text: "没有匹配的分组", detail: "换个关键词，或放宽星级 / 检测筛选")
                } else {
                    summaryRow
                    ForEach(displayed) { group in
                        ProviderMonitorCard(
                            group: group,
                            attributes: attributes[group.id],
                            blacklisted: blocked.contains(group.id),
                            favorite: favorites.contains(group.id),
                            series: series[group.id],
                            testable: testable.contains(group.id),
                            preview: media[group.id],
                            onSelect: { detailTarget = group },
                            onUseGroup: { useGroupTarget = group },
                            onTest: { testTarget = group },
                            onOpenGallery: { galleryTarget = group },
                            onToggleFavorite: { toggleFavorite(group) },
                            onToggleBlock: { toggleBlock(group) }
                        )
                        .onAppear { loadSeriesIfNeeded(group.id) }
                    }
                    if displayed.count > 30 {
                        Text("只加载前 30 张卡片的曲线，点开任何一张取最新")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .padding(.top, 4)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .searchable(text: $search, prompt: "搜索分组编号 / 供应商 / 模型")
        .navigationTitle("供应商大厅")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await reload() }
        .task { if groups.isEmpty { await reload() } }
        .safeAreaInset(edge: .top) { headerBar }
        .sheet(item: $useGroupTarget) { group in
            UseGroupSheet(group: group) { message in
                toast = message
            }
        }
        .sheet(item: $testTarget) { group in
            GroupTestSheet(group: group)
        }
        .sheet(item: $detailTarget) { group in
            ProviderGroupDetailView(group: group)
        }
        .sheet(item: $galleryTarget) { group in
            GroupGallerySheet(group: group)
        }
        .sheet(isPresented: $showBlacklist) {
            BlacklistSheet { await reload() }
        }
        .overlay(alignment: .bottom) {
            if let toast {
                Text(toast)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Capsule().fill(.ultraThinMaterial))
                    .padding(.bottom, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .task {
                        try? await Task.sleep(nanoseconds: 2_200_000_000)
                        withAnimation { self.toast = nil }
                    }
            }
        }
        .onChange(of: range) { _ in
            series.removeAll()
            Task { await loadSeries(for: displayed.prefix(30).map(\.id)) }
        }
    }

    // MARK: 顶部筛选条

    private var platforms: [String] {
        Array(Set(groups.map(\.platform).filter { !$0.isEmpty })).sorted()
    }

    private var headerBar: some View {
        VStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    platformChip("全部", "")
                    ForEach(platforms, id: \.self) { platformChip($0, $0) }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    sortHeads

                    Menu {
                        Picker("最低星级", selection: $minStars) {
                            Text("不限星级").tag(0.0)
                            Text("≥ 3.0").tag(3.0)
                            Text("≥ 4.0").tag(4.0)
                            Text("≥ 4.5").tag(4.5)
                            Text("≥ 4.8").tag(4.8)
                        }
                    } label: {
                        filterChip(minStars > 0 ? String(format: "★ ≥ %.1f", minStars) : "星级",
                                   active: minStars > 0)
                    }

                    Menu {
                        Picker("时间维度", selection: $range) {
                            ForEach(Self.ranges, id: \.self) { Text($0).tag($0) }
                        }
                    } label: {
                        filterChip("曲线 " + range, active: range != "1h")
                    }

                    toggleChip("检测通过", isOn: $onlyDetected)
                    toggleChip("仅可用", isOn: $onlyAvailable)
                    toggleChip("隐藏 2×", isOn: $hideLongContext)
                    toggleChip("仅收藏", isOn: $onlyFavorite)

                    Button {
                        showBlacklist = true
                    } label: {
                        filterChip(blocked.isEmpty ? "黑名单" : "黑名单 \(blocked.count)", active: !blocked.isEmpty)
                    }
                    .buttonStyle(.plain)

                    if onlyBlocked {
                        Button { onlyBlocked = false } label: {
                            filterChip("显示全部", active: true)
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 7)
            }
        }
        .background(.ultraThinMaterial)
    }

    private func platformChip(_ title: String, _ value: String) -> some View {
        let selected = platform == value
        return Button { platform = value } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(selected
                                           ? AIHubTheme.accent(for: colorScheme).opacity(0.18)
                                           : AIHubTheme.cardBackground(for: colorScheme)))
                .foregroundStyle(selected ? AIHubTheme.accent(for: colorScheme) : .secondary)
        }
        .buttonStyle(.plain)
    }

    private func toggleChip(_ title: String, isOn: Binding<Bool>) -> some View {
        Button { isOn.wrappedValue.toggle() } label: {
            filterChip(title, active: isOn.wrappedValue)
        }
        .buttonStyle(.plain)
    }

    private func filterChip(_ title: String, active: Bool) -> some View {
        Text(title)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(active
                                       ? AIHubTheme.accent(for: colorScheme).opacity(0.16)
                                       : Color.secondary.opacity(0.10)))
            .foregroundStyle(active ? AIHubTheme.accent(for: colorScheme) : .secondary)
    }

    private var summaryRow: some View {
        HStack(spacing: 6) {
            Text("\(displayed.count) 个分组")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            if seriesLoading {
                ProgressView().controlSize(.mini)
            }
            Spacer()
            if let loadedAt {
                Text("更新 " + loadedAt.formatted(date: .omitted, time: .shortened))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 2)
    }

    // MARK: 过滤排序

    private var displayed: [ProviderGroupRow] {
        var result = groups
        if onlyBlocked {
            result = result.filter { blocked.contains($0.id) }
        } else {
            result = result.filter { !blocked.contains($0.id) }
        }
        if !platform.isEmpty { result = result.filter { $0.platform == platform } }
        if onlyAvailable { result = result.filter(\.available) }
        if onlyDetected { result = result.filter { ($0.detectionState ?? "").contains("completed") } }
        if hideLongContext { result = result.filter { !$0.longContextEnabled } }
        if minStars > 0 { result = result.filter { ($0.stars ?? 0) >= minStars } }
        if onlyFavorite { result = result.filter { favorites.contains($0.id) } }

        let keyword = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !keyword.isEmpty {
            result = result.filter { group in
                group.code.lowercased().contains(keyword)
                    || group.providerName.lowercased().contains(keyword)
                    || group.models.contains { $0.model.lowercased().contains(keyword) }
            }
        }

        return result.sorted { lhs, rhs in
            if sortKey == .defaultScore, lhs.available != rhs.available {
                return lhs.available
            }
            let a = sortValue(lhs, sortKey)
            let b = sortValue(rhs, sortKey)
            switch (a, b) {
            case (nil, nil):
                return lhs.id < rhs.id
            case (nil, _):
                return false
            case (_, nil):
                return true
            default:
                guard let a, let b else { return lhs.id < rhs.id }
                if a == b { return lhs.id < rhs.id }
                let ascending = sortAscending
                return ascending ? a < b : a > b
            }
        }
    }

    /// 「最优」方向下：越小越优的字段升序，其余降序；「最差」方向整体反过来。
    private var sortAscending: Bool {
        switch sortDirection {
        case .best: return sortKey.lowerIsBetter
        case .worst: return !sortKey.lowerIsBetter
        }
    }

    private var sortArrow: String { sortAscending ? "↑" : "↓" }

    private func sortValue(_ group: ProviderGroupRow, _ key: HallSortKey) -> Double? {
        switch key {
        case .defaultScore:
            return group.rankScores["overall"] ?? group.rankScores["hall_rank"]
        case .priceMultiplier:
            return group.multiplier
        case .effectivePrice:
            return group.effectiveMultiplier ?? group.multiplier
        case .userAverage:
            return Double(group.avgLatencyMs ?? group.ttftMs ?? 0) == 0
                ? nil : Double(group.avgLatencyMs ?? group.ttftMs ?? 0)
        case .cacheHitRate:
            return ProviderHallView.percentValue(group.cacheHitRate)
        case .successRate:
            guard let rate = group.successRate else { return nil }
            return rate > 1 ? rate / 100 : rate
        case .tps:
            return group.tps
        case .popularity:
            return group.popularityRank.map { -Double($0) }
        case .reviewScore:
            return group.stars
        }
    }

    static func percentValue(_ raw: String?) -> Double? {
        guard let raw = raw?.trimmingCharacters(in: .whitespaces), !raw.isEmpty, raw != "-" else { return nil }
        let cleaned = raw.replacingOccurrences(of: "%", with: "")
        guard let value = Double(cleaned) else { return nil }
        return raw.contains("%") ? value / 100 : (value > 1 ? value / 100 : value)
    }

    private var sortHeads: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                ForEach(HallSortKey.allCases) { key in
                    Button {
                        toggleSort(key)
                    } label: {
                        HStack(spacing: 2) {
                            Text(key.title)
                            if sortKey == key {
                                Text(sortArrow).font(.system(size: 8, weight: .bold))
                            }
                        }
                        .font(.system(size: 10, weight: sortKey == key ? .bold : .medium))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(sortKey == key
                                                   ? AIHubTheme.accent(for: colorScheme).opacity(0.16)
                                                   : Color.secondary.opacity(0.08)))
                        .foregroundStyle(sortKey == key ? AIHubTheme.accent(for: colorScheme) : .secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxWidth: 210)
    }

    private func toggleSort(_ key: HallSortKey) {
        if sortKey == key {
            sortDirection = sortDirection == .best ? .worst : .best
        } else {
            sortKey = key
            sortDirection = .best
        }
    }

    // MARK: 交互

    private func toggleFavorite(_ group: ProviderGroupRow) {
        ProviderFavorites.toggleFavorite(group.id)
        favorites = ProviderFavorites.favorites()
        toast = favorites.contains(group.id) ? "已收藏" : "已取消收藏"
    }

    private func toggleBlock(_ group: ProviderGroupRow) {
        let target = group.id
        let isBlocked = blocked.contains(target)
        Task {
            do {
                if isBlocked {
                    try await ProviderHallBlacklist.unblock(target)
                    blocked.remove(target)
                    toast = "已解除拉黑"
                } else {
                    _ = try await ProviderHallBlacklist.block(target)
                    blocked.insert(target)
                    toast = "已拉黑，不再出现在大厅"
                }
            } catch {
                toast = "拉黑失败：" + error.localizedDescription
            }
        }
    }

    private func loadSeriesIfNeeded(_ groupID: Int64) {
        guard series[groupID] == nil else { return }
        guard displayed.prefix(30).contains(where: { $0.id == groupID }) else { return }
        Task { await loadSeries(for: [groupID]) }
    }

    private func loadMedia(for ids: [Int64]) async {
        guard !ids.isEmpty else { return }
        do {
            let fetched = try await ProviderHallImages.latestMedia(groupIDs: ids)
            media.merge(fetched) { $1 }
        } catch {
            // 缩略图失败只是少一张图，不影响卡片其它数据。
        }
    }

    private func loadSeries(for ids: [Int64]) async {
        let pending = ids.filter { series[$0] == nil }
        guard !pending.isEmpty else { return }
        seriesLoading = true
        defer { seriesLoading = false }
        do {
            let fetched = try await ProviderHallAPI.batchSeries(groupIDs: pending, range: range)
            series.merge(fetched) { $1 }
        } catch {
            // 曲线失败不阻塞列表：卡片会显示「这段时间没有样本」。
        }
    }

    private func reload() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let catalogue = try await ProviderHallAPI.catalogueWithAttributes()
            groups = catalogue.items.flatMap(\.groups)
            attributes = catalogue.attributes

            if let payload = try? await ProviderHallBlacklist.list() {
                blocked = Set(payload.items.map(\.groupID))
            }
            testable = (try? await ProviderGroupTests.availableGroupIDs()) ?? []
            favorites = ProviderFavorites.favorites()
            series.removeAll()
            media.removeAll()
            loadedAt = Date()
            let visible = Array(displayed.prefix(30).map(\.id))
            await loadSeries(for: visible)
            await loadMedia(for: visible)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
