import SwiftUI

/// 供应商大厅 — native rendering of `/providers`
/// (`GET /api/v2/public/providers`，目录压缩格式由 `ProviderHallParser` 还原).
struct ProviderHallView: View {
    @Environment(\.colorScheme) private var colorScheme

    @State private var providers: [ProviderItem] = []
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?
    @State private var search: String = ""
    @State private var platform: String = ""
    @State private var expanded: Set<String> = []
    @State private var openedGroup: ProviderGroup?

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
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
        .searchable(text: $search, prompt: "搜索供应商 / 分组 / 模型")
        .navigationTitle("供应商大厅")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            SafariToolbar(section: .providers)
        }
        .refreshable { await reload() }
        .task {
            if providers.isEmpty { await reload() }
        }
        .sheet(item: $openedGroup) { group in
            ProviderGroupSheet(group: group)
        }
        .safeAreaInset(edge: .top) {
            if !platforms.isEmpty {
                platformBar
            }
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
                        group.name.lowercased().contains(keyword)
                            || group.models.contains { $0.lowercased().contains(keyword) }
                    }
            }
        }
        return result.sorted { $0.bestMultiplier < $1.bestMultiplier }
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
                                .lineLimit(1)
                            HStack(spacing: 6) {
                                if !provider.platform.isEmpty {
                                    Text(provider.platform)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Text("\(provider.groups.count) 个分组")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                if let status = provider.status, !status.isEmpty {
                                    Text(StatusTone.label(status))
                                        .font(.caption2)
                                        .foregroundStyle(StatusTone.color(status))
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

                IfExpanded(isExpanded: expanded.contains(provider.id)) {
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

    private func groupRow(_ group: ProviderGroup) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(group.available == false ? Color.red : AIHubTheme.iconEmerald)
                .frame(width: 6, height: 6)
            Text(group.name)
                .font(.caption.weight(.medium))
                .lineLimit(1)
            Spacer()
            if let latency = group.latencyMs {
                Text("\(latency)ms")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text("\(group.models.count) 模型")
                .font(.caption2)
                .foregroundStyle(.secondary)
            if let multiplier = group.displayMultiplier {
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
        let formatted = String(format: "%.2f", value)
        return "×" + formatted
    }

    // MARK: 数据

    private func reload() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let payload = try await APIClient.shared.request(
                "GET", "/public/providers",
                query: [URLQueryItem(name: "view", value: "catalogue"),
                        URLQueryItem(name: "include_media", value: "false")],
                base: APIClient.apiV2Prefix)
            let parsed = ProviderHallParser.parse(payload)
            providers = parsed
            if parsed.isEmpty {
                errorMessage = nil
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// 只在展开时构造子视图，避免长列表里几十个分组的无谓渲染。
private struct IfExpanded<Content: View>: View {
    let isExpanded: Bool
    @ViewBuilder let content: Content

    init(isExpanded: Bool, @ViewBuilder content: () -> Content) {
        self.isExpanded = isExpanded
        self.content = content()
    }

    var body: some View {
        if isExpanded { content }
    }
}

/// 分组详情：模型清单 + 倍率/延迟/价格。
private struct ProviderGroupSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    let group: ProviderGroup

    private let columns = [GridItem(.adaptive(minimum: 110), spacing: 6)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    NativeCard {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(group.providerName)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(group.name)
                                .font(.title3.weight(.bold))
                            HStack(spacing: 12) {
                                if let multiplier = group.displayMultiplier {
                                    Text("倍率 ×\(String(format: "%.4g", multiplier))")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(AIHubTheme.accent(for: colorScheme))
                                }
                                if let price = group.price, price > 0 {
                                    Text("单价 \(Money.usd(price))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                if let latency = group.latencyMs {
                                    Text("\(latency) ms")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            if group.available == false {
                                Text("当前不可用")
                                    .font(.caption)
                                    .foregroundStyle(.red)
                            }
                        }
                    }

                    if group.models.isEmpty {
                        EmptyHint(text: "该分组未公开模型清单")
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("可用模型 · \(group.models.count)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
                                ForEach(group.models, id: \.self) { model in
                                    Text(model)
                                        .font(.caption2.monospaced())
                                        .lineLimit(1)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 5)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .fill(AIHubTheme.cardBackground(for: colorScheme))
                                        )
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .navigationTitle("分组详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}