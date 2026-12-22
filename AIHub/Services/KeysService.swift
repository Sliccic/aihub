import Foundation

/// 网页「API 密钥」页全部请求：列表 / 详情 / 创建 / 编辑 / 删除 / 换组 / 启停 /
/// 重置额度 / 重置速率限制用量 / 批量编辑 / 可用分组。
/// 站点把这些动作都挂在 `/keys` 上：PUT 是整体更新，PATCH 只用于带故障转移字段时，
/// 重置额度用 `{"reset_quota":true}`，重置速率用量用 `{"reset_rate_limit_usage":true}`。
enum KeysService {
    private static var client: APIClient { APIClient.shared }

    static func list(page: Int = 1, pageSize: Int = 20) async throws -> PaginatedKeys {
        try await client.get(PaginatedKeys.self, path: "/keys",
                             query: [URLQueryItem(name: "page", value: String(page)),
                                     URLQueryItem(name: "page_size", value: String(pageSize))])
    }

    static func detail(id: Int64) async throws -> APIKeyItem {
        try await client.get(APIKeyItem.self, path: "/keys/\(id)")
    }

    static func create(_ body: [String: Any]) async throws -> APIKeyItem {
        let payload = try await client.request("POST", "/keys", body: body)
        return try APIClient.decode(APIKeyItem.self, from: payload)
    }

    /// 带故障转移字段时站点走 PATCH，其余走 PUT；这里两种都试一遍，语义一致。
    static func update(id: Int64, _ body: [String: Any]) async throws -> APIKeyItem {
        do {
            let payload = try await client.request("PUT", "/keys/\(id)", body: body)
            return try APIClient.decode(APIKeyItem.self, from: payload)
        } catch {
            let payload = try await client.request("PATCH", "/keys/\(id)", body: body)
            return try APIClient.decode(APIKeyItem.self, from: payload)
        }
    }

    static func delete(id: Int64) async throws {
        _ = try await client.request("DELETE", "/keys/\(id)")
    }

    static func setGroup(id: Int64, groupID: Int64?) async throws -> APIKeyItem {
        if let groupID {
            let payload = try await client.request("PUT", "/keys/\(id)/group", body: ["group_id": groupID])
            return try APIClient.decode(APIKeyItem.self, from: payload)
        }
        return try await update(id: id, ["group_id": NSNull()])
    }

    static func setStatus(id: Int64, status: String) async throws -> APIKeyItem {
        try await update(id: id, ["status": status])
    }

    static func resetQuota(id: Int64) async throws -> APIKeyItem {
        try await update(id: id, ["reset_quota": true])
    }

    static func resetRateLimit(id: Int64) async throws -> APIKeyItem {
        try await update(id: id, ["reset_rate_limit_usage": true])
    }

    /// 站点没有批量接口，前端就是每 5 个一组并发调 PUT。
    static func bulkUpdate(ids: [Int64], body: [String: Any]) async -> (succeeded: [Int64], failures: [(Int64, String)]) {
        var succeeded: [Int64] = []
        var failures: [(Int64, String)] = []
        let unique = Array(Set(ids))
        var index = 0
        while index < unique.count {
            let chunk = Array(unique[index..<min(index + 5, unique.count)])
            await withTaskGroup(of: (Int64, String?).self) { group in
                for id in chunk {
                    group.addTask {
                        do {
                            _ = try await update(id: id, body)
                            return (id, nil)
                        } catch {
                            return (id, error.localizedDescription)
                        }
                    }
                }
                for await result in group {
                    if let message = result.1 {
                        failures.append((result.0, message))
                    } else {
                        succeeded.append(result.0)
                    }
                }
            }
            index += 5
        }
        return (succeeded, failures)
    }

    static func groups() async throws -> [KeyGroupOption] {
        try await client.get([KeyGroupOption].self, path: "/groups/available",
                             query: [URLQueryItem(name: "include_failover_destinations", value: "true")])
    }
}
