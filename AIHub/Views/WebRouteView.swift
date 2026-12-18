import SwiftUI
import UIKit

/// Mounts the shared console webview on the *exact* route of a section.
///
/// The path comes from the site's own router (`ConsoleSection.path`), so this
/// view can only ever land on the same screen the website's sidebar opens.
struct WebRouteView: View {
    @EnvironmentObject private var manager: ConsoleWebManager
    @Environment(\.colorScheme) private var colorScheme
    let section: ConsoleSection

    var body: some View {
        ConsoleWebSlot()
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle(section.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        manager.reload()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        if let url = manager.currentURL {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        Image(systemName: "safari")
                    }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                if manager.routeMismatchMessage != nil {
                    routeMismatchBanner
                }
                if manager.loadErrorMessage != nil {
                    loadErrorBanner
                }
            }
            .onAppear {
                manager.navigate(to: section)
            }
    }

    private var routeMismatchBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "location.slash")
                .font(.caption.weight(.bold))
            Text(manager.routeMismatchMessage ?? "")
                .font(.caption2)
                .lineLimit(2)
            Spacer()
            Button("重试") {
                manager.navigate(to: section, force: true)
            }
            .font(.caption2.weight(.semibold))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.14))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.orange.opacity(0.35), lineWidth: 0.8))
        .padding(.horizontal, 12)
        .padding(.top, 6)
    }

    private var loadErrorBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.exclamationmark")
                .font(.caption.weight(.bold))
            Text("页面加载失败，请检查网络后重试")
                .font(.caption2)
            Spacer()
            Button("重试") {
                manager.reload()
            }
            .font(.caption2.weight(.semibold))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.red.opacity(0.12))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.red.opacity(0.3), lineWidth: 0.8))
        .padding(.horizontal, 12)
        .padding(.top, 6)
    }
}

/// Live parity inspector: shows, for every native entry, the exact site route
/// it is bound to, plus the webview's actual current path.
struct RouteInspectorView: View {
    @EnvironmentObject private var manager: ConsoleWebManager
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("当前网页实时路径")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(manager.currentURL?.absoluteString ?? "—")
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                    if let mismatch = manager.routeMismatchMessage {
                        Label(mismatch, systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    } else {
                        Label("路由一致：按钮目标 = 网站原路径", systemImage: "checkmark.seal")
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                }
                .padding(.vertical, 4)
                .listRowBackground(AIHubTheme.cardBackground(for: colorScheme))
            } header: {
                Text("实时校验")
            }

            Section {
                ForEach(ConsoleSection.allCases) { section in
                    HStack(spacing: 12) {
                        PastelIconBadge(systemName: section.systemImage, color: section.iconColor)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(section.title)
                                .font(.body)
                            Text("aihub.dog" + section.path + "  ·  " + section.routeName)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: section.hasNativeScreen ? "iphone" : "safari")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                    .listRowBackground(AIHubTheme.cardBackground(for: colorScheme))
                    .listRowSeparatorTint(AIHubTheme.separator(for: colorScheme))
                }
            } header: {
                Text("按钮 ↔ 网站路由对照表")
            } footer: {
                Text("每个入口的路径均取自 aihub.dog 自身的 vue-router 路由表；tools/verify-routes.mjs 可在 CI 中对线上站点做全量回归校验。")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(AIHubTheme.pageGradient(for: colorScheme).ignoresSafeArea())
        .navigationTitle("路由自检")
        .navigationBarTitleDisplayMode(.inline)
    }
}