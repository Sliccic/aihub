import SwiftUI

struct UsageStatsView: View {
    @EnvironmentObject private var store: ChatStore
    @State private var showOnlyErrors: Bool = false

    private var filteredLogs: [UsageLogEntry] {
        if showOnlyErrors {
            return store.usageLogs.filter { !$0.succeeded }
        }
        return store.usageLogs
    }

    private var totalRequests: Int { store.usageLogs.count }

    private var successRateText: String {
        guard totalRequests > 0 else { return "—" }
        let ok = store.usageLogs.filter(\.succeeded).count
        let pct = Int(Double(ok) / Double(totalRequests) * 100.0)
        return "\(pct)%"
    }

    private var averageLatencyText: String {
        guard totalRequests > 0 else { return "—" }
        let avg = store.usageLogs.reduce(0) { $0 + $1.latencyMs } / totalRequests
        return "\(avg) ms"
    }

    private var totalEstimatedTokens: Int {
        store.usageLogs.reduce(0) { $0 + $1.estimatedTokens }
    }

    private var modelDistribution: [(model: String, count: Int)] {
        var counts: [String: Int] = [:]
        for entry in store.usageLogs {
            counts[entry.model, default: 0] += 1
        }
        return counts
            .map { (model: $0.key, count: $0.value) }
            .sorted { $0.count > $1.count }
            .prefix(6)
            .map { $0 }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("本机调用概览") {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        statTile(title: "总请求数", value: "\(totalRequests)", icon: "arrow.up.arrow.down", tint: Color(red: 0.01, green: 0.43, blue: 0.72))
                        statTile(title: "成功率", value: successRateText, icon: "checkmark.seal.fill", tint: .green)
                        statTile(title: "平均耗时", value: averageLatencyText, icon: "gauge.medium", tint: .orange)
                        statTile(title: "估算 Token", value: formatCompact(totalEstimatedTokens), icon: "text.word.spacing", tint: .purple)
                    }
                    .padding(.vertical, 4)
                }

                if !modelDistribution.isEmpty {
                    Section("模型调用分布") {
                        let maxCount = max(1, modelDistribution.first?.count ?? 1)
                        ForEach(modelDistribution, id: \.model) { item in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(item.model)
                                        .font(.caption.weight(.medium))
                                        .lineLimit(1)
                                    Spacer()
                                    Text("\(item.count) 次")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule()
                                            .fill(Color(.tertiarySystemFill))
                                            .frame(height: 6)
                                        Capsule()
                                            .fill(Color(red: 0.01, green: 0.43, blue: 0.72))
                                            .frame(width: geo.size.width * CGFloat(item.count) / CGFloat(maxCount), height: 6)
                                    }
                                }
                                .frame(height: 6)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                Section {
                    Picker("筛选", selection: $showOnlyErrors) {
                        Text("全部记录 (\(store.usageLogs.count))").tag(false)
                        Text("仅看失败").tag(true)
                    }
                    .pickerStyle(.segmented)
                }

                Section("调用明细（官方账单明细请在「控制台 → 使用记录」查看）") {
                    if filteredLogs.isEmpty {
                        Text("暂无调用记录。在「对话」页发送消息后会自动记录耗时与估算用量。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(filteredLogs) { log in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(log.model)
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                    Spacer()
                                    Text(log.succeeded ? "HTTP \(log.statusCode)" : "失败 \(log.statusCode > 0 ? "\(log.statusCode)" : "")")
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background((log.succeeded ? Color.green : Color.red).opacity(0.14))
                                        .foregroundStyle(log.succeeded ? .green : .red)
                                        .clipShape(Capsule())
                                }

                                HStack(spacing: 12) {
                                    Text(log.timestamp.formatted(date: .omitted, time: .shortened))
                                    Text("\(log.latencyMs) ms")
                                    Text("入 \(log.promptChars) / 出 \(log.completionChars) 字")
                                }
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)

                                if let err = log.errorMessage, !err.isEmpty {
                                    Text(err)
                                        .font(.caption2)
                                        .foregroundStyle(.red)
                                        .lineLimit(2)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .navigationTitle("统计与日志")
            .toolbar {
                if !store.usageLogs.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("清空", role: .destructive) {
                            store.clearUsageLogs()
                        }
                    }
                }
            }
        }
    }

    private func statTile(title: String, value: String, icon: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: icon)
                    .foregroundStyle(tint)
                Spacer()
            }
            Text(value)
                .font(.title3.weight(.bold).monospacedDigit())
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.tertiarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func formatCompact(_ num: Int) -> String {
        if num >= 10000 {
            return String(format: "%.1fW", Double(num) / 10000.0)
        }
        if num >= 1000 {
            return String(format: "%.1fK", Double(num) / 1000.0)
        }
        return "\(num)"
    }
}
