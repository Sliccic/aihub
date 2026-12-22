import Foundation

// MARK: - 供应商大厅（/providers）
//
// 线上 `/api/v2/public/providers?view=catalogue` 返回的是**目录压缩格式**：
//
//   { "catalogue_version": 1,
//     "catalogue_values": [ ...共享值池(3919 项)... ],
//     "items": [ { "group_id": 634, "platform": "openai",
//                  "public_detail": 812, "catalogue_refs": {"public_detail": 812},
//                  "catalogue_models": {"gpt-6.1-sol": 1203}, ... } ] }
//
// —— items 的每一行就是一个**分组**（628 行），字段值是 `catalogue_values`
// 的下标。这里做和前端 `Un()` 一样的还原，再按真实字段读出来：
//   public_detail（供应商展示名）、rate_multiplier（倍率）、available、
//   reputation.stars、model_cards[]/group_models[]（模型与单价）、
//   user_latency_ms、success_rates。

struct ProviderItem: Identifiable {
    let id: String
    let name: String
    let platform: String
    let groups: [ProviderGroupRow]

    var bestMultiplier: Double {
        groups.compactMap { $0.multiplier }.min() ?? .infinity
    }

    var bestStars: Double? {
        groups.compactMap { $0.stars }.max()
    }

    var isAvailable: Bool { groups.contains { $0.available } }

    var bestSuccessRate: Double? {
        groups.compactMap { $0.successRate }.max()
    }

    var bestTps: Double? {
        groups.compactMap { $0.tps }.max()
    }

    var bestTtftMs: Int? {
        groups.compactMap { $0.ttftMs }.min()
    }

    var modelCount: Int {
        Set(groups.flatMap { $0.models.map(\.model) }).count
    }

    var inputPriceRange: (min: Double, max: Double)? {
        let lows = groups.compactMap { $0.inputPriceRange?.min }
        let highs = groups.compactMap { $0.inputPriceRange?.max }
        guard let low = lows.min(), let high = highs.max() else { return nil }
        return (low, high)
    }

    /// 6×6 检测网格的绿点占比（网页的「网格通过率」）。
    var gridPassedRatio: Double? {
        guard let grid = combinedGrid, !grid.isEmpty else { return nil }
        let cells = Array(grid)
        let filled = cells.filter { "ygr".contains($0) }.count
        guard filled > 0 else { return nil }
        let green = cells.filter { $0 == "y" || $0 == "g" }.count
        return Double(green) / Double(filled)
    }

    var gridCellCount: Int { combinedGrid?.count ?? 0 }

    var outputPriceRange: (min: Double, max: Double)? {
        let lows = groups.compactMap { $0.outputPriceRange?.min }
        let highs = groups.compactMap { $0.outputPriceRange?.max }
        guard let low = lows.min(), let high = highs.max() else { return nil }
        return (low, high)
    }

    var allWarnings: [String] {
        Array(Set(groups.flatMap { $0.warnings })).sorted()
    }

    var bestPopularityRank: Int? {
        groups.compactMap { $0.popularityRank }.min()
    }

    var supportsImage: Bool {
        groups.contains { $0.models.contains { $0.isImage } }
    }
}

struct ProviderGroupRow: Identifiable {
    let id: Int64
    let code: String
    let providerName: String
    let platform: String
    let multiplier: Double?
    let available: Bool
    let stars: Double?
    let latencyMs: Int?
    let successRate: Double?
    let models: [GroupModelRow]

    /// 网页卡片上那一排指标，全部来自 catalogue 里已经有的字段。
    let sla: Double?
    let tps: Double?
    let cacheHitRate: String?
    let ttftMs: Int?
    let avgLatencyMs: Int?
    let rankScores: [String: Double]
    let warnings: [String]
    let popularityRank: Int?
    let popularityTotal: Int?

    /// 详情卡片上网页展示的那些字段。
    let detail: String?
    let reviewCount: Int
    let ratingBands: [Int]
    let detectionState: String?
    let detectionResultID: Int?
    let detectionAttempt: Int?
    let combinedGrid: String?
    let effectiveMultiplier: Double?
    let effectiveMultiplierReady: Bool
    let probeState: String?
    let lastProbedAt: String?
    let longContextEnabled: Bool
    let probeModel: String?
    let fallbackEnabled: Bool

