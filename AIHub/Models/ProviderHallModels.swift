import Foundation

// MARK: - 供应商大厅（/providers）
//
// 数据来自 `/api/v2/public/providers`，是站点自己的**目录压缩格式**：
//
//   { "catalogue_version": 1,
//     "catalogue_values": [ ...共享值池... ],
//     "items": [ { "id": 12, "name": 3, "groups": 7,
//                  "catalogue_refs": { "name": 3, "groups": 7 } } ] }
//
// 每个 item 的字段值是 `catalogue_values` 的下标，前端 `Un()` 负责还原；
// 这里做同样的事，然后按 snake_case 字段读出来。

struct ProviderItem: Identifiable {
    let id: String
    let name: String
    let platform: String
    let status: String?
    let groups: [ProviderGroup]

    var bestMultiplier: Double {
        groups.compactMap { $0.effectiveMultiplier ?? $0.multiplier }.min() ?? .infinity
    }
}

struct ProviderGroup: Identifiable {
    let id: String
    let name: String
    let multiplier: Double?
    let effectiveMultiplier: Double?
    let models: [String]
    let latencyMs: Int?
    let available: Bool?
    let price: Double?
    let providerName: String
    let platform: String

    var displayMultiplier: Double? { effectiveMultiplier ?? multiplier }
}

enum ProviderHallParser {
    static func parse(_ payload: Any) -> [ProviderItem] {
        guard let root = payload as? [String: Any] else {
            if let list = payload as? [[String: Any]] {
                return list.compactMap { provider(from: resolve($0, values: []), fallbackValues: []) }
            }
            return []
        }
        let values = root["catalogue_values"] as? [Any] ?? []
        let rawItems = root["items"] as? [[String: Any]] ?? []
        return rawItems.compactMap { provider(from: resolve($0, values: values), fallbackValues: values) }
    }

    /// 把 `catalogue_refs` 里的下标换成真实值。
    private static func resolve(_ item: [String: Any], values: [Any]) -> [String: Any] {
        var dict = item
        if let refs = item["catalogue_refs"] as? [String: Any] {
            for (key, rawIndex) in refs {
                guard let index = int(rawIndex), index >= 0, index < values.count else { continue }
                dict[key] = values[index]
            }
            dict.removeValue(forKey: "catalogue_refs")
        }
        if let models = item["catalogue_models"] as? [String: Any] {
            var summary: [String: Any] = [:]
            for (key, rawIndex) in models {
                guard let index = int(rawIndex), index >= 0, index < values.count else { continue }
                summary[key] = values[index]
            }
            dict["summary_models"] = summary
            dict.removeValue(forKey: "catalogue_models")
        }
        return dict
    }

    private static func provider(from dict: [String: Any], fallbackValues: [Any]) -> ProviderItem? {
        let name = str(dict["name"]) ?? str(dict["provider_name"]) ?? str(dict["supplier_name"])
        let platform = str(dict["platform"]) ?? ""
        let status = str(dict["status"])

        var groups: [ProviderGroup] = []
        if let rawGroups = dict["groups"] {
            groups = groupList(rawGroups, providerName: name ?? "供应商", platform: platform)
        }
        // 有些视图直接把分组当成条目返回（没有 groups 包装）
        if groups.isEmpty, str(dict["group"]) != nil || dict["multiplier"] != nil || dict["effective_multiplier"] != nil {
            if let single = group(from: dict, providerName: name ?? "供应商", platform: platform, index: 0) {
                groups = [single]
            }
        }

        guard let identifier = str(dict["id"]) ?? str(dict["group_id"]) ?? name, !groups.isEmpty else {
            return nil
        }
        return ProviderItem(id: identifier,
                            name: name ?? "供应商",
                            platform: platform,
                            status: status,
                            groups: groups)
    }

    private static func groupList(_ raw: Any, providerName: String, platform: String) -> [ProviderGroup] {
        if let array = raw as? [[String: Any]] {
            return array.enumerated().compactMap { index, item in
                group(from: item, providerName: providerName, platform: platform, index: index)
            }
        }
        if let map = raw as? [String: Any] {
            return map.values.enumerated().compactMap { index, value in
                guard let item = value as? [String: Any] else { return nil }
                return group(from: item, providerName: providerName, platform: platform, index: index)
            }
        }
        if let array = raw as? [Any] {
            return array.enumerated().compactMap { index, value in
                guard let item = value as? [String: Any] else { return nil }
                return group(from: item, providerName: providerName, platform: platform, index: index)
            }
        }
        return []
    }

    private static func group(from dict: [String: Any],
                              providerName: String,
                              platform: String,
                              index: Int) -> ProviderGroup? {
        let name = str(dict["group"]) ?? str(dict["group_name"]) ?? str(dict["name"]) ?? "分组 \(index + 1)"
        let models = modelNames(dict["models"])
            + modelNames(dict["summary_models"])
            + modelNames(dict["model_cards"])
        let identifier = str(dict["group_id"]) ?? str(dict["id"]) ?? "\(providerName)-\(name)-\(index)"
        return ProviderGroup(id: identifier,
                             name: name,
                             multiplier: dbl(dict["multiplier"]) ?? dbl(dict["rate_multiplier"]),
                             effectiveMultiplier: dbl(dict["effective_multiplier"]),
                             models: Array(Set(models)).sorted(),
                             latencyMs: int(dict["latency_ms"]),
                             available: bool(dict["available"]),
                             price: dbl(dict["price"]),
                             providerName: providerName,
                             platform: platform)
    }

    private static func modelNames(_ raw: Any?) -> [String] {
        if let names = raw as? [String] { return names }
        if let models = raw as? [[String: Any]] {
            return models.compactMap { str($0["model"]) ?? str($0["name"]) ?? str($0["id"]) }
        }
        if let map = raw as? [String: Any] {
            return map.keys.sorted()
        }
        return []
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