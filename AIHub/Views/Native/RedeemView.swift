import SwiftUI
import UIKit

/// 原生兑换额度 — mirrors the website's /redeem page
/// (`POST /redeem` + `GET /redeem/history`).
struct RedeemView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.colorScheme) private var colorScheme

    @State private var code: String = ""
    @State private var isSubmitting: Bool = false
    @State private var resultMessage: String?
    @State private var errorMessage: String?
    @State private var history: [RedeemHistoryEntry] = []
    @State private var showLoginCover: Bool = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if !session.isSignedIn {
                    LoginPromptCard { showLoginCover = true }
                } else {
                    redeemCard
                    if let resultMessage = resultMessage {
                        resultCard(resultMessage, success: true)
                    }
                    if let errorMessage = errorMessage {
                        resultCard(errorMessage, success: false)
                    }
                    historySection
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .navigationTitle("兑换额度")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                NavigationLink {
                    WebRouteView(section: .redeem)
                } label: {
                    Image(systemName: "safari")
                }
            }
        }
        .refreshable { await loadHistory() }
        .task {
            if session.isSignedIn {
                await loadHistory()
            }
        }
        .fullScreenCover(isPresented: $showLoginCover) {
            LoginWebCover(isPresented: $showLoginCover)
        }
    }

    private var redeemCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("兑换码")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            TextField("输入兑换码", text: $code)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .font(.body.monospaced())
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(AIHubTheme.pageBackground(for: colorScheme).opacity(0.7))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(AIHubTheme.separator(for: colorScheme), lineWidth: 0.8)
                )

            Button {
                Task { await submit() }
            } label: {
                HStack {
                    if isSubmitting {
                        ProgressView().tint(.white)
                    }
                    Text(isSubmitting ? "兑换中…" : "立即兑换")
                        .font(.subheadline.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(AIHubTheme.accent(for: colorScheme))
                )
                .foregroundStyle(colorScheme == .dark ? Color.black : Color.white)
            }
            .disabled(isSubmitting || code.trimmingCharacters(in: .whitespaces).isEmpty)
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

    private func resultCard(_ message: String, success: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: success ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(success ? AIHubTheme.iconEmerald : AIHubTheme.iconRose)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.primary)
            Spacer()
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill((success ? AIHubTheme.iconEmerald : AIHubTheme.iconRose).opacity(0.10))
        )
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("兑换记录")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            if history.isEmpty {
                Text("暂无兑换记录")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(history, id: \.id) { entry in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.code)
                                .font(.caption.monospaced())
                                .lineLimit(1)
                            Text("\(entry.type ?? "-") · \(DateParser.short(entry.usedAt ?? entry.createdAt))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(entry.status ?? "-")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(AIHubTheme.activePill(for: colorScheme))
                            .foregroundStyle(AIHubTheme.accent(for: colorScheme))
                            .clipShape(Capsule())
                    }
                    .padding(.vertical, 2)
                }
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

    @MainActor
    private func submit() async {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isSubmitting = true
        resultMessage = nil
        errorMessage = nil
        defer { isSubmitting = false }

        do {
            let payload = try await APIClient.shared.request("POST", "/redeem", body: ["code": trimmed])
            var description = "兑换成功"
            if let object = payload as? [String: Any] {
                let type = object["type"] as? String ?? ""
                if let value = object["value"] as? Double {
                    description = "兑换成功：\(type) +\(value)"
                } else if let value = object["value"] as? Int {
                    description = "兑换成功：\(type) +\(value)"
                }
            }
            resultMessage = description
            code = ""
            Haptics.success()
            await session.loadProfile()
            await loadHistory()
        } catch {
            errorMessage = error.localizedDescription
            Haptics.failure()
        }
    }

    @MainActor
    private func loadHistory() async {
        do {
            let payload = try await APIClient.shared.request("GET", "/redeem/history")
            var entries: [RedeemHistoryEntry] = []
            if let array = payload as? [[String: Any]] {
                for item in array {
                    if let entry = try? APIClient.decode(RedeemHistoryEntry.self, from: item) {
                        entries.append(entry)
                    }
                }
            } else if let object = payload as? [String: Any],
                      let items = object["items"] as? [[String: Any]] {
                for item in items {
                    if let entry = try? APIClient.decode(RedeemHistoryEntry.self, from: item) {
                        entries.append(entry)
                    }
                }
            }
            history = entries
        } catch {
            // 历史记录失败不阻塞兑换
        }
    }
}