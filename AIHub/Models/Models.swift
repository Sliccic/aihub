import Foundation
import SwiftUI

enum MessageRole: String, Codable {
    case system
    case user
    case assistant
}

enum AppThemeMode: String, Codable, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色模式"
        case .dark: return "深色模式"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

struct ChatMessage: Identifiable, Codable, Equatable {
    let id: UUID
    let role: MessageRole
    var content: String
    var reasoning: String?
    let createdAt: Date
    var model: String?
    var isError: Bool

    init(
        id: UUID = UUID(),
        role: MessageRole,
        content: String,
        reasoning: String? = nil,
        createdAt: Date = Date(),
        model: String? = nil,
        isError: Bool = false
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.reasoning = reasoning
        self.createdAt = createdAt
        self.model = model
        self.isError = isError
    }
}

struct ChatSession: Identifiable, Codable, Equatable {
    let id: UUID
    var title: String
    var model: String
    var systemPrompt: String
    var messages: [ChatMessage]
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        title: String = "新对话",
        model: String = "gpt-4o-mini",
        systemPrompt: String = "",
        messages: [ChatMessage] = [],
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.model = model
        self.systemPrompt = systemPrompt
        self.messages = messages
        self.updatedAt = Date()
    }

    func exportMarkdown() -> String {
        var lines: [String] = ["# \(title)", "", "- 模型：`\(model)`"]
        if !systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines.append("- 系统提示词：\(systemPrompt)")
        }
        lines.append("")
        for msg in messages {
            let roleTitle = msg.role == .user ? "## 用户" : "## 助手"
            lines.append(roleTitle)
            lines.append(msg.content)
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }
}

struct EndpointPreset: Identifiable, Codable, Equatable, Hashable {
    let id: UUID
    var name: String
    var baseURL: String

    init(id: UUID = UUID(), name: String, baseURL: String) {
        self.id = id
        self.name = name
        self.baseURL = baseURL
    }

    static let defaults: [EndpointPreset] = [
        EndpointPreset(name: "优化端点 (aihub.dog)", baseURL: "https://aihub.dog"),
        EndpointPreset(name: "主站端点 (aihub.top)", baseURL: "https://aihub.top")
    ]
}

struct APIKeyProfile: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var baseURL: String
    var maskedKey: String
    var createdAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        baseURL: String,
        maskedKey: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.baseURL = baseURL
        self.maskedKey = maskedKey
        self.createdAt = createdAt
    }

    static func mask(_ rawKey: String) -> String {
        let trimmed = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 12 else {
            return String(repeating: "•", count: max(trimmed.count, 4))
        }
        return "\(trimmed.prefix(6))••••\(trimmed.suffix(4))"
    }
}

struct UsageLogEntry: Identifiable, Codable, Equatable {
    let id: UUID
    let timestamp: Date
    let endpoint: String
    let model: String
    let promptChars: Int
    let completionChars: Int
    let latencyMs: Int
    let statusCode: Int
    let succeeded: Bool
    let errorMessage: String?

    init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        endpoint: String,
        model: String,
        promptChars: Int,
        completionChars: Int,
        latencyMs: Int,
        statusCode: Int,
        succeeded: Bool,
        errorMessage: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.endpoint = endpoint
        self.model = model
        self.promptChars = promptChars
        self.completionChars = completionChars
        self.latencyMs = latencyMs
        self.statusCode = statusCode
        self.succeeded = succeeded
        self.errorMessage = errorMessage
    }

    var estimatedTokens: Int {
        max(1, (promptChars + completionChars) / 3)
    }
}

struct PromptPreset: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let subtitle: String
    let icon: String
    let systemPrompt: String

    static let defaults: [PromptPreset] = [
        PromptPreset(
            title: "全能助手",
            subtitle: "清晰、直接的高效回答",
            icon: "sparkles",
            systemPrompt: "你是一个专业、严谨且高效的 AI 助手，请使用简体中文直接给出重点结论和可执行建议。"
        ),
        PromptPreset(
            title: "Swift / iOS 专家",
            subtitle: "SwiftUI、并发、Xcode 排错",
            icon: "swift",
            systemPrompt: "你是一名资深 iOS/SwiftUI 架构师。提供代码时请遵循 Swift 现代并发与 SwiftUI 最佳实践，尽量给出完整可编译的片段。"
        ),
        PromptPreset(
            title: "中英专业翻译",
            subtitle: "信达雅对照与技术术语保留",
            icon: "character.book.closed",
            systemPrompt: "你是一名中英双语专业翻译。请准确传达原意，保留代码与专有名词，输出自然流畅的译文。"
        ),
        PromptPreset(
            title: "代码审查与重构",
            subtitle: "定位潜在 Bug 与性能瓶颈",
            icon: "ladybug",
            systemPrompt: "请对用户提供的代码进行严格审查，按严重程度列出边界问题、安全隐患及精简重构方案。"
        ),
        PromptPreset(
            title: "文档提炼总结",
            subtitle: "结构化要点与行动清单",
            icon: "doc.text.magnifyingglass",
            systemPrompt: "请将输入内容提炼为：1）核心摘要；2）关键要点；3）待办行动项，使用简洁条目输出。"
        )
    ]
}

struct AppSettings: Codable, Equatable {
    var activeProfileID: UUID?
    var defaultModel: String = "gpt-4o-mini"
    var temperature: Double = 0.7
    var maxContextMessages: Int = 20
    var endpoints: [EndpointPreset] = EndpointPreset.defaults
    var cachedModels: [String] = []
    var favoriteModels: [String] = ["gpt-4o", "claude-sonnet-4-20250514", "deepseek-chat"]
    var themeMode: AppThemeMode = .system
}
