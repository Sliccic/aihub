import Foundation

enum MessageRole: String, Codable {
    case system
    case user
    case assistant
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
        self.updatedAt = updatedAt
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

struct AppSettings: Codable, Equatable {
    var activeProfileID: UUID?
    var defaultModel: String = "gpt-4o-mini"
    var temperature: Double = 0.7
    var maxContextMessages: Int = 20
    var endpoints: [EndpointPreset] = EndpointPreset.defaults
    var cachedModels: [String] = []
}