    var displayName: String { code.isEmpty ? "分组 #\(id)" : code }

    var inputPriceRange: (min: Double, max: Double)? {
        let values = models.compactMap { $0.inputPerMillion }
        guard let low = values.min(), let high = values.max() else { return nil }
        return (low, high)
    }

    var outputPriceRange: (min: Double, max: Double)? {
        let values = models.compactMap { $0.outputPerMillion }
        guard let low = values.min(), let high = values.max() else { return nil }
        return (low, high)
    }
}

/// `/groups/available` 里跟分组绑定的展示属性（独占 / 订阅类型 / 图像能力 / 限额）。
struct ProviderGroupAttributes {
    let isExclusive: Bool
    let subscriptionType: String?
    let allowImage: Bool
    let imageMultiplier: Double?
    let dailyLimitUsd: Double?
    let monthlyLimitUsd: Double?
}

struct GroupModelRow: Identifiable {
    let id: String
    let model: String
    let alias: String?
    let inputPerMillion: Double?
    let outputPerMillion: Double?
    let health: String?
    let isImage: Bool
}

enum ProviderHallParser {
    static func providerItems(_ payload: Any) -> [ProviderItem] {
        guard let root = payload as? [String: Any] else { return [] }
        let values = root["catalogue_values"] as? [Any] ?? []
        let rawItems = root["items"] as? [[String: Any]] ?? []

        var grouped: [String: (platform: String, rows: [ProviderGroupRow])] = [:]
        var order: [String] = []

        for raw in rawItems {
            let resolved = resolve(raw, values: values)
            guard let row = groupRow(resolved) else { continue }
            if grouped[row.providerName] == nil {
                grouped[row.providerName] = (row.platform, [])
                order.append(row.providerName)
            }
            grouped[row.providerName]?.rows.append(row)
        }

        return order.compactMap { name in
            guard let entry = grouped[name], !entry.rows.isEmpty else { return nil }
            return ProviderItem(id: name,
                                name: name,
                                platform: entry.platform,
                                groups: entry.rows.sorted { $0.id < $1.id })
        }
    }

    private static func resolve(_ item: [String: Any], values: [Any]) -> [String: Any] {
        var dict = item
        if let refs = item["catalogue_refs"] as? [String: Any] {
            for (key, rawIndex) in refs {
                guard let index = int(rawIndex), index >= 0, index < values.count else { continue }
                dict[key] = values[index]
            }
        }
        if let models = item["catalogue_models"] as? [String: Any] {
            var summary: [String: Any] = [:]
            for (key, rawIndex) in models {
                guard let index = int(rawIndex), index >= 0, index < values.count else { continue }
                summary[key] = values[index]
            }
            dict["summary_models"] = summary
        }
        return dict
    }

