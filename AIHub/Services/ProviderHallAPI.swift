import Foundation

// MARK: - 供应商大厅 v2/v3 数据

struct MultiplierPoint: Identifiable {
    let id = UUID()
    let at: Date
    let rate: Double
}

struct HallImageItem: Identifiable {
    let id: String
    let previewURL: URL?
    let fullURL: URL?
    let title: String?
    let verified: Bool
}

struct LatencyPoint: Identifiable {
    let id = UUID()
    let at: Date
    let ms: Double
}

struct HallReviewItem: Identifiable {
    let publicID: String
    let stars: Double
    let comment: String
    let authorLabel: String
    let date: String
    let floor: Int
    let removed: Bool
    let reply: String?

    var id: String { publicID }
}

struct HallCommentControl {
    let canWrite: Bool
    let canReply: Bool
    let replyLimit: Int?
    let used: Int?
}

enum ProviderHallAPI {
    private static var base: String { APIClient.apiV2Prefix }

    /// 目录（628 个分组行，已按供应商聚合）+ `/groups/available` 里的
    /// 独占/订阅/图像能力/限额属性，网页卡片上那几枚标签都靠它。
    static func catalogue() async throws -> [ProviderItem] {
        try await catalogueWithAttributes().items
    }

    static func catalogueWithAttributes() async throws -> (items: [ProviderItem],
                                                          attributes: [Int64: ProviderGroupAttributes]) {
        async let catalogueTask = APIClient.shared.request(
            "GET", "/public/providers",
            query: [URLQueryItem(name: "view", value: "catalogue"),
                    URLQueryItem(name: "include_media", value: "false")],
            base: base)
        async let groupsTask: Any? = try? await APIClient.shared.request("GET", "/groups/available")

        let payload = try await catalogueTask
        let items = ProviderHallParser.providerItems(payload)

        var attributes: [Int64: ProviderGroupAttributes] = [:]
        if let rows = await groupsTask as? [[String: Any]] {
            for raw in rows {
                guard let id = ProviderHallParser.int(raw["id"]) else { continue }
                attributes[Int64(id)] = ProviderGroupAttributes(
                    isExclusive: ProviderHallParser.bool(raw["is_exclusive"]) ?? false,
                    subscriptionType: ProviderHallParser.str(raw["subscription_type"]),
                    allowImage: ProviderHallParser.bool(raw["allow_image_generation"]) ?? false,
                    imageMultiplier: ProviderHallParser.dbl(raw["image_rate_multiplier"]),
                    dailyLimitUsd: ProviderHallParser.dbl(raw["daily_limit_usd"]),
                    monthlyLimitUsd: ProviderHallParser.dbl(raw["monthly_limit_usd"]))
            }
        }
        return (items, attributes)
    }

    /// 倍率历史：`{points:[{at, rate, pricing_mode, …}]}`。
    static func multiplierHistory(groupID: Int64) async throws -> [MultiplierPoint] {
        let payload = try await APIClient.shared.request(
            "GET", "/public/providers/\(groupID)/multiplier-history", base: base)
        guard let data = payload as? [String: Any],
              let points = data["points"] as? [[String: Any]] else { return [] }
        return points.compactMap { point in
            guard let raw = ProviderHallParser.str(point["at"]),
                  let date = DateParser.parse(raw),
                  let rate = ProviderHallParser.dbl(point["rate"]) else { return nil }
            return MultiplierPoint(at: date, rate: rate)
        }
    }

    /// 探针生成的图片墙：`{items:[{id, presentation:{image:{url,preview_url,title}}}]}`。
    static func images(groupID: Int64) async throws -> [HallImageItem] {
        let payload = try await APIClient.shared.request(
            "GET", "/public/providers/\(groupID)/images", base: base)
        guard let data = payload as? [String: Any],
              let items = data["items"] as? [[String: Any]] else { return [] }
        return items.compactMap { item in
            guard let presentation = item["presentation"] as? [String: Any],
                  let image = presentation["image"] as? [String: Any] else { return nil }
            let title: String? = {
                if let dict = image["title"] as? [String: Any] {
                    return ProviderHallParser.str(dict["zh"]) ?? ProviderHallParser.str(dict["en"])
                }
                return ProviderHallParser.str(image["title"])
            }()
            return HallImageItem(id: ProviderHallParser.str(item["id"]) ?? UUID().uuidString,
                                 previewURL: absolute(ProviderHallParser.str(image["preview_url"])),
                                 fullURL: absolute(ProviderHallParser.str(image["url"])),
                                 title: title,
                                 verified: ProviderHallParser.str(item["verification"]) == "passed")
        }
    }

