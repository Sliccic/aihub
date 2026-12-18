import SwiftUI
import UIKit

struct ConsoleWebSlot: View {
    @EnvironmentObject private var manager: ConsoleWebManager

    var body: some View {
        ZStack {
            WebSlotRepresentable(manager: manager)

            if let err = manager.loadErrorMessage {
                VStack(spacing: 14) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 36))
                        .foregroundStyle(.secondary)
                    Text("页面加载失败")
                        .font(.headline)
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                    Button("重新加载") {
                        manager.reload()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AIHubTheme.emerald)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(uiColor: .systemBackground))
            }
        }
        .overlay(alignment: .top) {
            if manager.isLoading {
                ProgressView(value: manager.estimatedProgress)
                    .progressViewStyle(.linear)
                    .tint(AIHubTheme.emerald)
            }
        }
    }
}

private struct WebSlotRepresentable: UIViewRepresentable {
    let manager: ConsoleWebManager

    func makeUIView(context: Context) -> WebSlotContainerView {
        let view = WebSlotContainerView()
        view.onAttach = { slot in
            Task { @MainActor in
                manager.attach(to: slot)
            }
        }
        return view
    }

    func updateUIView(_ uiView: WebSlotContainerView, context: Context) {
        if uiView.window != nil {
            manager.attach(to: uiView)
        }
    }
}

private final class WebSlotContainerView: UIView {
    var onAttach: ((UIView) -> Void)?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            onAttach?(self)
        }
    }
}
