import SwiftUI
import Charts

/// 分组监控详情 —— 对齐网页那张「模型分组服务监控」卡片：
/// 评分/简介/倍率/价格/预测倍率、支持模型与状态、平均响应、检测结果、
/// 1h 三个环形指标（缓存命中 / 成功率 / TPS）、双线时序（样本实线 + 探测虚线）、
/// 检测网格预览、图片墙、倍率历史、评价，底部 使用此分组 / 测试 / 收藏 / 隐藏。
struct ProviderGroupDetailView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: SessionStore

    let group: ProviderGroupRow

    @State private var series: GroupSeries?
    @State private var seriesRange: String = "24h"
    @State private var history: [MultiplierPoint]?
    @State private var images: [HallImageItem]?
    @State private var reviews: [HallReviewItem] = []
    @State private var reviewTotal: Int = 0
    @State private var myReview: (stars: Double, comment: String, revision: Int?)?
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?
    @State private var previewImage: HallImageItem?
    @State private var showComposer: Bool = false
    @State private var showLoginCover: Bool = false
    @State private var showCreateKey: Bool = false
    @State private var createdKey: APIKeyItem?
    @State private var isFavorite: Bool = false
    @State private var isHidden: Bool = false
    @State private var probeNote: String?
    @State private var isTesting: Bool = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    headerCard
                    ringCard
                    chartCard
                    modelsCard
                    gridCard
                    if let images = images, !images.isEmpty { imagesCard(images) }
                    multiplierCard
                    reviewsCard
                    if let errorMessage = errorMessage {
                        DataErrorCard(message: errorMessage) {
                            Task { await loadAll(force: true) }
                        }
                    }
                }
                .padding(16)
                .padding(.bottom, 8)
            }
            .navigationTitle(group.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) { actionBar }
            .task {
                isFavorite = ProviderFavorites.isFavorite(group.id)
                isHidden = ProviderFavorites.isHidden(group.id)
                await loadAll()
            }
            .onChange(of: seriesRange) { _ in Task { await loadSeries() } }
            .fullScreenCover(item: $previewImage) { image in
                ImagePreviewSheet(image: image)
            }
            .sheet(isPresented: $showComposer) {
                ReviewComposerSheet(group: group, existing: myReview) {
                    Task {
                        await loadReviews(force: true)
                        myReview = await ProviderHallAPI.myReview(groupID: group.id)
                    }
                }
            }
            .sheet(isPresented: $showCreateKey) {
                CreateKeyForGroupSheet(group: group) { key in
                    createdKey = key
                }
            }
            .sheet(item: $createdKey) { key in
                CreatedKeyCard(key: key)
            }
            .fullScreenCover(isPresented: $showLoginCover) {
                LoginWebCover(isPresented: $showLoginCover)
            }
        }
    }

    // MARK: 头部

    private var headerCard: some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(group.displayName)
                        .font(.title3.weight(.bold))
                    if !group.platform.isEmpty {
                        StatusChip(text: group.platform, tone: AIHubTheme.iconBlue)
                    }
                    if group.available {
                        StatusChip(text: "可用", tone: AIHubTheme.iconEmerald)
                    } else {
                        StatusChip(text: "不可用", tone: AIHubTheme.iconRose)
                    }
                    Spacer()
                    Text("#\(group.id)")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                }

                if let detail = group.detail, !detail.isEmpty, detail != group.displayName {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }

                // 评分 / 倍率 / 价格 / 预测倍率
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(AIHubTheme.iconAmber)
                            Text(group.stars.map { String(format: "%.2f", $0) } ?? "—")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                            Text("/5")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Text(group.reviewCount > 0 ? "\(group.reviewCount) 条评论" : "暂无评论")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }

                    dividerLine

                    VStack(alignment: .leading, spacing: 2) {
                        Text(group.multiplier.map { "×" + String(format: "%.3g", $0) } ?? "—")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(AIHubTheme.accent(for: colorScheme))
                        Text("倍率")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }

                    dividerLine

                    VStack(alignment: .leading, spacing: 2) {
                        Text(priceLine)
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                        Text("价格 / M（输入）")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }

                    dividerLine

                    VStack(alignment: .leading, spacing: 2) {
                        Text(predictedLine)
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(group.effectiveMultiplierReady
                                             ? AIHubTheme.accent(for: colorScheme)
                                             : Color.secondary)
                        Text("预测倍率")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }

                // 平均响应 / 检测结果
                HStack(spacing: 8) {
                    if let latency = group.avgLatencyMs ?? group.latencyMs {
                        HStack(spacing: 5) {
                            Text(String(format: "%.0f ms", Double(latency)))
                                .font(.caption.weight(.semibold))
                            Text(speedLabel(latency))
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(speedTone(latency).opacity(0.15)))
                                .foregroundStyle(speedTone(latency))
                        }
                        Text("平均响应")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    detectionChip
                }

                if let note = probeNote {
                    Text(note)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var dividerLine: some View {
        Rectangle()
            .fill(AIHubTheme.separator(for: colorScheme))
            .frame(width: 0.7, height: 26)
            .opacity(0.7)
    }

    private var priceLine: String {
        let inputs = group.models.compactMap { $0.inputPerMillion }
        guard let low = inputs.min() else { return "—" }
        return "$" + formatPrice(low) + (inputs.max() == low ? "" : "+")
    }

    private var predictedLine: String {
        if group.effectiveMultiplierReady, let value = group.effectiveMultiplier {
            return "×" + String(format: "%.3g", value)
        }
        return "样本不足"
    }

    private var detectionChip: some View {
        let passed = (group.detectionState ?? "").contains("completed")
        return HStack(spacing: 5) {
            Text(passed ? "检测通过" : "检测未完成")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(passed ? AIHubTheme.iconEmerald : .secondary)
            if let resultID = group.detectionResultID {
                Text("编号 \(resultID)")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            } else if let attempt = group.detectionAttempt, attempt > 0 {
                Text("第 \(attempt) 次")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
        }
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

    // MARK: 1h 环形指标

    private var ringCard: some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("1 小时统计")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if let sla = group.sla {
                        Text(String(format: "SLA %.1f%%", sla * 100))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 12) {
                    RingGauge(title: "缓存命中率",
                              progress: cacheRate,
                              center: cacheRateText,
                              tint: AIHubTheme.iconPurple)
                    RingGauge(title: "成功率",
                              progress: group.successRate,
                              center: group.successRate.map { String(format: "%.1f%%", $0 * 100) } ?? "—",
                              tint: AIHubTheme.iconEmerald)
                    RingGauge(title: "TPS",
                              progress: tpsProgress,
                              center: group.tps.map { String(format: "%.0f", $0) } ?? "—",
                              tint: AIHubTheme.iconSky)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var cacheRate: Double? {
        guard let raw = group.cacheHitRate else { return nil }
        let cleaned = raw.replacingOccurrences(of: "%", with: "")
        guard let value = Double(cleaned) else { return nil }
        return min(1, max(0, value / 100))
    }

    private var cacheRateText: String {
        guard let rate = cacheRate else { return "—" }
        return String(format: "%.1f%%", rate * 100)
    }

    private var tpsProgress: Double? {
        guard let tps = group.tps, tps > 0 else { return nil }
        return min(1, tps / 300)
    }

    // MARK: 时序曲线

    private var chartCard: some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text("响应耗时")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("范围", selection: $seriesRange) {
                        Text("1h").tag("1h")
                        Text("6h").tag("6h")
                        Text("24h").tag("24h")
                        Text("7d").tag("7d")
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 170)
                }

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
                                .lineStyle(StrokeStyle(lineWidth: 1.4, dash: [4, 3]))
                                .interpolationMethod(.catmullRom)
                        }
                    }
                    .frame(height: 190)
                    .chartYAxis {
                        AxisMarks(position: .leading) { value in
                            AxisGridLine()
                            AxisValueLabel {
                                if let ms = value.as(Double.self) {
                                    Text(compactMs(ms))
                                }
                            }
                        }
                    }
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: 4)) { value in
                            AxisGridLine()
                            AxisValueLabel(format: .dateTime.hour().minute())
                        }
                    }

                    HStack(spacing: 14) {
                        legendItem(color: AIHubTheme.iconEmerald, dashed: false, text: "全部样本平均耗时")
                        legendItem(color: .secondary, dashed: true, text: "文字探测耗时")
                        Spacer()
                    }
                    .font(.system(size: 9))

                    if let generated = series.generatedAt {
                        Text("数据更新 \(DateParser.short(generated))" +
                             (series.probeModel.map { " · 探针模型 \($0)" } ?? ""))
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }
                } else if isLoading {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, 40)
                } else {
                    EmptyHint(text: "这段时间没有样本",
                              detail: "站点按 \(seriesRange) 窗口聚合，没有请求就没有曲线")
                }
            }
        }
    }

    private func legendItem(color: Color, dashed: Bool, text: String) -> some View {
        HStack(spacing: 4) {
            Capsule()
                .fill(color)
                .frame(width: 14, height: dashed ? 1.5 : 2.5)
                .opacity(dashed ? 0.8 : 1)
            Text(text).foregroundStyle(.secondary)
        }
    }

    private func compactMs(_ value: Double) -> String {
        if value >= 1000 { return String(format: "%.1fs", value / 1000) }
        return String(format: "%.0fms", value)
    }

    // MARK: 支持模型

    private var modelsCard: some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text("支持模型")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(group.models.count) 个")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    if group.longContextEnabled {
                        Text("长上下文计价")
                            .font(.system(size: 9))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(AIHubTheme.iconIndigo.opacity(0.14)))
                            .foregroundStyle(AIHubTheme.iconIndigo)
                    }
                }

                if group.models.isEmpty {
                    Text("该分组未公开模型清单")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
                        ForEach(group.models) { model in
                            modelCell(model)
                        }
                    }
                }
            }
        }
    }

    private func modelCell(_ model: GroupModelRow) -> some View {
        let healthy = model.health == "healthy" || model.health == nil
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Circle()
                    .fill(healthy ? AIHubTheme.iconEmerald : Color.secondary.opacity(0.45))
                    .frame(width: 5, height: 5)
                Text(model.alias ?? model.model)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                if model.isImage {
                    Image(systemName: "photo")
                        .font(.system(size: 8))
                        .foregroundStyle(AIHubTheme.iconPurple)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 6) {
                if let input = model.inputPerMillion {
                    Text("入 $" + formatPrice(input))
                }
                if let output = model.outputPerMillion {
                    Text("出 $" + formatPrice(output))
                }
            }
            .font(.system(size: 9))
            .foregroundStyle(.secondary)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(AIHubTheme.pageBackground(for: colorScheme).opacity(0.65))
        )
    }

    // MARK: 检测网格

    @ViewBuilder
    private var gridCard: some View {
        if let grid = group.combinedGrid, !grid.isEmpty {
            NativeCard {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("检测网格")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(grid.count) 格")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    let cells = Array(grid)
                    let columns = 12
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: columns), spacing: 3) {
                        ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(gridColor(cell))
                                .frame(height: 12)
                        }
                    }
                    HStack(spacing: 12) {
                        gridLegend(color: AIHubTheme.iconEmerald, text: "通过")
                        gridLegend(color: AIHubTheme.iconRose, text: "失败")
                        gridLegend(color: AIHubTheme.iconAmber, text: "异常")
                        gridLegend(color: Color.secondary.opacity(0.3), text: "无样本")
                        Spacer()
                    }
                    .font(.system(size: 9))
                }
            }
        }
    }

    private func gridColor(_ cell: Character) -> Color {
        switch cell {
        case "y", "g": return AIHubTheme.iconEmerald
        case "r": return AIHubTheme.iconRose
        case "o": return AIHubTheme.iconAmber
        default: return Color.secondary.opacity(0.25)
        }
    }

    private func gridLegend(color: Color, text: String) -> some View {
        HStack(spacing: 3) {
            RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 7, height: 7)
            Text(text).foregroundStyle(.secondary)
        }
    }

    // MARK: 图片墙

    private func imagesCard(_ items: [HallImageItem]) -> some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("检测图片")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(items.count) 张")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(items) { image in
                            Button {
                                previewImage = image
                            } label: {
                                AsyncImage(url: image.previewURL ?? image.fullURL) { phase in
                                    switch phase {
                                    case .success(let img):
                                        img.resizable().scaledToFill()
                                    case .failure:
                                        Color.secondary.opacity(0.15)
                                    default:
                                        ProgressView()
                                    }
                                }
                                .frame(width: 108, height: 108)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(alignment: .bottomTrailing) {
                                    if image.verified {
                                        Image(systemName: "checkmark.seal.fill")
                                            .font(.system(size: 10))
                                            .foregroundStyle(AIHubTheme.iconEmerald)
                                            .padding(4)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    // MARK: 倍率历史

    @ViewBuilder
    private var multiplierCard: some View {
        if let history = history, history.count > 1 {
            NativeCard {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("倍率变更")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(history.count) 次")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Chart(history) { point in
                        LineMark(x: .value("时间", point.at), y: .value("倍率", point.rate))
                            .interpolationMethod(.stepEnd)
                            .foregroundStyle(AIHubTheme.accent(for: colorScheme))
                    }
                    .frame(height: 120)
                    .chartYAxis { AxisMarks(position: .leading) }
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: 3)) {
                            AxisValueLabel(format: .dateTime.month().day().hour())
                        }
                    }
                }
            }
        }
    }

    // MARK: 评价

    private var reviewsCard: some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(reviewTotal > 0 ? "共 \(reviewTotal) 条评价" : "暂无评价")
                            .font(.caption.weight(.semibold))
                        if let my = myReview {
                            Text("我的评价：\(String(format: "%.1f", my.stars)) 星")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button(myReview == nil ? "写评价" : "修改评价") {
                        if session.isSignedIn {
                            showComposer = true
                        } else {
                            showLoginCover = true
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.bordered)
                    .tint(AIHubTheme.accent(for: colorScheme))
                }

                if !group.ratingBands.isEmpty {
                    ratingBandsView
                }

                if reviews.isEmpty {
                    Text("还没有人评价这条分组")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(reviews.prefix(5)) { review in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(review.authorLabel)
                                    .font(.caption.weight(.semibold))
                                Spacer()
                                starsRow(review.stars)
                            }
                            if review.removed {
                                Text("该评价已被移除")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            } else if !review.comment.isEmpty {
                                Text(review.comment)
                                    .font(.caption)
                                    .lineLimit(4)
                            }
                            HStack(spacing: 8) {
                                Text(review.date)
                                if review.floor > 0 { Text("#\(review.floor)") }
                            }
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                            if let reply = review.reply, !reply.isEmpty {
                                HStack(alignment: .top, spacing: 6) {
                                    Rectangle()
                                        .fill(AIHubTheme.accent(for: colorScheme).opacity(0.4))
                                        .frame(width: 2)
                                    Text(reply)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.leading, 2)
                            }
                        }
                        if review.id != reviews.prefix(5).last?.id { Divider().opacity(0.35) }
                    }
                }
            }
        }
    }

    private var ratingBandsView: some View {
        let bands = group.ratingBands
        let total = max(1, bands.reduce(0, +))
        return VStack(spacing: 3) {
            ForEach(Array(bands.enumerated().reversed()), id: \.offset) { index, votes in
                HStack(spacing: 6) {
                    Text("\(index + 1)★")
                        .font(.system(size: 8))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, alignment: .leading)
                    GeometryReader { geometry in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(AIHubTheme.iconAmber.opacity(0.75))
                            .frame(width: max(1, geometry.size.width * Double(votes) / Double(total)))
                    }
                    .frame(height: 4)
                    Text("\(votes)")
                        .font(.system(size: 8))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, alignment: .trailing)
                }
            }
        }
    }

    private func starsRow(_ value: Double) -> some View {
        HStack(spacing: 1) {
            ForEach(0..<5, id: \.self) { index in
                Image(systemName: Double(index) + 1 <= value.rounded() ? "star.fill" : "star")
                    .font(.system(size: 9))
                    .foregroundStyle(AIHubTheme.iconAmber)
            }
            Text(String(format: "%.1f", value))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: 底部操作条

    private var actionBar: some View {
        HStack(spacing: 10) {
            Button {
                if session.isSignedIn {
                    showCreateKey = true
                } else {
                    showLoginCover = true
                }
            } label: {
                Label("使用此分组", systemImage: "key.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(AIHubTheme.accent(for: colorScheme))
                    )
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)

            Button {
                Task { await runTest() }
            } label: {
                HStack(spacing: 6) {
                    if isTesting {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "bolt.horizontal.circle")
                    }
                    Text("测试")
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.secondary.opacity(0.12))
                )
            }
            .buttonStyle(.plain)
            .disabled(isTesting)

            Button {
                isFavorite = ProviderFavorites.toggleFavorite(group.id)
            } label: {
                Image(systemName: isFavorite ? "star.fill" : "star")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isFavorite ? AIHubTheme.iconAmber : Color.secondary)
                    .frame(width: 42, height: 42)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.secondary.opacity(0.12))
                    )
            }
            .buttonStyle(.plain)

            Button {
                isHidden.toggle()
                ProviderFavorites.setHidden(group.id, hidden: isHidden)
                if isHidden { dismiss() }
            } label: {
                Image(systemName: isHidden ? "eye.slash.fill" : "eye.slash")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isHidden ? AIHubTheme.iconRose : Color.secondary)
                    .frame(width: 42, height: 42)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.secondary.opacity(0.12))
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .background(.ultraThinMaterial)
    }

    // MARK: 数据

    private func loadAll(force: Bool = false) async {
        async let seriesTask: Void = loadSeries(force: force)
        async let historyTask: Void = loadHistory(force: force)
        async let imagesTask: Void = loadImages(force: force)
        async let reviewsTask: Void = loadReviews(force: force)
        _ = await (seriesTask, historyTask, imagesTask, reviewsTask)
    }

    private func loadSeries(force: Bool = false) async {
        if series != nil && !force { return }
        isLoading = true
        defer { isLoading = false }
        do {
            series = try await ProviderHallAPI.series(groupID: group.id, range: seriesRange)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadHistory(force: Bool = false) async {
        if history != nil && !force { return }
        history = try? await ProviderHallAPI.multiplierHistory(groupID: group.id)
    }

    private func loadImages(force: Bool = false) async {
        if images != nil && !force { return }
        images = try? await ProviderHallAPI.images(groupID: group.id)
    }

    private func loadReviews(force: Bool = false) async {
        if !reviews.isEmpty && !force { return }
        do {
            let result = try await ProviderHallAPI.reviews(groupID: group.id)
            reviews = result.items
            reviewTotal = max(result.total, group.reviewCount)
            myReview = await ProviderHallAPI.myReview(groupID: group.id)
        } catch {
            reviews = []
            reviewTotal = group.reviewCount
        }
    }

    /// 「测试」：重新向站点取这个分组的最新探测结果（样本线 + 探测线 + 状态）。
    private func runTest() async {
        isTesting = true
        defer { isTesting = false }
        do {
            let fresh = try await ProviderHallAPI.series(groupID: group.id, range: "1h")
            series = fresh
            seriesRange = "1h"
            let status = fresh.latestProbeStatus ?? "unknown"
            let at = fresh.latestProbeAt.map { DateParser.short($0) } ?? "—"
            probeNote = "最近一次站点探测：\(statusText(status)) · \(at)"
            Haptics.success()
        } catch {
            probeNote = "探测数据获取失败：\(error.localizedDescription)"
            Haptics.failure()
        }
    }

    private func statusText(_ raw: String) -> String {
        switch raw {
        case "operational", "passed", "ok": return "通过"
        case "error", "failed": return "失败"
        case "degraded": return "降级"
        case "unknown": return "无结果"
        default: return raw
        }
    }

    private func formatPrice(_ value: Double) -> String {
        if value >= 10 { return String(format: "%.0f", value) }
        if value >= 1 { return String(format: "%.2f", value) }
        return String(format: "%.3g", value)
    }
}

// MARK: - 环形指标

private struct RingGauge: View {
    let title: String
    let progress: Double?
    let center: String
    let tint: Color

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .stroke(tint.opacity(0.16), lineWidth: 7)
                Circle()
                    .trim(from: 0, to: progress ?? 0)
                    .stroke(tint, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(center)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(tint)
                    .minimumScaleFactor(0.6)
                    .padding(4)
            }
            .frame(width: 74, height: 74)
            Text(title)
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - 用这个分组建密钥

private struct CreateKeyForGroupSheet: View {
    let group: ProviderGroupRow
    let onCreated: (APIKeyItem) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String = ""
    @State private var isCreating: Bool = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("密钥名称", text: $name)
                } header: {
                    Text("新建密钥")
                } footer: {
                    Text("会把 \(group.displayName)（#\(group.id)）设为这个密钥的默认分组，和网页「使用此分组」等价。")
                }
                if let errorMessage = errorMessage {
                    Section {
                        Text(errorMessage).font(.footnote).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("使用此分组")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await create() }
                    } label: {
                        if isCreating { ProgressView() } else { Text("创建") }
                    }
                    .disabled(isCreating || name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                if name.isEmpty { name = group.displayName }
            }
        }
        .presentationDetents([.medium])
    }

    private func create() async {
        isCreating = true
        errorMessage = nil
        defer { isCreating = false }
        do {
            let key = try await APIClient.shared.post(APIKeyItem.self, path: "/keys", body: [
                "name": name.trimmingCharacters(in: .whitespaces),
                "group_id": group.id
            ])
            onCreated(key)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - 密钥一次性展示

private struct CreatedKeyCard: View {
    let key: APIKeyItem
    @Environment(\.dismiss) private var dismiss
    @State private var copied: Bool = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                Image(systemName: "key.horizontal.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(AIHubTheme.iconAmber)
                    .padding(.top, 22)
                Text(key.name).font(.headline)
                Text(key.key)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
                    .multilineTextAlignment(.center)
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.secondary.opacity(0.12)))
                    .padding(.horizontal, 16)
                Text("完整密钥只显示这一次，关掉后只能看到掩码。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Button {
                    UIPasteboard.general.string = key.key
                    copied = true
                    Haptics.success()
                } label: {
                    Label(copied ? "已复制" : "复制密钥", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(AIHubTheme.accent(for: .light)))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                Spacer()
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .navigationTitle("密钥已创建")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium])
    }
}


