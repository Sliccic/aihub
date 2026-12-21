import SwiftUI

/// 供应商大厅 — 原生渲染 `/providers`
/// (`GET /api/v2/public/providers`，目录压缩格式由 `ProviderHallParser` 还原).
struct ProviderHallView: View {
    @Environment(\.colorScheme) private var colorScheme

    @State private var providers: [ProviderItem] = []
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?
    @State private var search: String = ""
    @State private var platform: String = ""
    @State private var expanded: Set<String> = []
    @State private var openedGroup: ProviderGroupRow?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                if let errorMessage = errorMessage {
                    DataErrorCard(message: errorMessage) {
                        Task { await reload() }
                    }
                } else if isLoading && providers.isEmpty {
                    ProgressView().padding(.vertical, 40)
                } else if filtered.isEmpty {
                    EmptyHint(text: "没有匹配的供应商", detail: "换个关键词或平台试试")
                } else {
                    ForEach(filtered) { provider in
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
        .toolbar { SafariToolbar(section: .providers) }
        .refreshable { await reload() }
        .task {
            if providers.isEmpty { await reload() }
        }
        .sheet(item: $openedGroup) { group in
            ProviderGroupDetailView(group: group)
        }
        .safeAreaInset(edge: .top) {
            if !platforms.isEmpty { platformBar }
        }
    }

    // MARK: 平台筛选

    private var platforms: [String] {
        Array(Set(providers.map { $0.platform }.filter { !$0.isEmpty })).sorted()
    }

    private var platformBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(title: "全部", value: "")
                ForEach(platforms, id: \.self) { item in
                    chip(title: item, value: item)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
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

    // MARK: 供应商卡片

    private var filtered: [ProviderItem] {
        var result = providers
        if !platform.isEmpty {
            result = result.filter { $0.platform == platform }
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
        return result.sorted {
            if $0.bestMultiplier == $1.bestMultiplier { return $0.name < $1.name }
            return $0.bestMultiplier < $1.bestMultiplier
        }
    }

    private func providerCard(_ provider: ProviderItem) -> some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    if expanded.contains(provider.id) {
                        expanded.remove(provider.id)
                    } else {
                        expanded.insert(provider.id)
                    }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(provider.name)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            HStack(spacing: 6) {
                                if !provider.platform.isEmpty {
                                    Text(provider.platform)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Text("\(provider.groups.count) 个分组")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                if let stars = provider.bestStars, stars > 0 {
                                    HStack(spacing: 2) {
                                        Image(systemName: "star.fill")
                                            .font(.system(size: 8))
                                        Text(String(format: "%.1f", stars))
                                    }
                                    .font(.caption2)
                                    .foregroundStyle(AIHubTheme.iconAmber)
                                }
                            }
                        }
                        Spacer()
                        if provider.bestMultiplier.isFinite {
                            Text(multiplierText(provider.bestMultiplier))
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                .foregroundStyle(AIHubTheme.accent(for: colorScheme))
                        }
                        Image(systemName: expanded.contains(provider.id) ? "chevron.up" : "chevron.down")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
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
        HStack(spacing: 8) {
            Circle()
                .fill(group.available ? AIHubTheme.iconEmerald : Color.red)
                .frame(width: 6, height: 6)
            Text(group.displayName)
                .font(.caption.weight(.medium))
                .lineLimit(1)
            Spacer()
            if let stars = group.stars, stars > 0 {
                Text(String(format: "%.1f★", stars))
                    .font(.caption2)
                    .foregroundStyle(AIHubTheme.iconAmber)
            }
            Text("\(group.models.count) 模型")
                .font(.caption2)
                .foregroundStyle(.secondary)
            if let latency = group.latencyMs {
                Text("\(latency)ms")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if let multiplier = group.multiplier {
                Text(multiplierText(multiplier))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AIHubTheme.accent(for: colorScheme))
            }
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(AIHubTheme.pageBackground(for: colorScheme).opacity(0.7))
        )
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
            providers = try await ProviderHallAPI.catalogue()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}