    private static func groupRow(_ dict: [String: Any]) -> ProviderGroupRow? {
        guard let groupID = int(dict["group_id"]) else { return nil }
        let code = str(dict["code"]) ?? ""
        let detail = str(dict["public_detail"]) ?? str(dict["name"]) ?? code
        let providerName = detail.isEmpty ? (code.isEmpty ? "分组 #\(groupID)" : code) : detail
        let platform = str(dict["platform"]) ?? ""
        let reputation = dict["reputation"] as? [String: Any]
        let success = dict["success_rates"]

        let badges = dict["badges"] as? [String: Any]
        let popularity = badges?["popularity"] as? [String: Any]
        let warningRows = badges?["warnings"] as? [[String: Any]] ?? []
        let warnings = warningRows
            .filter { (str($0["status"]) ?? "healthy") != "healthy" }
            .compactMap { str($0["id"]) }

        var scores: [String: Double] = [:]
        if let rawScores = dict["ranking_scores"] as? [String: Any] {
            for (key, value) in rawScores {
                if let parsed = dbl(value) { scores[key] = parsed }
            }
        }

        return ProviderGroupRow(id: Int64(groupID),
                                code: code,
                                providerName: providerName,
                                platform: platform,
                                multiplier: dbl(dict["rate_multiplier"]),
                                available: bool(dict["available"]) ?? true,
                                stars: reputation.flatMap { dbl($0["stars"]) },
                                latencyMs: int(dict["user_latency_ms"]) ?? int(dict["probe_ttft_ms"]),
                                successRate: successRate(success),
                                models: models(dict),
                                sla: dbl(dict["sla"]),
                                tps: dbl(dict["output_tps"]),
                                cacheHitRate: str(dict["cache_hit_rate"]),
                                ttftMs: int(dict["probe_ttft_ms"]),
                                avgLatencyMs: int(dict["user_latency_ms"]),
                                rankScores: scores,
                                warnings: warnings,
                                popularityRank: popularity.flatMap { int($0["rank"]) },
                                popularityTotal: popularity.flatMap { int($0["groups"]) },
                                detail: str(dict["public_detail"]),
                                reviewCount: reviewCount(reputation),
                                ratingBands: ratingBands(reputation),
                                detectionState: detectionState(dict),
                                detectionResultID: detectionResultID(dict),
                                detectionAttempt: detectionAttempt(dict),
                                combinedGrid: str(dict["combined_grid"]),
                                effectiveMultiplier: dbl(dict["effective_multiplier"]),
                                effectiveMultiplierReady: bool(dict["effective_multiplier_ready"]) ?? false,
                                probeState: str(dict["probe_state"]),
                                lastProbedAt: str(dict["last_probed_at"]),
                                longContextEnabled: bool(dict["long_context_pricing_enabled"]) ?? false,
                                probeModel: hallProbeModel(dict),
                                fallbackEnabled: bool((dict["hall_metrics"] as? [String: Any])?["automatic_failover_enabled"]) ?? false)
    }

    private static func hallProbeModel(_ dict: [String: Any]) -> String? {
        guard let metrics = dict["hall_metrics"] as? [String: Any],
              let probe = metrics["probe"] as? [String: Any] else { return nil }
        return str(probe["model"])
    }

    /// `reputation.rating_bands[{votes, share}]` 的票数合计就是评价条数。
    private static func reviewCount(_ reputation: [String: Any]?) -> Int {
        guard let bands = reputation?["rating_bands"] as? [[String: Any]] else { return 0 }
        return bands.reduce(0) { $0 + (int($1["votes"]) ?? 0) }
    }

    private static func ratingBands(_ reputation: [String: Any]?) -> [Int] {
        guard let bands = reputation?["rating_bands"] as? [[String: Any]] else { return [] }
        return bands.map { int($0["votes"]) ?? 0 }
    }

    /// 网页「模型检测结果：检测通过 / 编号 N」。
    private static func detectionState(_ dict: [String: Any]) -> String? {
        guard let detection = dict["model_detection"] as? [String: Any] else { return nil }
        if let stages = detection["stages"] as? [String: Any],
           let text = stages["text"] as? [String: Any],
           let published = str(text["published_state"]) {
            return published
        }
        return str(detection["status"])
    }

    private static func detectionResultID(_ dict: [String: Any]) -> Int? {
        guard let detection = dict["model_detection"] as? [String: Any],
              let presentation = detection["presentation"] as? [String: Any] else { return nil }
        return int(presentation["result_id"])
    }

    private static func detectionAttempt(_ dict: [String: Any]) -> Int? {
        guard let detection = dict["model_detection"] as? [String: Any],
              let stages = detection["stages"] as? [String: Any],
              let text = stages["text"] as? [String: Any] else { return nil }
        return int(text["attempt"])
    }

