import SwiftUI

/// 渠道状态 — native rendering of `/monitor` (`GET /channel-monitors`).
struct ChannelStatusView: View {
    @Environment(\.colorScheme) private var colorScheme

    @State private var items: [ChannelMonitorItem] = []
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                if let errorMessage = errorMessage {
                    DataErrorCard(message: errorMessage) {
                        Task { await reload() }
                    }
                } else if isLoading && items.isEmpty {
                    ProgressView().padding(.vertical, 40)
                } else if items.isEmpty {
                    EmptyHint(text: "暂无监控项", detail: "站点未开启渠道监控，或当前分组没有可监控渠道")
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(items) { item in
                            row(item)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .navigationTitle("渠道状态")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { SafariToolbar(section: .channelStatus) }
        .refreshable { await reload() }
        .task {
            if items.isEmpty { await reload() }
        }
    }

    private func row(_ item: ChannelMonitorItem) -> some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline) {
                    Circle()
                        .fill(StatusTone.color(item.primaryStatus ?? ""))
                        .frame(width: 8, height: 8)
                    Text(item.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Spacer()
                    if let availability = item.availability7d {
                        Text(String(format: "%.1f%%", availability))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(availability >= 99 ? AIHubTheme.iconEmerald : AIHubTheme.iconAmber)
                    }
                }

                if let model = item.primaryModel, !model.isEmpty {
                    Text(model)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                HStack(spacing: 10) {
                    if let provider = item.provider, !provider.isEmpty { Text(provider) }
                    if let group = item.groupName, !group.isEmpty { Text("分组 \(group)") }
                    if let latency = item.primaryLatencyMs { Text("\(latency) ms") }
                    Text(StatusTone.label(item.primaryStatus ?? "unknown"))
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
    }

    private func reload() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let payload = try await APIClient.shared.request("GET", "/channel-monitors")
            if let plain = try? APIClient.decode([ChannelMonitorItem].self, from: payload) {
                items = plain
            } else if let paged = try? APIClient.decode(Page<ChannelMonitorItem>.self, from: payload) {
                items = paged.items
            } else {
                items = []
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}