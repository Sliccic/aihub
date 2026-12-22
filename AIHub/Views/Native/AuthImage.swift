import SwiftUI
import UIKit

/// 需要 Bearer 的图片（检测图预览 `/api/v1/public/model-detection-artifacts/.../preview`）。
/// `AsyncImage` 不带 header，直接 401，所以这里用 `ProviderHallImages` 自己拉。
struct AuthImage: View {
    let path: String?
    var cornerRadius: CGFloat = 6
    var contentMode: ContentMode = .fill

    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Color.secondary.opacity(0.10))
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            } else if failed {
                Image(systemName: "photo.badge.exclamationmark")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            } else {
                ProgressView().controlSize(.mini)
            }
        }
        .task(id: path) {
            image = nil
            failed = false
            guard let path, !path.isEmpty else { failed = true; return }
            image = await ProviderHallImages.loadImage(path: path)
            failed = image == nil
        }
    }
}

/// 分组的检测图画廊（网页 `gallery-grid`：36 张 6×6，带通过/疑似标记）。
struct GroupGallerySheet: View {
    let group: ProviderGroupRow

    @Environment(\.dismiss) private var dismiss
    @State private var images: [ProviderImage] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var opened: ProviderImage?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 3)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let errorMessage {
                        DataErrorCard(message: errorMessage) { Task { await load() } }
                    } else if isLoading && images.isEmpty {
                        ProgressView().frame(maxWidth: .infinity).padding(.vertical, 40)
                    } else if images.isEmpty {
                        EmptyHint(text: "还没有检测图", detail: "这个分组最近没有图片记录")
                    } else {
                        HStack(spacing: 10) {
                            Text("最近 \(images.count) 张")
                                .font(.caption.weight(.semibold))
                            Text("通过 \(images.filter(\.passed).count)")
                                .font(.caption)
                                .foregroundStyle(AIHubTheme.iconEmerald)
                            Text("未通过 \(images.filter { !$0.passed }.count)")
                                .font(.caption)
                                .foregroundStyle(AIHubTheme.iconRose)
                            Spacer()
                            if let ratio = group.gridPassedRatio {
                                Text("网格通过率 " + String(format: "%.0f%%", ratio * 100))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 2)

                        LazyVGrid(columns: columns, spacing: 6) {
                            ForEach(images) { image in
                                Button { opened = image } label: {
                                    AuthImage(path: image.previewPath, cornerRadius: 8)
                                        .aspectRatio(1, contentMode: .fit)
                                        .overlay(alignment: .topLeading) {
                                            Circle()
                                                .fill(image.passed ? AIHubTheme.iconEmerald : AIHubTheme.iconRose)
                                                .frame(width: 7, height: 7)
                                                .padding(5)
                                        }
                                        .overlay(alignment: .bottom) {
                                            if let title = image.title, !title.isEmpty {
                                                Text(title)
                                                    .font(.system(size: 8))
                                                    .lineLimit(1)
                                                    .padding(.horizontal, 4)
                                                    .padding(.vertical, 2)
                                                    .frame(maxWidth: .infinity)
                                                    .background(.ultraThinMaterial)
                                            }
                                        }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .navigationTitle("\(group.displayName) 检测图")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .task { await load() }
            .refreshable { await load() }
            .sheet(item: $opened) { image in
                GroupImagePreview(image: image)
            }
        }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            images = try await ProviderHallImages.images(groupID: group.id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// 单张检测图的全屏预览（BD 原图 + 标题 + 验证状态）。
struct GroupImagePreview: View {
    let image: ProviderImage

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    AuthImage(path: image.fullPath, cornerRadius: 12, contentMode: .fit)
                        .frame(maxWidth: .infinity)
                    HStack(spacing: 6) {
                        Text(image.passed ? "检测通过" : (image.verification ?? "未通过"))
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill((image.passed ? AIHubTheme.iconEmerald : AIHubTheme.iconRose).opacity(0.15)))
                            .foregroundStyle(image.passed ? AIHubTheme.iconEmerald : AIHubTheme.iconRose)
                        if let state = image.combinedState {
                            Text("综合 \(state)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let at = image.publishedAt {
                            Text(at.prefix(19).replacingOccurrences(of: "T", with: " "))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let title = image.title, !title.isEmpty {
                        Text(title).font(.subheadline)
                    }
                    Text("图片由站点检测任务生成，只读。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(16)
            }
            .navigationTitle("检测图")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}
