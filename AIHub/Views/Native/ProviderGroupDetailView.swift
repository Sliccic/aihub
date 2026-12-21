import SwiftUI
import Charts

/// 分组详情：模型价格 / 倍率历史 / 延迟曲线 / 图片墙 / 评价。
/// 数据全部来自 `/api/v2` 的分组级接口。
struct ProviderGroupDetailView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case models = "模型"
        case multiplier = "倍率"
        case latency = "延迟"
        case images = "图片"
        case reviews = "评价"

        var id: String { rawValue }
    }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    let group: ProviderGroupRow

    @State private var tab: Tab = .models
    @State private var history: [MultiplierPoint]?
    @State private var latency: [LatencyPoint]?
    @State private var images: [HallImageItem]?
    @State private var reviews: [HallReviewItem] = []
    @State private var reviewTotal: Int = 0
    @State private var myReview: (stars: Double, comment: String, revision: Int?)?
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?
    @State private var previewImage: HallImageItem?
    @State private var showComposer: Bool = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    header

                    Picker("", selection: $tab) {
                        ForEach(Tab.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)

                    if let errorMessage = errorMessage {
                        DataErrorCard(message: errorMessage) {
                            Task { await load(tab, force: true) }
                        }
                    }

                    content
                }
                .padding(16)
            }
            .navigationTitle(group.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .task { await load(tab) }
            .onChange(of: tab) { newValue in
                Task { await load(newValue) }
            }
            .fullScreenCover(item: $previewImage) { image in
                ImagePreviewSheet(image: image)
            }
            .sheet(isPresented: $showComposer) {
                ReviewComposerSheet(group: group, existing: myReview) {
                    Task {
                        await load(.reviews, force: true)
                        myReview = await ProviderHallAPI.myReview(groupID: group.id)
                    }
                }
            }
        }
    }

    // MARK: Header

    private var header: some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 8) {
                Text(group.providerName)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                HStack(spacing: 10) {
                    Text(group.displayName)
                        .font(.title3.weight(.bold))
                    if !group.platform.isEmpty {
                        StatusChip(text: group.platform, tone: AIHubTheme.iconBlue)
                    }
                    Spacer()
                    if group.available {
                        StatusChip(text: "可用", tone: AIHubTheme.iconEmerald)
                    } else {
                        StatusChip(text: "不可用", tone: .red)
                    }
                }
                HStack(spacing: 14) {
                    if let multiplier = group.multiplier {
                        metric("倍率", value: "×" + String(format: "%.3g", multiplier))
                    }
                    if let stars = group.stars, stars > 0 {
                        metric("评分", value: String(format: "%.1f", stars))
                    }
                    if let latency = group.latencyMs {
                        metric("延迟", value: "\(latency)ms")
                    }
                    if let success = group.successRate {
                        metric("成功率", value: String(format: "%.1f%%", success * 100))
                    }
                }
            }
        }
    }

    private func metric(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.weight(.semibold))
        }
    }

    // MARK: Tab content

    @ViewBuilder
    private var content: some View {
        switch tab {
        case .models: modelsContent
        case .multiplier: multiplierContent
        case .latency: latencyContent
        case .images: imagesContent
        case .reviews: reviewsContent
        }
    }

    @ViewBuilder
    private var modelsContent: some View {
        if group.models.isEmpty {
            EmptyHint(text: "该分组未公开模型清单")
        } else {
            VStack(spacing: 8) {
                ForEach(group.models) { model in
                    NativeCard {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(model.model)
                                    .font(.caption.weight(.semibold).monospaced())
                                    .lineLimit(1)
                                if model.isImage {
                                    StatusChip(text: "图像", tone: AIHubTheme.iconPurple)
                                }
                                Spacer()
                                if let health = model.health, !health.isEmpty,
                                   health != "insufficient" {
                                    Text(health)
                                        .font(.caption2)
                                        .foregroundStyle(StatusTone.color(health))
                                }
                            }
                            if let alias = model.alias, !alias.isEmpty, alias != model.model {
                                Text(alias)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            HStack(spacing: 14) {
                                if let input = model.inputPerMillion {
                                    Text("输入 $\(formatPrice(input))/M")
                                }
                                if let output = model.outputPerMillion {
                                    Text("输出 $\(formatPrice(output))/M")
                                }
                            }
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var multiplierContent: some View {
        if let history = history, !history.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                NativeCard {
                    Chart(history) { point in
                        LineMark(x: .value("时间", point.at), y: .value("倍率", point.rate))
                            .interpolationMethod(.stepEnd)
                            .foregroundStyle(AIHubTheme.accent(for: colorScheme))
                        AreaMark(x: .value("时间", point.at), y: .value("倍率", point.rate))
                            .interpolationMethod(.stepEnd)
                            .foregroundStyle(
                                LinearGradient(colors: [AIHubTheme.accent(for: colorScheme).opacity(0.28),
                                                        AIHubTheme.accent(for: colorScheme).opacity(0.02)],
                                               startPoint: .top, endPoint: .bottom)
                            )
                    }
                    .frame(height: 180)
                    .chartYAxis {
                        AxisMarks(position: .leading)
                    }
                }
                Text("共 \(history.count) 次倍率变更，最后一次 \(DateParser.short(isoString(history.last?.at)))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        } else if isLoading {
            ProgressView().padding(.vertical, 30)
        } else {
            EmptyHint(text: "暂无倍率变更记录")
        }
    }

    @ViewBuilder
    private var latencyContent: some View {
        if let latency = latency, !latency.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                NativeCard {
                    Chart(latency) { point in
                        LineMark(x: .value("时间", point.at), y: .value("首字延迟(ms)", point.ms))
                            .interpolationMethod(.catmullRom)
                            .foregroundStyle(AIHubTheme.iconSky)
                    }
                    .frame(height: 180)
                    .chartYAxis { AxisMarks(position: .leading) }
                }
                Text("24 小时用户侧首字延迟，共 \(latency.count) 个有样本的桶")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        } else if isLoading {
            ProgressView().padding(.vertical, 30)
        } else {
            EmptyHint(text: "近 24 小时没有用户样本")
        }
    }

    @ViewBuilder
    private var imagesContent: some View {
        if let images = images, !images.isEmpty {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                ForEach(images) { image in
                    Button {
                        previewImage = image
                    } label: {
                        ZStack(alignment: .bottomLeading) {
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
                            .frame(height: 110)
                            .clipped()
                            if image.verified {
                                Image(systemName: "checkmark.seal.fill")
                                    .font(.caption2)
                                    .foregroundStyle(AIHubTheme.iconEmerald)
                                    .padding(5)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        } else if isLoading {
            ProgressView().padding(.vertical, 30)
        } else {
            EmptyHint(text: "暂无检测图片", detail: "站点按检测任务生成图片墙")
        }
    }

    @ViewBuilder
    private var reviewsContent: some View {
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
                    showComposer = true
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(.bordered)
                .tint(AIHubTheme.accent(for: colorScheme))
            }

            if reviews.isEmpty && !isLoading {
                EmptyHint(text: "还没有人评价这条分组")
            }

            ForEach(reviews) { review in
                NativeCard {
                    VStack(alignment: .leading, spacing: 5) {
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
                                .font(.subheadline)
                        }
                        HStack(spacing: 8) {
                            Text(review.date)
                            if review.floor > 0 { Text("#\(review.floor)") }
                        }
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        if let reply = review.reply, !reply.isEmpty {
                            HStack(alignment: .top, spacing: 6) {
                                Rectangle()
                                    .fill(AIHubTheme.accent(for: colorScheme).opacity(0.4))
                                    .frame(width: 2)
                                Text(reply)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.leading, 2)
                        }
                    }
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

    private func formatPrice(_ value: Double) -> String {
        if value >= 1 { return String(format: "%.2f", value) }
        return String(format: "%.4g", value)
    }

    private func isoString(_ date: Date?) -> String? {
        guard let date = date else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    // MARK: 加载

    private func load(_ tab: Tab, force: Bool = false) async {
        switch tab {
        case .models:
            return
        case .multiplier:
            if history != nil && !force { return }
        case .latency:
            if latency != nil && !force { return }
        case .images:
            if images != nil && !force { return }
        case .reviews:
            if !reviews.isEmpty && !force { return }
        }

        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            switch tab {
            case .models:
                break
            case .multiplier:
                history = try await ProviderHallAPI.multiplierHistory(groupID: group.id)
            case .latency:
                latency = try await ProviderHallAPI.latency(groupID: group.id)
            case .images:
                images = try await ProviderHallAPI.images(groupID: group.id)
            case .reviews:
                let result = try await ProviderHallAPI.reviews(groupID: group.id)
                reviews = result.items
                reviewTotal = result.total
                myReview = await ProviderHallAPI.myReview(groupID: group.id)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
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