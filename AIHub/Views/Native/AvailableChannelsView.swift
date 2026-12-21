import SwiftUI

struct AvailableChannelGroup: Identifiable {
    let id: String
    let name: String
    let isExclusive: Bool
}

struct AvailableChannel: Identifiable {
    let id: String
    let name: String
    let detail: String
    let platform: String
    let groups: [AvailableChannelGroup]
    let models: [String]
}

/// 可用渠道 — 原生渲染 `/available-channels`
/// 数据：`GET /channels/available`（当前部署返回空数组，页面因此显示空状态）。
struct AvailableChannelsView: View {
    @Environment(\.colorScheme) private var colorScheme

    @State private var channels: [AvailableChannel] = []
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                if let errorMessage = errorMessage {
                    DataErrorCard(message: errorMessage) {
                        Task { await reload() }
                    }
                } else if isLoading && channels.isEmpty {
                    ProgressView().padding(.vertical, 40)
                } else if channels.isEmpty {
                    EmptyHint(text: "当前没有可用渠道", detail: "站点接口 /channels/available 返回空列表")
                } else {
                    ForEach(channels) { channel in
                        card(channel)
                    }
                }
            }
            .padding(16)
        }
        .navigationTitle("可用渠道")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { SafariToolbar(section: .availableChannels) }
        .refreshable { await reload() }
        .task {
            if channels.isEmpty { await reload() }
        }
    }

    private func card(_ channel: AvailableChannel) -> some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(channel.name)
                        .font(.subheadline.weight(.semibold))
                    if !channel.platform.isEmpty {
                        StatusChip(text: channel.platform, tone: AIHubTheme.iconBlue)
                    }
                    Spacer()
                    Text("\(channel.groups.count) 分组 · \(channel.models.count) 模型")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if !channel.detail.isEmpty {
                    Text(channel.detail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if !channel.groups.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(channel.groups) { group in
                                Text(group.name + (group.isExclusive ? " · 独享" : ""))
                                    .font(.caption2)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(AIHubTheme.accent(for: colorScheme).opacity(0.12)))
                                    .foregroundStyle(AIHubTheme.accent(for: colorScheme))
                            }
                        }
                    }
                }
                if !channel.models.isEmpty {
                    Text(channel.models.joined(separator: " · "))
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
            }
        }
    }

    private func reload() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let payload = try await APIClient.shared.request("GET", "/channels/available")
            channels = AvailableChannelsView.parse(payload)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private static func parse(_ payload: Any) -> [AvailableChannel] {
        guard let rows = payload as? [[String: Any]] else { return [] }
        return rows.enumerated().compactMap { index, raw in
            let name = ProviderHallParser.str(raw["name"]) ?? ProviderHallParser.str(raw["title"]) ?? "渠道 #\(index + 1)"
            let platform = ProviderHallParser.str(raw["platform"]) ?? ""
            let detail = ProviderHallParser.str(raw["description"]) ?? ""
            let groups = (raw["groups"] as? [[String: Any]] ?? []).enumerated().map { gIndex, g in
                AvailableChannelGroup(id: "\(index)-\(gIndex)",
                                      name: ProviderHallParser.str(g["name"]) ?? "分组 \(gIndex + 1)",
                                      isExclusive: ProviderHallParser.bool(g["is_exclusive"]) ?? false)
            }
            let models = (raw["supported_models"] as? [[String: Any]] ?? []).compactMap {
                ProviderHallParser.str($0["name"])
            }
            return AvailableChannel(id: "\(index)-\(name)",
                                    name: name,
                                    detail: detail,
                                    platform: platform,
                                    groups: groups,
                                    models: models)
        }
    }
}