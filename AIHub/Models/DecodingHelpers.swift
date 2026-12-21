import Foundation

// MARK: - Tolerant key lookup
//
// The deployed backend is newer than the open-source checkout this app was
// reverse-engineered from, and a few of its DTOs mix `snake_case` and
// `camelCase` in the same object. Decoding therefore tries every known alias
// instead of hard-binding one spelling.

/// Coding key that accepts any string, so a DTO can look up several spellings
/// of the same field without declaring each one.
struct FlexibleKey: CodingKey {
    var stringValue: String
    var intValue: Int?

    init(stringValue: String) {
        self.stringValue = stringValue
        self.intValue = nil
    }

    init?(intValue: Int) {
        self.stringValue = String(intValue)
        self.intValue = intValue
    }
}

extension KeyedDecodingContainer {
    func alias(_ keys: String...) -> String? {
        for key in keys {
            guard let codingKey = K(stringValue: key) else { continue }
            if let value = (try? decodeIfPresent(String.self, forKey: codingKey)) ?? nil {
                return value
            }
        }
        return nil
    }

    func aliasDouble(_ keys: String...) -> Double? {
        for key in keys {
            guard let codingKey = K(stringValue: key) else { continue }
            if let value = (try? decodeIfPresent(Double.self, forKey: codingKey)) ?? nil {
                return value
            }
            if let text = (try? decodeIfPresent(String.self, forKey: codingKey)) ?? nil,
               let parsed = Double(text) {
                return parsed
            }
        }
        return nil
    }

    func aliasInt(_ keys: String...) -> Int? {
        for key in keys {
            guard let codingKey = K(stringValue: key) else { continue }
            if let value = (try? decodeIfPresent(Int.self, forKey: codingKey)) ?? nil {
                return value
            }
            if let value = (try? decodeIfPresent(Double.self, forKey: codingKey)) ?? nil {
                return Int(value)
            }
            if let text = (try? decodeIfPresent(String.self, forKey: codingKey)) ?? nil,
               let parsed = Int(text) {
                return parsed
            }
        }
        return nil
    }

    func aliasInt64(_ keys: String...) -> Int64? {
        for key in keys {
            guard let codingKey = K(stringValue: key) else { continue }
            if let value = (try? decodeIfPresent(Int64.self, forKey: codingKey)) ?? nil {
                return value
            }
            if let value = (try? decodeIfPresent(Int.self, forKey: codingKey)) ?? nil {
                return Int64(value)
            }
            if let text = (try? decodeIfPresent(String.self, forKey: codingKey)) ?? nil,
               let parsed = Int64(text) {
                return parsed
            }
        }
        return nil
    }

    func aliasInt64Array(_ keys: String...) -> [Int64]? {
        for key in keys {
            guard let codingKey = K(stringValue: key) else { continue }
            if let value = (try? decodeIfPresent([Int64].self, forKey: codingKey)) ?? nil {
                return value
            }
            if let value = (try? decodeIfPresent([Int].self, forKey: codingKey)) ?? nil {
                return value.map { Int64($0) }
            }
        }
        return nil
    }
}

/// A payload that may arrive either as `{items:[…]}` or as a bare array.
struct ItemList<Item: Decodable>: Decodable {
    let items: [Item]

    init(from decoder: Decoder) throws {
        if let container = try? decoder.singleValueContainer(),
           let array = try? container.decode([Item].self) {
            items = array
            return
        }
        let container = try decoder.container(keyedBy: FlexibleKey.self)
        items = (try? container.decode([Item].self, forKey: FlexibleKey(stringValue: "items"))) ?? []
    }
}