    private static func models(_ dict: [String: Any]) -> [GroupModelRow] {
        var rows: [GroupModelRow] = []
        var seen: Set<String> = []

        if let cards = dict["model_cards"] as? [[String: Any]] {
            for card in cards {
                let model = str(card["model"]) ?? str(card["alias"]) ?? ""
                guard !model.isEmpty, !seen.contains(model) else { continue }
                seen.insert(model)
                let price = card["price"] as? [String: Any]
                rows.append(GroupModelRow(id: model,
                                          model: model,
                                          alias: str(card["alias"]),
                                          inputPerMillion: price.flatMap { dbl($0["input_per_million"]) },
                                          outputPerMillion: price.flatMap { dbl($0["output_per_million"]) },
                                          health: str(card["health"]),
                                          isImage: bool(card["image"]) ?? false))
            }
        }

        if let groupModels = dict["group_models"] as? [[String: Any]] {
            for item in groupModels {
                let model = str(item["model"]) ?? ""
                guard !model.isEmpty, !seen.contains(model) else { continue }
                seen.insert(model)
                let price = item["price"] as? [String: Any]
                rows.append(GroupModelRow(id: model,
                                          model: model,
                                          alias: nil,
                                          inputPerMillion: price.flatMap { dbl($0["input_per_million"]) },
                                          outputPerMillion: price.flatMap { dbl($0["output_per_million"]) },
                                          health: nil,
                                          isImage: false))
            }
        }

        return rows.sorted { $0.model < $1.model }
    }

    private static func successRate(_ raw: Any?) -> Double? {
        if let value = raw as? Double { return normalizeRate(value) }
        if let dict = raw as? [String: Any] {
            for key in ["1h", "24h", "7d", "overall"] {
                if let value = dbl(dict[key]) { return normalizeRate(value) }
            }
        }
        return nil
    }

    private static func normalizeRate(_ value: Double) -> Double {
        value > 1 ? value / 100 : value
    }

    /// 一个 series item → GroupSeries（样本实线 + 探测虚线）。
    static func series(from item: [String: Any], range: String, generatedAt: String?) -> GroupSeries {
        let samples: [LatencyPoint] = (item["user_latency"] as? [[String: Any]] ?? []).compactMap { point in
            guard bool(point["has_data"]) == true,
                  let raw = str(point["at"]),
                  let date = DateParser.parse(raw) else { return nil }
            let ms = dbl(point["latency_ms"])
                ?? dbl(point["trimmed_avg_ttft_ms"])
                ?? dbl(point["avg_ttft_ms"])
            guard let value = ms, value > 0 else { return nil }
            return LatencyPoint(at: date, ms: value)
        }

        let probes: [LatencyPoint] = (item["probe_e2e_buckets"] as? [[String: Any]] ?? []).compactMap { bucket in
            guard bool(bucket["has_observation"]) != false,
                  let raw = str(bucket["bucket_start"]),
                  let date = DateParser.parse(raw),
                  let ms = dbl(bucket["e2e_ttft_ms"]), ms > 0 else { return nil }
            return LatencyPoint(at: date.addingTimeInterval(420), ms: ms)
        }

        let metrics = item["hall_metrics"] as? [String: Any]
        let probeMeta = metrics?["probe"] as? [String: Any]

        let last = (item["probe_e2e_buckets"] as? [[String: Any]] ?? [])
            .filter { bool($0["has_observation"]) == true }
            .max { (str($0["probed_at"]) ?? "") < (str($1["probed_at"]) ?? "") }

        return GroupSeries(range: range,
                           samples: samples.sorted { $0.at < $1.at },
                           probes: probes.sorted { $0.at < $1.at },
                           latestProbeAt: str(last?["probed_at"]),
                           latestProbeStatus: str(last?["status"]),
                           probeModel: str(probeMeta?["model"]),
                           generatedAt: generatedAt)
    }

    // MARK: 值提取

    static func str(_ raw: Any?) -> String? {
        if let value = raw as? String, !value.isEmpty { return value }
        if let value = raw as? NSNumber { return value.stringValue }
        return nil
    }

    static func dbl(_ raw: Any?) -> Double? {
        if let value = raw as? Double { return value }
        if let value = raw as? Int { return Double(value) }
        if let value = raw as? NSNumber { return value.doubleValue }
        if let value = raw as? String { return Double(value) }
        return nil
    }

    static func int(_ raw: Any?) -> Int? {
        if let value = raw as? Int { return value }
        if let value = raw as? Double { return Int(value) }
        if let value = raw as? NSNumber { return value.intValue }
        if let value = raw as? String { return Int(value) }
        return nil
    }

    static func bool(_ raw: Any?) -> Bool? {
        if let value = raw as? Bool { return value }
        if let value = raw as? NSNumber { return value.boolValue }
        return nil
    }
}