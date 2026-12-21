import SwiftUI
import UIKit

// MARK: - Shared building blocks for the native (API-backed) screens.

/// Empty state used by every native list page.
struct EmptyHint: View {
    @Environment(\.colorScheme) private var colorScheme
    let text: String
    var detail: String?

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "tray")
                .font(.system(size: 26))
                .foregroundStyle(.secondary)
            Text(text)
                .font(.subheadline.weight(.semibold))
            if let detail = detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.vertical, 34)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(AIHubTheme.cardBackground(for: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(AIHubTheme.separator(for: colorScheme), lineWidth: 0.8)
        )
    }
}

/// Card container matching the native pages' appearance.
struct NativeCard<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(AIHubTheme.cardBackground(for: colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(AIHubTheme.separator(for: colorScheme), lineWidth: 0.8)
            )
    }
}

/// Status pill (order / subscription / channel states).
struct StatusChip: View {
    @Environment(\.colorScheme) private var colorScheme
    let text: String
    let tone: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(tone.opacity(colorScheme == .dark ? 0.22 : 0.14)))
            .foregroundStyle(tone)
    }
}

/// Trailing toolbar button that opens the same page on the website, so the
/// native rendering can always be compared against the source of truth.
struct SafariToolbar: ToolbarContent {
    let section: ConsoleSection

    var body: some ToolbarContent {
        ToolbarItem(placement: .navigationBarTrailing) {
            Button {
                UIApplication.shared.open(APIClient.siteURL(path: section.path))
            } label: {
                Image(systemName: "safari")
            }
            .accessibilityLabel("在网页版中打开")
        }
    }
}

/// "Load more" row driven by the page envelope.
struct LoadMoreRow: View {
    let isLoading: Bool
    let action: () -> Void

    var body: some View {
        Group {
            if isLoading {
                ProgressView()
            } else {
                Button("加载更多", action: action)
                    .font(.subheadline.weight(.semibold))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .onAppear {
            if !isLoading { action() }
        }
    }
}

/// Human-readable tone for a backend status string.
enum StatusTone {
    static func color(_ status: String) -> Color {
        switch status.lowercased() {
        case "active", "paid", "completed", "success", "up", "healthy", "operational":
            return AIHubTheme.iconEmerald
        case "pending", "created", "processing", "degraded", "slow", "warning":
            return AIHubTheme.iconAmber
        case "expired", "cancelled", "canceled", "failed", "error", "down", "revoked":
            return .red
        default:
            return .secondary
        }
    }

    static func label(_ status: String) -> String {
        switch status.lowercased() {
        case "active": return "生效中"
        case "expired": return "已过期"
        case "revoked": return "已撤销"
        case "pending": return "待支付"
        case "created": return "已创建"
        case "paid": return "已支付"
        case "completed": return "已完成"
        case "cancelled", "canceled": return "已取消"
        case "refunded": return "已退款"
        case "failed": return "失败"
        case "up", "healthy", "operational": return "正常"
        case "down", "error": return "异常"
        case "degraded", "slow": return "延迟"
        default: return status
        }
    }
}