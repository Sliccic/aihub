import SwiftUI
import Charts

/// 大厅里的单个分组卡片 —— 对齐网页 `monitor-panel`（紧凑密度）：
/// 头部编码/平台/状态/评分 → 倍率·价格·预测倍率 → 平均响应/检测/模型数/人气 →
/// 1h 三环（缓存命中/成功率/TPS）→ 双线曲线（样本实线 + 探测虚线）→
/// 模型 chips → 6×6 检测网格 → 四个动作（使用此分组/测试/收藏/拉黑）。
struct ProviderMonitorCard: View {
    let group: ProviderGroupRow
    let attributes: ProviderGroupAttributes?
    let blacklisted: Bool
    let favorite: Bool
    let series: GroupSeries?
    let testable: Bool
    let preview: ProviderImage?

    let onSelect: () -> Void
    let onUseGroup: () -> Void
    let onTest: () -> Void
    let onOpenGallery: () -> Void
    let onToggleFavorite: () -> Void
    let onToggleBlock: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 8) {
                header
                if let detail = group.detail, !detail.isEmpty, detail != group.displayName {
                    Text(detail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                priceRow
                statusRow
                ringRow
                chart
                modelChips
                if group.gridCellCount > 0 || preview != nil { mediaRow }
                actionRow
            }
        }
    }

    // MARK: 头部

    private var header: some View {
        Button(action: onSelect) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(group.displayName)
                    .font(.subheadline.weight(.bold))
                    .lineLimit(1)
                if !group.platform.isEmpty {
                    tinyTag(group.platform.uppercased(), AIHubTheme.iconSky)
                }
                tinyTag(group.available ? "可用" : "不可用",
                        group.available ? AIHubTheme.iconEmerald : AIHubTheme.iconRose)
                if attributes?.isExclusive == true {
                    tinyTag("独占", AIHubTheme.iconPurple)
                }
                if group.fallbackEnabled {
                    tinyTag("故障转移", AIHubTheme.iconIndigo)
                }
                if group.longContextEnabled {
                    tinyTag("2×", AIHubTheme.iconAmber)
                }
                if blacklisted {
                    tinyTag("已拉黑", .secondary)
                }
                Spacer(minLength: 4)
                HStack(spacing: 3) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(AIHubTheme.iconAmber)
                    Text(group.stars.map { String(format: "%.2f", $0) } ?? "—")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                    Text("(\(group.reviewCount))")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: 倍率 / 价格 / 预测倍率

    private var priceRow: some View {
        HStack(spacing: 0) {
            figure(title: "倍率",
                   value: group.multiplier.map { "×" + String(format: "%.3g", $0) } ?? "—",
                   tint: AIHubTheme.accent(for: colorScheme))
            divider
            figure(title: "价格 / M", value: priceText, tint: .primary)
            divider
            figure(title: "预测倍率",
                   value: group.effectiveMultiplierReady
                        ? (group.effectiveMultiplier.map { "×" + String(format: "%.3g", $0) } ?? "—")
                        : "样本不足",
                   tint: group.effectiveMultiplierReady ? .primary : .secondary)
            Spacer(minLength: 0)
        }
    }

    private var priceText: String {
        guard let low = group.models.compactMap({ $0.inputPerMillion }).min() else { return "—" }
        let span = group.models.compactMap { $0.inputPerMillion }
        let high = span.max() ?? low
        if high > low { return "$" + formatPrice(low) + "~" + formatPrice(high) }
        return "$" + formatPrice(low)
    }

    private var divider: some View {
        Rectangle()
            .fill(AIHubTheme.separator(for: colorScheme))
            .frame(width: 0.6, height: 24)
            .opacity(0.6)
            .padding(.horizontal, 8)
    }

    private func figure(title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(tint)
                .lineLimit(1)
            Text(title)
                .font(.system(size: 8))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: 平均响应 / 检测 / 模型数 / 人气

    private var statusRow: some View {
        HStack(spacing: 8) {
            if let latency = group.avgLatencyMs ?? group.latencyMs {
                HStack(spacing: 3) {
                    Text(compactMs(Double(latency)))
                        .font(.system(size: 10, weight: .semibold))
                    Text(speedLabel(latency))
                        .font(.system(size: 8, weight: .bold))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(speedTone(latency).opacity(0.15)))
                        .foregroundStyle(speedTone(latency))
                }
            }
            Text("·").foregroundStyle(.secondary)
            Text((group.detectionState ?? "").contains("completed") ? "检测通过" : "检测未完成")
                .font(.system(size: 9))
                .foregroundStyle((group.detectionState ?? "").contains("completed")
                                 ? AIHubTheme.iconEmerald : .secondary)
            Text("·").foregroundStyle(.secondary)
            Text("\(group.models.count) 模型")
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
            if let rank = group.popularityRank {
                Text("·").foregroundStyle(.secondary)
                Text("人气 #\(rank)")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Text(group.monitorStateText)
                .font(.system(size: 8))
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
    }

    // MARK: 三环

    private var ringRow: some View {
        HStack(spacing: 14) {
            MiniRing(title: "缓存命中",
                     progress: cacheRate,
                     text: cacheRate.map { String(format: "%.0f%%", $0 * 100) } ?? "—",
                     tint: AIHubTheme.iconPurple)
            MiniRing(title: "成功率",
                     progress: group.successRate,
                     text: group.successRate.map { String(format: "%.1f%%", $0 * 100) } ?? "—",
                     tint: AIHubTheme.iconEmerald)
            MiniRing(title: "TPS",
                     progress: tpsProgress,
                     text: group.tps.map { compactTps($0) } ?? "—",
                     tint: AIHubTheme.iconSky)
            Spacer(minLength: 0)
        }
    }

    private var cacheRate: Double? {
        guard let raw = group.cacheHitRate else { return nil }
        guard let value = Double(raw.replacingOccurrences(of: "%", with: "")) else { return nil }
        return min(1, max(0, value / 100))
    }

    private var tpsProgress: Double? {
        guard let tps = group.tps, tps > 0 else { return nil }
        return min(1, tps / 300)
    }

    // MARK: 曲线

    private var chart: some View {
        Group {
            if let series = series, !(series.samples.isEmpty && series.probes.isEmpty) {
                Chart {
                    ForEach(Array(series.samples.enumerated()), id: \.offset) { _, point in
                        LineMark(x: .value("时间", point.at),
                                 y: .value("耗时", point.ms),
                                 series: .value("系列", "样本"))
                            .foregroundStyle(AIHubTheme.iconEmerald)
                            .interpolationMethod(.catmullRom)
                    }
                    ForEach(Array(series.probes.enumerated()), id: \.offset) { _, point in
                        LineMark(x: .value("时间", point.at),
                                 y: .value("耗时", point.ms),
                                 series: .value("系列", "探测"))
                            .foregroundStyle(Color.secondary)
                            .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [3, 2]))
                            .interpolationMethod(.catmullRom)
                    }
                }
                .frame(height: 64)
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "waveform.path")
                        .font(.system(size: 10))
                    Text("这段时间没有样本")
                        .font(.system(size: 9))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.secondary)
                .frame(height: 64)
            }
        }
    }

    // MARK: 模型 chips

    private var modelChips: some View {
        HStack(spacing: 5) {
            ForEach(group.models.prefix(4)) { model in
                HStack(spacing: 3) {
                    Circle()
                        .fill(model.health == "healthy" || model.health == nil
                              ? AIHubTheme.iconEmerald
                              : Color.secondary.opacity(0.4))
                        .frame(width: 4, height: 4)
                    Text(model.alias ?? model.model)
                        .font(.system(size: 9, weight: .medium))
                        .lineLimit(1)
                }
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(AIHubTheme.pageBackground(for: colorScheme).opacity(0.8)))
            }
            if group.models.count > 4 {
                Text("+\(group.models.count - 4)")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
            if group.models.isEmpty {
                Text("未公开模型清单")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: 检测图（缩略图 + 6×6 网格 + 张数）

    private var mediaRow: some View {
        Button(action: onOpenGallery) {
            HStack(spacing: 9) {
                AuthImage(path: preview?.previewPath, cornerRadius: 7)
                    .frame(width: 46, height: 46)
                    .overlay(alignment: .topLeading) {
                        if let preview {
                            Circle()
                                .fill(preview.passed ? AIHubTheme.iconEmerald : AIHubTheme.iconRose)
                                .frame(width: 7, height: 7)
                                .padding(4)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 7, weight: .bold))
                            .padding(3)
                            .background(Circle().fill(.ultraThinMaterial))
                            .padding(3)
                    }

                if group.gridCellCount > 0 {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(7), spacing: 1.5), count: 12), spacing: 1.5) {
                        ForEach(Array(gridChars.enumerated()), id: \.offset) { _, cell in
                            RoundedRectangle(cornerRadius: 1)
                                .fill(gridColor(cell))
                                .frame(width: 7, height: 7)
                        }
                    }
                    .frame(width: 100, alignment: .leading)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("检测图 \(group.gridCellCount) 张")
                        .font(.system(size: 9, weight: .medium))
                    Text("网格通过率 " + (group.gridPassedRatio.map { String(format: "%.0f%%", $0 * 100) } ?? "—"))
                        .font(.system(size: 8))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
    }

    private var gridChars: [Character] { Array(group.combinedGrid ?? "") }

    private func gridColor(_ cell: Character) -> Color {
        switch cell {
        case "y", "g": return AIHubTheme.iconEmerald
        case "r": return AIHubTheme.iconRose
        case "o": return AIHubTheme.iconAmber
        default: return Color.secondary.opacity(0.22)
        }
    }

    // MARK: 动作

    private var actionRow: some View {
        HStack(spacing: 8) {
            Button(action: onUseGroup) {
                Text("使用此分组")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(AIHubTheme.accent(for: colorScheme)))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)

            Button(action: onTest) {
                HStack(spacing: 4) {
                    Image(systemName: "play.circle")
                    Text("测试")
                }
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.secondary.opacity(0.12)))
            }
            .buttonStyle(.plain)
            .disabled(!testable)
            .opacity(testable ? 1 : 0.45)

            Button(action: onToggleFavorite) {
                Image(systemName: favorite ? "star.fill" : "star")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(favorite ? AIHubTheme.iconAmber : .secondary)
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.secondary.opacity(0.12)))
            }
            .buttonStyle(.plain)

            Button(action: onToggleBlock) {
                Image(systemName: blacklisted ? "nosign" : "hand.raised")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(blacklisted ? AIHubTheme.iconRose : .secondary)
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.secondary.opacity(0.12)))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: 工具

    private func tinyTag(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.system(size: 8, weight: .semibold))
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(Capsule().fill(color.opacity(0.15)))
            .foregroundStyle(color)
    }

    private func speedLabel(_ ms: Int) -> String {
        switch ms {
        case ..<4000: return "极快"
        case ..<9000: return "快"
        case ..<20000: return "一般"
        default: return "慢"
        }
    }

    private func speedTone(_ ms: Int) -> Color {
        switch ms {
        case ..<4000: return AIHubTheme.iconEmerald
        case ..<9000: return AIHubTheme.iconSky
        case ..<20000: return AIHubTheme.iconAmber
        default: return AIHubTheme.iconRose
        }
    }

    private func compactMs(_ value: Double) -> String {
        if value >= 1000 { return String(format: "%.1fs", value / 1000) }
        return String(format: "%.0fms", value)
    }

    private func compactTps(_ value: Double) -> String {
        if value >= 1_000_000 { return String(format: "%.1fM", value / 1_000_000) }
        if value >= 1_000 { return String(format: "%.1fk", value / 1_000) }
        return String(format: "%.1f", value)
    }

    private func formatPrice(_ value: Double) -> String {
        if value >= 10 { return String(format: "%.0f", value) }
        if value >= 1 { return String(format: "%.2f", value) }
        return String(format: "%.3g", value)
    }
}

/// 卡片上的小环。
private struct MiniRing: View {
    let title: String
    let progress: Double?
    let text: String
    let tint: Color

    var body: some View {
        HStack(spacing: 5) {
            ZStack {
                Circle().stroke(tint.opacity(0.16), lineWidth: 3.5)
                Circle()
                    .trim(from: 0, to: progress ?? 0)
                    .stroke(tint, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 0) {
                Text(text)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                Text(title)
                    .font(.system(size: 8))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

extension ProviderGroupRow {
    /// 头部右侧的监测状态文案（网页 monitoring / stopped）。
    var monitorStateText: String {
        if probeState == "enabled" || probeState == nil { return "监测中" }
        return "监测已停止"
    }
}
