import SwiftUI
import UIKit

/// 邀请返利 — native rendering of `/affiliate` (`GET /user/aff`,
/// `POST /user/aff/transfer`).
struct AffiliateView: View {
    @Environment(\.colorScheme) private var colorScheme

    @State private var detail: AffiliateDetail?
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?
    @State private var isTransferring: Bool = false
    @State private var toast: String?

    private var inviteLink: String {
        guard let code = detail?.affCode, !code.isEmpty else { return "" }
        return APIClient.siteBaseURL.absoluteString + "/register?aff="
            + (code.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? code)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if let errorMessage = errorMessage {
                    DataErrorCard(message: errorMessage) {
                        Task { await reload() }
                    }
                } else if isLoading && detail == nil {
                    ProgressView().padding(.vertical, 40)
                } else if let detail = detail {
                    quotaCard(detail)
                    codeCard(detail)
                    linkCard
                    actionsCard(detail)
                } else {
                    EmptyHint(text: "暂无返利数据", detail: "登录后即可查看邀请码与返利额度")
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .navigationTitle("邀请返利")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { SafariToolbar(section: .affiliate) }
        .refreshable { await reload() }
        .task {
            if detail == nil { await reload() }
        }
        .overlay(alignment: .bottom) {
            if let toast = toast {
                Text(toast)
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(Color.black.opacity(0.78)))
                    .foregroundStyle(.white)
                    .padding(.bottom, 24)
                    .transition(.opacity)
            }
        }
    }

    // MARK: Cards

    private func quotaCard(_ detail: AffiliateDetail) -> some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("返利额度")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline) {
                    Text(Money.usd(detail.affQuota))
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundStyle(AIHubTheme.accent(for: colorScheme))
                    Spacer()
                    if let rate = detail.effectiveRebateRatePercent {
                        StatusChip(text: String(format: "返利 %.1f%%", rate),
                                   tone: AIHubTheme.iconEmerald)
                    }
                }
                HStack(spacing: 16) {
                    Text("待结算 \(Money.usd(detail.affFrozenQuota))")
                    Text("累计 \(Money.usd(detail.affHistoryQuota))")
                    Text("邀请 \(detail.affCount ?? 0)")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
    }

    private func codeCard(_ detail: AffiliateDetail) -> some View {
        NativeCard {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("我的邀请码")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(detail.affCode ?? "—")
                        .font(.system(size: 20, weight: .bold, design: .monospaced))
                }
                Spacer()
                Button {
                    copy(detail.affCode ?? "", message: "邀请码已复制")
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .tint(AIHubTheme.accent(for: colorScheme))
                .disabled((detail.affCode ?? "").isEmpty)
            }
        }
    }

    private var linkCard: some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 6) {
                Text("邀请链接")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(inviteLink.isEmpty ? "—" : inviteLink)
                    .font(.caption.monospaced())
                    .lineLimit(2)
                    .textSelection(.enabled)
                HStack(spacing: 10) {
                    Button("复制链接") {
                        copy(inviteLink, message: "链接已复制")
                    }
                    .buttonStyle(.borderless)
                    .disabled(inviteLink.isEmpty)

                    ShareLink(item: inviteLink) {
                        Label("分享", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.borderless)
                    .disabled(inviteLink.isEmpty)
                }
                .font(.caption.weight(.semibold))
            }
        }
    }

    private func actionsCard(_ detail: AffiliateDetail) -> some View {
        NativeCard {
            Button {
                Task { await transfer() }
            } label: {
                HStack {
                    Image(systemName: "arrow.right.circle")
                    Text("把返利额度转入余额")
                    Spacer()
                    if isTransferring { ProgressView() }
                }
                .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.plain)
            .disabled(isTransferring || (detail.affQuota ?? 0) <= 0)
        }
    }

    // MARK: Actions

    private func copy(_ text: String, message: String) {
        guard !text.isEmpty else { return }
        UIPasteboard.general.string = text
        withAnimation { toast = message }
        Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            withAnimation { toast = nil }
        }
    }

    private func reload() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            detail = try await APIClient.shared.get(AffiliateDetail.self, path: "/user/aff")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func transfer() async {
        isTransferring = true
        defer { isTransferring = false }
        do {
            _ = try await APIClient.shared.request("POST", "/user/aff/transfer")
            await reload()
            await SessionStore.shared.loadProfile()
            withAnimation { toast = "已转入余额" }
            Task {
                try? await Task.sleep(nanoseconds: 1_600_000_000)
                withAnimation { toast = nil }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}