import SwiftUI
import UIKit

struct ChatView: View {
    @EnvironmentObject private var store: ChatStore
    @Binding var selectedTab: Int

    @State private var inputText: String = ""
    @State private var showSessionsSheet: Bool = false
    @State private var showModelPicker: Bool = false
    @State private var showPromptSheet: Bool = false
    @State private var showPresetsSheet: Bool = false
    @FocusState private var isInputFocused: Bool

    private var session: ChatSession {
        store.activeSession ?? ChatSession()
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if store.activeAPIKey == nil {
                    missingKeyBanner
                }

                messageList
                Divider()
                composerBar
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(session.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showSessionsSheet = true
                    } label: {
                        Image(systemName: "sidebar.left")
                    }
                }

                ToolbarItem(placement: .principal) {
                    Button {
                        showModelPicker = true
                    } label: {
                        VStack(spacing: 1) {
                            Text(session.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            HStack(spacing: 4) {
                                Text(session.model)
                                    .font(.caption2)
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 9, weight: .semibold))
                            }
                            .foregroundStyle(.secondary)
                        }
                    }
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            showPresetsSheet = true
                        } label: {
                            Label("角色预设库", systemImage: "person.text.rectangle")
                        }
                        Button {
                            showModelPicker = true
                        } label: {
                            Label("切换模型", systemImage: "cpu")
                        }
                        Button {
                            showPromptSheet = true
                        } label: {
                            Label("提示词与参数", systemImage: "slider.horizontal.3")
                        }
                        if !session.messages.isEmpty {
                            ShareLink(item: session.exportMarkdown()) {
                                Label("导出 Markdown", systemImage: "square.and.arrow.up")
                            }
                        }
                        Divider()
                        Button(role: .destructive) {
                            store.clearCurrentSession()
                        } label: {
                            Label("清空当前对话", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }

                    Button {
                        store.createNewSession()
                    } label: {
                        Image(systemName: "square.and.pencil")
                    }
                }
            }
            .sheet(isPresented: $showSessionsSheet) {
                SessionsSheet()
            }
            .sheet(isPresented: $showModelPicker) {
                ModelPickerSheet()
            }
            .sheet(isPresented: $showPromptSheet) {
                SessionConfigSheet()
            }
            .sheet(isPresented: $showPresetsSheet) {
                PromptPresetsSheet()
            }
        }
    }

    private var missingKeyBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text("尚未绑定 API Key，可去「控制台」复制令牌后导入")
                .font(.caption)
                .foregroundStyle(.primary)
                .lineLimit(1)
            Spacer()
            Button("去配置") {
                selectedTab = 4
            }
            .font(.caption.weight(.semibold))
            .buttonStyle(.borderedProminent)
            .controlSize(.mini)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemGroupedBackground))
    }

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 14) {
                    if session.messages.isEmpty {
                        emptyStateView
                    } else {
                        ForEach(session.messages) { msg in
                            MessageBubble(
                                message: msg,
                                isLastAssistant: msg.id == session.messages.last?.id && msg.role == .assistant,
                                isStreaming: store.isStreaming,
                                onRegenerate: { store.regenerateLastResponse() }
                            )
                            .id(msg.id)
                        }
                    }
                    Color.clear
                        .frame(height: 1)
                        .id("BOTTOM_ANCHOR")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: session.messages.count) { _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("BOTTOM_ANCHOR", anchor: .bottom)
                }
            }
            .onChange(of: session.messages.last?.content) { _ in
                proxy.scrollTo("BOTTOM_ANCHOR", anchor: .bottom)
            }
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 36)
            Image(systemName: "sparkles")
                .font(.system(size: 40))
                .foregroundStyle(Color(red: 0.01, green: 0.43, blue: 0.72))
            Text("AIHub 原生对话")
                .font(.title3.weight(.semibold))
            Text("直连 \(store.activeBaseURL)\n当前模型：\(session.model)")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if !session.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("已启用角色预设：\(session.systemPrompt)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            HStack(spacing: 10) {
                Button {
                    showPresetsSheet = true
                } label: {
                    Label("选角色预设", systemImage: "person.text.rectangle")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)

                Button {
                    selectedTab = 1
                } label: {
                    Label("去模型广场", systemImage: "square.grid.2x2")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
            }

            VStack(spacing: 8) {
                quickPromptButton("帮我写一段 Swift 并发示例")
                quickPromptButton("用简明的语言解释 HTTPS 握手流程")
                quickPromptButton("总结今天需要推进的工作清单模板")
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
    }

    private func quickPromptButton(_ text: String) -> some View {
        Button {
            inputText = text
            sendCurrentInput()
        } label: {
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var composerBar: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("向 \(session.model) 提问...", text: $inputText, axis: .vertical)
                .lineLimit(1...5)
                .focused($isInputFocused)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

            if store.isStreaming {
                Button {
                    store.stopGenerating()
                } label: {
                    Image(systemName: "stop.circle.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(.red)
                }
            } else {
                Button {
                    sendCurrentInput()
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(canSend ? Color(red: 0.01, green: 0.43, blue: 0.72) : Color(.systemGray3))
                }
                .disabled(!canSend)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(.systemBackground))
    }

    private var canSend: Bool {
        !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func sendCurrentInput() {
        let text = inputText
        inputText = ""
        isInputFocused = false
        store.sendMessage(text)
    }
}

private struct MessageBubble: View {
    let message: ChatMessage
    let isLastAssistant: Bool
    let isStreaming: Bool
    let onRegenerate: () -> Void

    @State private var copied: Bool = false
    @State private var showReasoning: Bool = false

    private var isUser: Bool { message.role == .user }

    var body: some View {
        HStack {
            if isUser { Spacer(minLength: 44) }

            VStack(alignment: isUser ? .trailing : .leading, spacing: 6) {
                if !isUser, let reasoning = message.reasoning, !reasoning.isEmpty {
                    DisclosureGroup("思考过程", isExpanded: $showReasoning) {
                        Text(reasoning)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 4)
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(10)
                    .background(Color(.tertiarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                bubbleContent
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(bubbleBackground)
                    .foregroundStyle(isUser ? Color.white : (message.isError ? Color.red : Color.primary))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                if !isUser && !message.content.isEmpty && !(isLastAssistant && isStreaming) {
                    HStack(spacing: 12) {
                        Button {
                            UIPasteboard.general.string = message.content
                            copied = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                copied = false
                            }
                        } label: {
                            Label(copied ? "已复制" : "复制", systemImage: copied ? "checkmark" : "doc.on.doc")
                                .font(.caption2)
                        }

                        if isLastAssistant {
                            Button(action: onRegenerate) {
                                Label("重试", systemImage: "arrow.clockwise")
                                    .font(.caption2)
                            }
                        }

                        if let model = message.model {
                            Text(model)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                }
            }

            if !isUser { Spacer(minLength: 28) }
        }
    }

    @ViewBuilder
    private var bubbleContent: some View {
        if message.content.isEmpty {
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                Text("生成中...")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        } else if isUser {
            Text(message.content)
                .font(.body)
                .textSelection(.enabled)
        } else {
            Text(markdownAttributed(message.content))
                .font(.body)
                .textSelection(.enabled)
        }
    }

    private var bubbleBackground: Color {
        if isUser {
            return Color(red: 0.01, green: 0.43, blue: 0.72)
        }
        if message.isError {
            return Color.red.opacity(0.1)
        }
        return Color(.secondarySystemGroupedBackground)
    }

    private func markdownAttributed(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}
