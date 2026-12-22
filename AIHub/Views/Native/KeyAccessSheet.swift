import SwiftUI
import UIKit

/// 「使用密钥」— 对齐网页弹窗里的接入信息：API 端点（可复制/测速）、
/// Claude Code / Codex / Gemini CLI / OpenCode 的环境变量与配置片段。
struct KeyAccessSheet: View {
    let item: APIKeyItem
    var highlightCreated = false

    @Environment(\.dismiss) private var dismiss
    @State private var revealKey = false
    @State private var testing = false
    @State private var latency: String?
    @State private var copiedLabel: String?

    private var baseURL: String {
        var base = APIClient.apiPrefix
        if base.hasSuffix("/api/v1") { base = String(base.dropLast("/api/v1".count)) }
        return base
    }

    private var v1URL: String { baseURL + "/v1" }

    var body: some View {
        NavigationStack {
            Form {
                if item.groupID == nil {
                    Section {
                        Text("此密钥尚未分配分组，请先在密钥列表点击分组列分配，再使用。")
                            .font(.caption)
                            .foregroundStyle(AIHubTheme.iconAmber)
                    }
                }
                keySection
                endpointSection
                claudeSection
                codexSection
                geminiSection
                opencodeSection
            }
            .navigationTitle(highlightCreated ? "密钥已创建" : "使用密钥")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
            .overlay(alignment: .bottom) {
                if let copiedLabel {
                    Text(copiedLabel)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Capsule().fill(.ultraThinMaterial))
                        .padding(.bottom, 14)
                }
            }
        }
    }

    private var keySection: some View {
        Section("密钥") {
            HStack(spacing: 8) {
                Text(revealKey ? item.key : masked(item.key))
                    .font(.system(size: 11, design: .monospaced))
                    .lineLimit(1)
                Spacer()
                Button(revealKey ? "隐藏" : "显示") { revealKey.toggle() }
                    .font(.caption2)
                Button {
                    copy(item.key, "已复制 API 密钥")
                } label: {
                    Image(systemName: "doc.on.doc").font(.caption)
                }
                .buttonStyle(.plain)
            }
            HStack {
                Text("分组").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text(item.group?.name ?? "无分组").font(.caption)
            }
        }
    }

    private var endpointSection: some View {
        Section {
            row("API 端点", baseURL)
            row("OpenAI 兼容", v1URL)
            row("模型列表", v1URL + "/models")
            HStack {
                Button {
                    Task { await testLatency() }
                } label: {
                    Label(testing ? "测速中…" : "测速", systemImage: "bolt.horizontal")
                        .font(.caption)
                }
                .disabled(testing)
                Spacer()
                if let latency {
                    Text(latency).font(.caption2.monospaced()).foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("API 端点")
        } footer: {
            Text("测速会带此密钥请求一次 /v1/models，只测量延迟，不消耗额度。")
                .font(.caption2)
        }
    }

    private var claudeSection: some View {
        Section {
            codeBlock("""
export ANTHROPIC_BASE_URL="\(baseURL)"
export ANTHROPIC_AUTH_TOKEN="\(item.key)"
""", label: "Claude Code 环境变量")
        } header: {
            Text("Claude Code")
        }
    }

    private var codexSection: some View {
        Section {
            codeBlock("""
# ~/.codex/config.toml
model_provider = "sub2api"

[model_providers.sub2api]
name = "Sub2API"
base_url = "\(v1URL)"
env_key = "SUB2API_API_KEY"
wire_api = "responses"
""", label: "Codex config.toml")
            codeBlock("""
export SUB2API_API_KEY="\(item.key)"
""", label: "Codex 环境变量")
        } header: {
            Text("Codex CLI")
        }
    }

    private var geminiSection: some View {
        Section {
            codeBlock("""
export GEMINI_API_BASE_URL="\(baseURL)"
export GEMINI_API_KEY="\(item.key)"
""", label: "Gemini CLI 环境变量")
        } header: {
            Text("Gemini CLI")
        }
    }

    private var opencodeSection: some View {
        Section {
            codeBlock("""
{
  "provider": {
    "sub2api": {
      "npm": "@ai-sdk/openai-compatible",
      "options": {
        "baseURL": "\(v1URL)",
        "apiKey": "\(item.key)"
      },
      "models": { "gpt-6.1-sol": { "name": "gpt-6.1-sol" } }
    }
  }
}
""", label: "opencode.json")
        } header: {
            Text("OpenCode")
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.system(size: 10, design: .monospaced)).lineLimit(1)
            }
            Spacer()
            Button {
                copy(value, "已复制端点")
            } label: {
                Image(systemName: "doc.on.doc").font(.caption)
            }
            .buttonStyle(.plain)
        }
    }

    private func codeBlock(_ text: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label).font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Button {
                    copy(text, "已复制配置")
                } label: {
                    Label("复制", systemImage: "doc.on.doc").font(.caption2)
                }
                .buttonStyle(.plain)
            }
            Text(text)
                .font(.system(size: 10, design: .monospaced))
                .textSelection(.enabled)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.10)))
        }
    }

    private func copy(_ value: String, _ label: String) {
        UIPasteboard.general.string = value
        Haptics.success()
        copiedLabel = label
        Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if copiedLabel == label { copiedLabel = nil }
        }
    }

    private func masked(_ key: String) -> String {
        guard key.count > 12 else { return key }
        return String(key.prefix(8)) + "••••" + String(key.suffix(4))
    }

    private func testLatency() async {
        guard let url = URL(string: v1URL + "/models") else { return }
        testing = true
        defer { testing = false }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer " + item.key, forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 20
        let start = Date()
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            latency = "\(ms) ms · HTTP \(code)"
        } catch {
            latency = "失败：" + error.localizedDescription
        }
    }
}
