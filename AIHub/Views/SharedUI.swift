import SwiftUI
import UIKit

// MARK: - Shared pastel-vivid components (website visual language)

struct PastelIconBadge: View {
    @Environment(\.colorScheme) private var colorScheme
    let systemName: String
    let color: Color

    var body: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(color.opacity(colorScheme == .dark ? 0.20 : 0.13))
            .frame(width: 34, height: 34)
            .overlay(
                Image(systemName: systemName)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(color)
            )
    }
}

enum Haptics {
    static func selection() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func failure() {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }
}

// MARK: - Stat cards used by native screens

struct StatCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let title: String
    let value: String
    let caption: String?
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.title2, design: .rounded).weight(.bold))
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let caption = caption {
                Text(caption)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(AIHubTheme.cardBackground(for: colorScheme))
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.0 : 0.06), radius: 10, x: 0, y: 3)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(AIHubTheme.separator(for: colorScheme), lineWidth: 0.8)
        )
    }
}

// MARK: - Section rows

struct SectionNavRow<Destination: View>: View {
    let item: ConsoleSection
    let destination: () -> Destination

    init(item: ConsoleSection, @ViewBuilder destination: @escaping () -> Destination) {
        self.item = item
        self.destination = destination
    }

    var body: some View {
        NavigationLink(destination: destination()) {
            HStack(spacing: 12) {
                PastelIconBadge(systemName: item.systemImage, color: item.iconColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.body)
                        .foregroundStyle(.primary)
                    Text(item.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 2)
        }
    }
}

// MARK: - Liquid Glass capsule (dock & segmented pill)

struct LiquidGlassCapsuleBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Capsule()
            .fill(.ultraThinMaterial)
            .overlay(
                Capsule()
                    .fill(Color.white.opacity(colorScheme == .dark ? 0.05 : 0.32))
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(colorScheme == .dark ? 0.28 : 0.92),
                                Color.white.opacity(colorScheme == .dark ? 0.06 : 0.28),
                                AIHubTheme.accent(for: colorScheme).opacity(colorScheme == .dark ? 0.20 : 0.14)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            )
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.45 : 0.08), radius: 18, x: 0, y: 8)
            .shadow(color: AIHubTheme.teal.opacity(colorScheme == .dark ? 0.12 : 0.07), radius: 6, x: 0, y: 2)
    }
}

// MARK: - Login prompt shown by native screens when no session exists

struct LoginPromptCard: View {
    @Environment(\.colorScheme) private var colorScheme
    var onOpenLogin: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            PastelIconBadge(systemName: "person.crop.circle.badge.questionmark", color: AIHubTheme.iconSky)
            Text("尚未登录")
                .font(.headline)
            Text("先完成一次网页登录（支持验证码 / OAuth / 2FA），登录后 App 会自动接管会话并渲染原生界面。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                onOpenLogin()
            } label: {
                Text("前往登录")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 22)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(AIHubTheme.accent(for: colorScheme)))
                    .foregroundStyle(colorScheme == .dark ? Color.black : Color.white)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(AIHubTheme.cardBackground(for: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(AIHubTheme.separator(for: colorScheme), lineWidth: 0.8)
        )
    }
}

// MARK: - Login cover (website's own /login flow: captcha / OAuth / 2FA)

struct LoginWebCover: View {
    @EnvironmentObject private var manager: ConsoleWebManager
    @EnvironmentObject private var session: SessionStore
    @Binding var isPresented: Bool

    var body: some View {
        ZStack(alignment: .topTrailing) {
            // Own webview: the console page behind the cover keeps rendering
            // its exact route instead of being hijacked by `/login`.
            LoginBrowser()
                .ignoresSafeArea()

            Button {
                isPresented = false
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(.white)
                    .shadow(radius: 4)
                    .padding(14)
            }
        }
        .onChange(of: session.isSignedIn) { signedIn in
            if signedIn {
                manager.refreshAfterLogin()
                isPresented = false
            }
        }
    }
}

// MARK: - Native data error card

struct DataErrorCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let message: String
    var onRetry: (() -> Void)?

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 26))
                .foregroundStyle(AIHubTheme.iconAmber)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if let onRetry = onRetry {
                Button("重试") { onRetry() }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.bordered)
                    .tint(AIHubTheme.accent(for: colorScheme))
            }
        }
        .padding(20)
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