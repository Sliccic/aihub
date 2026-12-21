import SwiftUI
import UIKit

/// 原生个人资料 — `/user/profile` + `/user/aff`
struct ProfileView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var manager: ConsoleWebManager
    @Environment(\.colorScheme) private var colorScheme

    @State private var affiliate: AffiliateDetail?
    @State private var errorMessage: String?
    @State private var showLoginCover: Bool = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if !session.isSignedIn {
                    LoginPromptCard { showLoginCover = true }
                } else {
                    accountCard
                    quotaCard
                    sessionCard
                    affiliateCard
                    actionsCard
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .navigationTitle("个人资料")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                NavigationLink {
                    WebRouteView(section: .profile)
                } label: {
                    Image(systemName: "safari")
                }
            }
        }
        .refreshable { await load() }
        .task {
            if session.isSignedIn {
                await load()
            }
        }
        .fullScreenCover(isPresented: $showLoginCover) {
            LoginWebCover(isPresented: $showLoginCover)
        }
    }

    private var accountCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            row("邮箱", session.profile?.email ?? "—")
            row("用户名", session.profile?.username ?? "—")
            row("角色", session.profile?.role ?? "—")
            row("状态", session.profile?.status ?? "—")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(AIHubTheme.cardBackground(for: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(AIHubTheme.separator(for: colorScheme), lineWidth: 0.8)
        )
    }

    private var quotaCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            row("账户余额", Money.usd(session.profile?.balance))
            row("冻结额度", Money.usd(session.profile?.frozenBalance))
            row("累计充值", Money.usd(session.profile?.totalRecharged))
            row("并发上限", "\(session.profile?.concurrency ?? 0)")
            if let errorMessage = errorMessage {
                Text(errorMessage)
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(AIHubTheme.cardBackground(for: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(AIHubTheme.separator(for: colorScheme), lineWidth: 0.8)
        )
    }

    /// 登录持久化：token 到期前自动续期，换网导致 refresh 被拒时用保存的
    /// 账号密码静默重登一次。
    private var sessionCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("登录状态")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if session.needsRelogin {
                    Text("需要重新登录").font(.caption2).foregroundStyle(.orange)
                } else if session.hasSavedCredentials {
                    Text("已保存凭据").font(.caption2).foregroundStyle(AIHubTheme.iconEmerald)
                } else {
                    Text("仅靠 refresh token").font(.caption2).foregroundStyle(.secondary)
                }
            }
            Toggle("掉线自动重登（保存账号密码到本机钥匙串）", isOn: $session.autoRenewLogin)
                .font(.caption)
            if let saved = session.savedEmail, !saved.isEmpty {
                Text("已记住：\(saved)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else if session.autoRenewLogin {
                Text("在网页登录页登录一次即可保存凭据；只保存在本机 Keychain，退出登录会删除。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Button("立即续期") {
                    Task {
                        await session.renewSession(reason: "manual")
                        manager.syncTokensToWebView()
                    }
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(.bordered)

                Button("重新登录") { showLoginCover = true }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.bordered)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(AIHubTheme.cardBackground(for: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(AIHubTheme.separator(for: colorScheme), lineWidth: 0.8)
        )
    }

    private var affiliateCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("邀请返利")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                NavigationLink {
                    AffiliateView()
                } label: {
                    Text("明细")
                        .font(.caption.weight(.semibold))
                }
            }
            row("邀请码", affiliate?.affCode ?? "—")
            row("已邀请", "\(affiliate?.affCount ?? 0) 人")
            row("待结算返利", Money.usd(affiliate?.affQuota))
            row("返利比例", affiliate?.effectiveRebateRatePercent != nil
                ? String(format: "%.1f%%", affiliate?.effectiveRebateRatePercent ?? 0)
                : "—")
            if let code = affiliate?.affCode, !code.isEmpty {
                Button {
                    UIPasteboard.general.string = code
                    Haptics.success()
                } label: {
                    Label("复制邀请码", systemImage: "doc.on.doc")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderless)
                .tint(AIHubTheme.accent(for: colorScheme))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(AIHubTheme.cardBackground(for: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(AIHubTheme.separator(for: colorScheme), lineWidth: 0.8)
        )
    }

    private var actionsCard: some View {
        VStack(spacing: 10) {
            Button {
                Task {
                    await session.signOut()
                    manager.clearCacheAndReload()
                }
            } label: {
                HStack {
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                    Text("退出登录")
                    Spacer()
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.red)
                .padding(.vertical, 4)
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(AIHubTheme.cardBackground(for: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(AIHubTheme.separator(for: colorScheme), lineWidth: 0.8)
        )
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
    }

    @MainActor
    private func load() async {
        errorMessage = nil
        await session.loadProfile()
        do {
            affiliate = try await APIClient.shared.get(AffiliateDetail.self, path: "/user/aff")
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}