// MARK: - 图片预览

private struct ImagePreviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    let image: HallImageItem

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            AsyncImage(url: image.fullURL ?? image.previewURL) { phase in
                switch phase {
                case .success(let img):
                    img.resizable().scaledToFit()
                case .failure:
                    Text("图片加载失败")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.7))
                default:
                    ProgressView().tint(.white)
                }
            }
            .ignoresSafeArea()
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(16)
            }
        }
        .overlay(alignment: .bottom) {
            if let title = image.title, !title.isEmpty {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.bottom, 24)
            }
        }
    }
}

// MARK: - 写评价

private struct ReviewComposerSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    let group: ProviderGroupRow
    let existing: (stars: Double, comment: String, revision: Int?)?
    let onSubmitted: () -> Void

    @State private var stars: Double = 5
    @State private var comment: String = ""
    @State private var isSubmitting: Bool = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("评分") {
                    HStack(spacing: 8) {
                        ForEach(1...5, id: \.self) { index in
                            Button {
                                stars = Double(index)
                            } label: {
                                Image(systemName: Double(index) <= stars ? "star.fill" : "star")
                                    .font(.title2)
                                    .foregroundStyle(AIHubTheme.iconAmber)
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                        Text(String(format: "%.0f 星", stars))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("评价内容") {
                    TextField("说说这条分组的稳定性、速度或价格…", text: $comment, axis: .vertical)
                        .lineLimit(4...8)
                }

                if let errorMessage = errorMessage {
                    Section {
                        Text(errorMessage).font(.footnote).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(existing == nil ? "写评价" : "修改评价")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await submit() }
                    } label: {
                        if isSubmitting { ProgressView() } else { Text("提交") }
                    }
                    .disabled(isSubmitting)
                }
            }
            .onAppear {
                if let existing = existing {
                    stars = existing.stars
                    comment = existing.comment
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func submit() async {
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        do {
            let body = comment.trimmingCharacters(in: .whitespacesAndNewlines)
            try await ProviderHallAPI.submitReview(groupID: group.id,
                                                    stars: stars,
                                                    comment: body.isEmpty ? nil : body,
                                                    revision: existing?.revision)
            onSubmitted()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
