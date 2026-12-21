import SwiftUI

/// 供应商大厅 — 原生渲染 `/providers`
/// (`GET /api/v2/public/providers?view=catalogue` + `GET /groups/available`).
///
/// 网页卡片上的那排指标全部保留：倍率、星级、成功率、TPS、缓存命中、
/// 首字、模型数、价格区间、人气排名、排名分、健康告警、独占/订阅类型。
/// 手机上的差别只有布局：指标折行成 chip，长列表用展开折叠。
struct ProviderHallView: View {
    @Environment(\.colorScheme) private var colorScheme

    enum SortMode: String, CaseIterable, Identifiable {
        case multiplier = "倍率低→高"
        case stars = "评分高→低"
        case success = "成功率高→低"
        case speed = "TPS 高→低"
        case ttft = "首字快→慢"
        case popularity = "人气高→低"

        var id: String { rawValue }
    }

    @State private var providers: [ProviderItem] = []
    @State private var attributes: [Int64: ProviderGroupAttributes] = [:]
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?
    @State private var search: String = ""
    @State private var platform: String = ""
    @State private var sort: SortMode = .multiplier
    @State private var onlyAvailable: Bool = false
    @State private var onlyImage: Bool = false
    @State private var onlyFavorite: Bool = false
    @State private var favorites: Set<Int64> = ProviderFavorites.favorites()
    @State private var hidden: Set<Int64> = ProviderFavorites.hiddenGroups()
    @State private var expanded: Set<String> = []
    @State private var openedGroup: ProviderGroupRow?
    @State private var loadedAt: Date?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                if let errorMessage = errorMessage {
                    DataErrorCard(message: errorMessage) {
                        Task { await reload() }
                    }
                } else if isLoading && providers.isEmpty {
                    ProgressView().padding(.vertical, 40)
                } else if displayed.isEmpty {
                    EmptyHint(text: "没有匹配的供应商", detail: "换个关键词、平台，或者关掉筛选")
                } else {
                    HStack {
                        Text("\(displayed.count) 家 · \(groupCount) 个分组")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                        if let loadedAt = loadedAt {
                            Text("更新于 " + loadedAt.formatted(date: .omitted, time: .shortened))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 2)

                    ForEach(displayed) { provider in
                        providerCard(provider)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .searchable(text: $search, prompt: "搜索供应商 / 分组编号 / 模型")
        .navigationTitle("供应商大厅")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await reload() }
        .task {
            if providers.isEmpty { await reload() }
        }
        .onAppear {
            favorites = ProviderFavorites.favorites()
            hidden = ProviderFavorites.hiddenGroups()
        }
        .onChange(of: openedGroup?.id) { value in
            if value == nil {
                favorites = ProviderFavorites.favorites()
                hidden = ProviderFavorites.hiddenGroups()
            }
        }
        .sheet(item: $openedGroup) { group in
            ProviderGroupDetailView(group: group)
        }
        .safeAreaInset(edge: .top) {
            headerBar
        }
    }

    // MARK: 顶部条（平台 + 排序 + 开关）

    private var groupCount: Int {
        displayed.reduce(0) { $0 + $1.groups.count }
    }

    private var platforms: [String] {
        Array(Set(providers.map { $0.platform }.filter { !$0.isEmpty })).sorted()
    }

    private var headerBar: some View {
        VStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip(title: "全部平台", value: "")
                    ForEach(platforms, id: \.self) { item in
                        chip(title: item, value: item)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }

            HStack(spacing: 8) {
                Menu {
                    Picker("排序", selection: $sort) {
                        ForEach(SortMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                } label: {
                    filterChip(title: "排序：" + sort.rawValue, active: sort != .multiplier)
                }

                Button {
                    onlyAvailable.toggle()
                } label: {
                    filterChip(title: "仅可用", active: onlyAvailable)
                }
                .buttonStyle(.plain)

                Button {
                    onlyImage.toggle()
                } label: {
                    filterChip(title: "支持图像", active: onlyImage)
                }
                .buttonStyle(.plain)

                Button {
                    onlyFavorite.toggle()
                } label: {
                    filterChip(title: "仅收藏", active: onlyFavorite)
                }
                .buttonStyle(.plain)

                Spacer()

                if !expanded.isEmpty {
                    Button("全部收起") { expanded.removeAll() }
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 6)
        }
        .background(.ultraThinMaterial)
    }

    private func chip(title: String, value: String) -> some View {
        let selected = platform == value
        return Button {
            platform = value
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    Capsule().fill(selected
                                   ? AIHubTheme.accent(for: colorScheme).opacity(0.18)
                                   : AIHubTheme.cardBackground(for: colorScheme))
                )
                .foregroundStyle(selected ? AIHubTheme.accent(for: colorScheme) : .secondary)
        }
        .buttonStyle(.plain)
    }

    private func filterChip(title: String, active: Bool) -> some View {
        Text(title)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Capsule().fill(active
                               ? AIHubTheme.accent(for: colorScheme).opacity(0.16)
                               : Color.secondary.opacity(0.10))
            )
            .foregroundStyle(active ? AIHubTheme.accent(for: colorScheme) : .secondary)
    }

    // MARK: 过滤 / 排序

    private var displayed: [ProviderItem] {
        var result = providers.filter { provider in
            !provider.groups.allSatisfy { hidden.contains($0.id) }
        }
        if !platform.isEmpty {
            result = result.filter { $0.platform == platform }
        }
        if onlyFavorite {
            result = result.filter { provider in
                provider.groups.contains { favorites.contains($0.id) }
            }
        }
        if onlyAvailable {
            result = result.filter { $0.isAvailable }
        }
        if onlyImage {
            result = result.filter { $0.supportsImage }
        }
        let keyword = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !keyword.isEmpty {
            result = result.filter { provider in
                provider.name.lowercased().contains(keyword)
                    || provider.groups.contains { group in
                        group.code.lowercased().contains(keyword)
                            || group.models.contains { $0.model.lowercased().contains(keyword) }
                    }
            }
        }
        return result.sorted { lhs, rhs in
            switch sort {
            case .multiplier:
                if lhs.bestMultiplier == rhs.bestMultiplier { return lhs.name < rhs.name }
                return lhs.bestMultiplier < rhs.bestMultiplier
            case .stars:
                let a = lhs.bestStars ?? 0, b = rhs.bestStars ?? 0
                return a == b ? lhs.bestMultiplier < rhs.bestMultiplier : a > b
            case .success:
                let a = lhs.bestSuccessRate ?? 0, b = rhs.bestSuccessRate ?? 0
                return a == b ? lhs.bestMultiplier < rhs.bestMultiplier : a > b
            case .speed:
                let a = lhs.bestTps ?? 0, b = rhs.bestTps ?? 0
                return a == b ? lhs.bestMultiplier < rhs.bestMultiplier : a > b
            case .ttft:
                let a = lhs.bestTtftMs ?? Int.max, b = rhs.bestTtftMs ?? Int.max
                return a == b ? lhs.bestMultiplier < rhs.bestMultiplier : a < b
            case .popularity:
                let a = lhs.bestPopularityRank ?? Int.max, b = rhs.bestPopularityRank ?? Int.max
                return a == b ? lhs.bestMultiplier < rhs.bestMultiplier : a < b
            }
        }
    }

    // MARK: 供应商卡片

    private func providerCard(_ provider: ProviderItem) -> some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 9) {
                Button {
                    if expanded.contains(provider.id) {
                        expanded.remove(provider.id)
                    } else {
                        expanded.insert(provider.id)
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(provider.name)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                HStack(spacing: 5) {
                                    if !provider.platform.isEmpty {
                                        miniTag(provider.platform.uppercased(), AIHubTheme.iconSky)
                                    }
                                    Text("\(provider.groups.count) 组")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    if provider.groups.contains(where: { favorites.contains($0.id) }) {
                                        Image(systemName: "star.fill")
                                            .font(.system(size: 8))
                                            .foregroundStyle(AIHubTheme.iconAmber)
                                    }
                                    if provider.isAvailable {
                                        Text("可用").font(.caption2).foregroundStyle(AIHubTheme.iconEmerald)
                                    } else {
                                        Text("不可用").font(.caption2).foregroundStyle(.red)
                                    }
                                }
                            }
                            Spacer(minLength: 4)
                            VStack(alignment: .trailing, spacing: 2) {
                                if provider.bestMultiplier.isFinite {
                                    Text(multiplierText(provider.bestMultiplier))
                                        .font(.system(size: 17, weight: .bold, design: .rounded))
                                        .foregroundStyle(AIHubTheme.accent(for: colorScheme))
                                }
                                if let stars = provider.bestStars, stars > 0 {
                                    HStack(spacing: 2) {
                                        Image(systemName: "star.fill").font(.system(size: 8))
                                        Text(String(format: "%.1f", stars))
                                    }
                                    .font(.caption2)
                                    .foregroundStyle(AIHubTheme.iconAmber)
                                }
                            }
                            Image(systemName: expanded.contains(provider.id) ? "chevron.up" : "chevron.down")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .padding(.top, 2)
                        }

                        // 指标 chip 行
                        HStack(spacing: 6) {
                            if let success = provider.bestSuccessRate {
                                metricChip("成功率", String(format: "%.1f%%", success * 100))
                            }
                            if let tps = provider.bestTps, tps > 0 {
                                metricChip("TPS", compactTps(tps))
                            }
                            if let ttft = provider.bestTtftMs {
                                metricChip("首字", String(format: "%.1fs", Double(ttft) / 1000))
                            }
                            if let cache = provider.groups.compactMap({ $0.cacheHitRate }).first {
                                metricChip("缓存", cache)
                            }
                            Spacer(minLength: 0)
                        }

                        // 价格区间 + 模型数
                        HStack(spacing: 6) {
                            Text("\(provider.modelCount) 模型")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            if let input = provider.inputPriceRange {
                                Text("入 " + priceRange(input))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            if let output = provider.outputPriceRange {
                                Text("出 " + priceRange(output))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }

                        if provider.bestPopularityRank != nil || !provider.allWarnings.isEmpty {
                            HStack(spacing: 6) {
                                if let rank = provider.bestPopularityRank {
                                    Text("人气 #\(rank)")
                                        .font(.system(size: 9, weight: .semibold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(Color.secondary.opacity(0.12)))
                                        .foregroundStyle(.secondary)
                                }
                                ForEach(provider.allWarnings.prefix(3), id: \.self) { warning in
                                    warningTag(warning)
                                }
                                Spacer(minLength: 0)
                            }
                        }
                    }
                }
                .buttonStyle(.plain)

                if expanded.contains(provider.id) {
                    VStack(spacing: 6) {
                        ForEach(provider.groups) { group in
                            Button {
                                openedGroup = group
                            } label: {
                                groupRow(group)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 2)
                }
            }
        }
    }

    private func groupRow(_ group: ProviderGroupRow) -> some View {
        let attrs = attributes[group.id]
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Circle()
                    .fill(group.available ? AIHubTheme.iconEmerald : Color.red)
                    .frame(width: 6, height: 6)
                Text(group.displayName)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                if attrs?.isExclusive == true {
                    miniTag("独占", AIHubTheme.iconPurple)
                }
                if let type = attrs?.subscriptionType, type != "standard" {
                    miniTag(type, AIHubTheme.iconSky)
                }
                if attrs?.allowImage == true {
                    miniTag("图像", AIHubTheme.iconAmber)
                }
                Spacer(minLength: 0)
                if let multiplier = group.multiplier {
                    Text(multiplierText(multiplier))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AIHubTheme.accent(for: colorScheme))
                }
            }
            HStack(spacing: 8) {
                if let rate = group.successRate {
                    Text(String(format: "成功 %.0f%%", rate * 100))
                }
                if let tps = group.tps, tps > 0 {
                    Text("TPS " + compactTps(tps))
                }
                if let ttft = group.ttftMs {
                    Text(String(format: "首字 %.1fs", Double(ttft) / 1000))
                }
                if let latency = group.avgLatencyMs {
                    Text(String(format: "延迟 %.1fs", Double(latency) / 1000))
                }
                Text("\(group.models.count) 模型")
                Spacer(minLength: 0)
            }
            .font(.system(size: 9))
            .foregroundStyle(.secondary)
            .lineLimit(1)

        }
        .padding(.vertical, 6)
        .padding(.horizontal, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(AIHubTheme.pageBackground(for: colorScheme).opacity(0.7))
        )
    }

    private func metricChip(_ title: String, _ value: String) -> some View {
        HStack(spacing: 3) {
            Text(title)
                .font(.system(size: 8))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 9, weight: .semibold))
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.secondary.opacity(0.09)))
    }

    private func miniTag(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.system(size: 8, weight: .semibold))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.15)))
            .foregroundStyle(color)
    }

    private func warningTag(_ id: String) -> some View {
        Text(warningLabel(id))
            .font(.system(size: 9, weight: .semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(AIHubTheme.iconRose.opacity(0.14)))
            .foregroundStyle(AIHubTheme.iconRose)
    }

    private func warningLabel(_ id: String) -> String {
        switch id {
        case "tool_errors": return "工具错误"
        case "overloaded": return "过载"
        case "interrupted": return "中断"
        case "connection_failure": return "连接失败"
        case "slow_response": return "慢响应"
        case "cyber": return "风控"
        case "high_error": return "高错误率"
        case "low_cache": return "低缓存"
        case "low_tps": return "低 TPS"
        default: return id
        }
    }

    private func priceRange(_ range: (min: Double, max: Double)) -> String {
        if range.min == range.max {
            return "$" + trim(range.min)
        }
        return "$" + trim(range.min) + "–" + trim(range.max)
    }

    private func trim(_ value: Double) -> String {
        if value >= 10 { return String(format: "%.0f", value) }
        if value >= 1 { return String(format: "%.1f", value) }
        return String(format: "%.2f", value)
    }

    private func compactTps(_ value: Double) -> String {
        if value >= 1_000_000 { return String(format: "%.1fM", value / 1_000_000) }
        if value >= 1_000 { return String(format: "%.1fk", value / 1_000) }
        return String(format: "%.0f", value)
    }

    private func multiplierText(_ value: Double) -> String {
        if value == 0 { return "免费" }
        return "×" + String(format: "%.3g", value)
    }

    // MARK: 数据

    private func reload() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let result = try await ProviderHallAPI.catalogueWithAttributes()
            providers = result.items
            attributes = result.attributes
            loadedAt = Date()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