    /// 24 小时延迟序列：`items[0].user_latency[{at, avg_ttft_ms, has_data}]`。
    static func latency(groupID: Int64, range: String = "24h") async throws -> [LatencyPoint] {
        let payload = try await APIClient.shared.request(
            "GET", "/public/providers/series",
            query: [URLQueryItem(name: "range", value: range),
                    URLQueryItem(name: "group_ids", value: String(groupID))],
            base: base)
        guard let data = payload as? [String: Any],
              let items = data["items"] as? [[String: Any]],
              let first = items.first,
              let points = first["user_latency"] as? [[String: Any]] else { return [] }
        return points.compactMap { point in
            guard ProviderHallParser.bool(point["has_data"]) == true,
                  let raw = ProviderHallParser.str(point["at"]),
                  let date = DateParser.parse(raw),
                  let ms = ProviderHallParser.dbl(point["avg_ttft_ms"]), ms > 0 else { return nil }
            return LatencyPoint(at: date, ms: ms)
        }
    }

    /// 评价列表：`{items:[{public_id, stars, comment, author_label, date, floor_number, reply}]}`。
    static func reviews(groupID: Int64, page: Int = 1, pageSize: Int = 20) async throws -> (items: [HallReviewItem], total: Int) {
        let payload = try await APIClient.shared.request(
            "GET", "/public/providers/groups/\(groupID)/reviews",
            query: [URLQueryItem(name: "page", value: String(page)),
                    URLQueryItem(name: "page_size", value: String(pageSize))],
            base: base)
        guard let data = payload as? [String: Any] else { return ([], 0) }
        let rawItems = data["items"] as? [[String: Any]] ?? []
        let items = rawItems.map { raw -> HallReviewItem in
            HallReviewItem(publicID: ProviderHallParser.str(raw["public_id"]) ?? UUID().uuidString,
                           stars: ProviderHallParser.dbl(raw["stars"]) ?? 0,
                           comment: ProviderHallParser.str(raw["comment"]) ?? "",
                           authorLabel: ProviderHallParser.str(raw["author_label"]) ?? "***",
                           date: ProviderHallParser.str(raw["date"]) ?? "",
                           floor: ProviderHallParser.int(raw["floor_number"]) ?? 0,
                           removed: ProviderHallParser.bool(raw["removed"]) ?? false,
                           reply: ProviderHallParser.str(raw["reply"]))
        }
        let total = ProviderHallParser.int(data["total"]) ?? items.count
        return (items, total)
    }

    /// 我在这条分组下的评价（没有就返回 nil）。
    static func myReview(groupID: Int64) async -> (stars: Double, comment: String, revision: Int?)? {
        do {
            let payload = try await APIClient.shared.request(
                "GET", "/provider-hall/groups/\(groupID)/review", base: base)
            guard let data = payload as? [String: Any] else { return nil }
            let stars = ProviderHallParser.dbl(data["stars"])
            guard let stars = stars, stars > 0 else { return nil }
            return (stars,
                    ProviderHallParser.str(data["comment"]) ?? "",
                    ProviderHallParser.int(data["comment_revision"]))
        } catch {
            return nil
        }
    }

    /// 提交/更新我的评价：`PUT /provider-hall/groups/:id/review {stars, comment, comment_revision}`。
    static func submitReview(groupID: Int64, stars: Double, comment: String?, revision: Int?) async throws {
        var body: [String: Any] = ["stars": stars]
        if let comment = comment { body["comment"] = comment }
        if let revision = revision { body["comment_revision"] = revision }
        _ = try await APIClient.shared.request("PUT", "/provider-hall/groups/\(groupID)/review",
                                               body: body, base: base)
    }

    /// 评论权限（写评/回复门槛）。接口在部分部署上未开放，失败即视为无限制。
    static func commentControl(groupID: Int64) async -> HallCommentControl? {
        do {
            let payload = try await APIClient.shared.request(
                "GET", "/provider-hall/groups/\(groupID)/comment-controls", base: base)
            guard let data = payload as? [String: Any] else { return nil }
            return HallCommentControl(canWrite: ProviderHallParser.bool(data["can_write"]) ?? true,
                                      canReply: ProviderHallParser.bool(data["can_reply"]) ?? false,
                                      replyLimit: ProviderHallParser.int(data["reply_limit"]),
                                      used: ProviderHallParser.int(data["used"]))
        } catch {
            return nil
        }
    }

    private static func absolute(_ raw: String?) -> URL? {
        guard let raw = raw, !raw.isEmpty else { return nil }
        if raw.hasPrefix("http") { return URL(string: raw) }
        return URL(string: APIClient.siteBaseURL.absoluteString + raw)
    }
}