import Foundation

// MARK: - 批量时序（大厅卡片一次拿到所有可见分组的曲线）

extension ProviderHallAPI {
    /// `/public/providers/series?range=&group_ids=a,b,c` —— 一次取多个分组。
    static func batchSeries(groupIDs: [Int64], range: String) async throws -> [Int64: GroupSeries] {
        guard !groupIDs.isEmpty else { return [:] }
        let payload = try await APIClient.shared.request(
            "GET", "/public/providers/series",
            query: [URLQueryItem(name: "range", value: range),
                    URLQueryItem(name: "group_ids", value: groupIDs.map(String.init).joined(separator: ","))],
            base: apiV2)
        guard let data = payload as? [String: Any],
              let items = data["items"] as? [[String: Any]] else { return [:] }
        var result: [Int64: GroupSeries] = [:]
        for item in items {
            guard let rawID = ProviderHallParser.int(item["group_id"]) else { continue }
            result[Int64(rawID)] = ProviderHallParser.series(from: item,
                                                              range: ProviderHallParser.str(data["range"]) ?? range,
                                                              generatedAt: ProviderHallParser.str(data["generated_at"]))
        }
        return result
    }
}

// MARK: - 分组黑名单（服务器侧，上限 200）

enum ProviderHallBlacklist {
    struct Entry: Decodable, Identifiable {
        let groupID: Int64
        let name: String?
        let code: String?
        let platform: String?
        let blockedAt: String?
        let directoryEligible: Bool?
        let isDeleted: Bool?

        var id: Int64 { groupID }

        enum CodingKeys: String, CodingKey {
            case name, code, platform
            case groupID = "group_id"
            case blockedAt = "blocked_at"
            case directoryEligible = "directory_eligible"
            case isDeleted = "is_deleted"
        }
    }

    struct ListPayload: Decodable {
        let items: [Entry]
        let total: Int
        let limit: Int
    }

    static func list() async throws -> ListPayload {
        try await APIClient.shared.get(ListPayload.self, path: "/provider-hall/blacklist")
    }

    @discardableResult
    static func block(_ groupID: Int64) async throws -> Entry {
        let payload = try await APIClient.shared.request("PUT", "/provider-hall/blacklist/\(groupID)")
        guard let dict = payload as? [String: Any] else {
            throw APIError.server(code: -1, message: "拉黑结果无法解析", reason: nil)
        }
        let data = try JSONSerialization.data(withJSONObject: dict)
        return try JSONDecoder().decode(Entry.self, from: data)
    }

    static func unblock(_ groupID: Int64) async throws {
        _ = try await APIClient.shared.request("DELETE", "/provider-hall/blacklist/\(groupID)")
    }
}

// MARK: - 分组测试（真实调用，按用量计费）

struct GroupTestOptions: Decodable {
    struct Template: Decodable, Identifiable {
        let title: String
        let content: String
        var id: String { title }
    }

    struct Limits: Decodable {
        let inputCharacters: Int?
        let outputTokens: Int?

        enum CodingKeys: String, CodingKey {
            case inputCharacters = "input_characters"
            case outputTokens = "output_tokens"
        }
    }

    let groupID: Int64
    let platform: String?
    let protocolName: String?
    let models: [String]
    let defaultModel: String?
    let custom: Bool
    let templates: [Template]
    let limit: Limits?
    let revision: String

    enum CodingKeys: String, CodingKey {
        case models, custom, templates, limit, revision, platform
        case groupID = "group_id"
        case protocolName = "protocol"
        case defaultModel = "default_model"
    }

    var isImage: Bool { protocolName == "images" }
}

enum GroupTestEvent {
    case text(String)
    case image(url: String?, size: String?)
    case usage(label: String?)
    case done
    case failure(String)
}

enum ProviderGroupTests {
    /// 当前账号可测试的分组集合。
    static func availableGroupIDs() async throws -> Set<Int64> {
        struct Payload: Decodable {
            let groupIDs: [Int64]
            enum CodingKeys: String, CodingKey { case groupIDs = "group_ids" }
        }
        let payload = try await APIClient.shared.get(Payload.self, path: "/provider-hall/group-tests")
        return Set(payload.groupIDs)
    }

    /// 测试配置：模型、协议、模板、字符上限、revision。
    static func options(groupID: Int64) async throws -> GroupTestOptions {
        try await APIClient.shared.get(GroupTestOptions.self, path: "/provider-hall/groups/\(groupID)/test")
    }

    /// 发起真实测试，NDJSON 流逐行回调。`template` 与 `prompt` 二选一。
    static func run(groupID: Int64,
                    model: String,
                    revision: String,
                    prompt: String?,
                    templateIndex: Int?,
                    width: Int?,
                    height: Int?,
                    onEvent: @escaping (GroupTestEvent) -> Void) async throws {
        guard let token = TokenStore.shared.accessToken, !token.isEmpty else {
            throw APIError.server(code: 401, message: "请重新登录后再测试", reason: nil)
        }
        let urlString = APIClient.apiPrefix + "/provider-hall/groups/\(groupID)/test"
        guard let url = URL(string: urlString) else {
            throw APIError.server(code: -1, message: "测试地址无效", reason: nil)
        }

        var body: [String: Any] = ["model": model, "revision": revision]
        if let prompt = prompt, !prompt.isEmpty {
            body["prompt"] = prompt
        } else if let index = templateIndex {
            body["template"] = index
        }
        if let width = width { body["width"] = width }
        if let height = height { body["height"] = height }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(APIClient.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(UUID().uuidString, forHTTPHeaderField: "Idempotency-Key")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw APIError.server(code: -1, message: "测试响应无效", reason: nil)
        }
        guard http.statusCode == 200 else {
            var raw = ""
            for try await line in bytes.lines { raw += line }
            let lowered = raw.lowercased()
            if lowered.contains("hall_test_busy") { throw APIError.server(code: 409, message: "已有测试在跑，稍后再试", reason: nil) }
            if lowered.contains("hall_test_changed") { throw APIError.server(code: 409, message: "分组或设置已变更，请重新加载", reason: nil) }
            if lowered.contains("hall_test_unavailable") { throw APIError.server(code: 503, message: "分组暂不可测试", reason: nil) }
            if http.statusCode == 401 || http.statusCode == 403 { throw APIError.sessionExpired }
            throw APIError.server(code: http.statusCode,
                                  message: raw.isEmpty ? "测试失败（\(http.statusCode)）" : String(raw.prefix(200)),
                                  reason: nil)
        }

        for try await line in bytes.lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  let data = trimmed.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            let type = (object["type"] as? String) ?? ""

            switch type {
            case "delta", "content", "text", "message":
                if let text = (object["delta"] as? String)
                    ?? (object["text"] as? String)
                    ?? (object["content"] as? String) {
                    onEvent(.text(text))
                }
            case "image", "images":
                let url = (object["url"] as? String)
                    ?? ((object["image"] as? [String: Any])?["url"] as? String)
                let size = (object["size"] as? String) ?? (object["returned_size"] as? String)
                onEvent(.image(url: url, size: size))
            case "usage":
                onEvent(.usage(label: (object["label"] as? String) ?? (object["usage_label"] as? String)))
            case "error":
                let code = (object["code"] as? String) ?? (object["reason"] as? String) ?? "unavailable"
                onEvent(.failure(code))
            case "done":
                onEvent(.done)
                return
            default:
                if let text = object["delta"] as? String { onEvent(.text(text)) }
            }
        }
        onEvent(.done)
    }
}
