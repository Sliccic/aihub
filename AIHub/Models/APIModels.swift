import Foundation

// MARK: - API DTOs
//
// Field names mirror the aihub.dog backend (sub2api) JSON tags exactly.
// Dates are decoded as raw strings and parsed leniently, so a change in
// precision (fractional seconds / timezone offset) can never break decoding.

struct APIEnvelope: Decodable {
    let code: Int
    let message: String
    let reason: String?
    let data: AnyCodable?
}

/// A JSON value that survives schema drift.
struct AnyCodable: Decodable {
    let value: Any

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            value = NSNull()
        } else if let bool = try? container.decode(Bool.self) {
            value = bool
        } else if let int = try? container.decode(Int64.self) {
            value = int
        } else if let double = try? container.decode(Double.self) {
            value = double
        } else if let string = try? container.decode(String.self) {
            value = string
        } else if let array = try? container.decode([AnyCodable].self) {
            value = array.map { $0.value }
        } else if let object = try? container.decode([String: AnyCodable].self) {
            var dict: [String: Any] = [:]
            for (key, item) in object { dict[key] = item.value }
            value = dict
        } else {
            value = NSNull()
        }
    }
}

// MARK: - User

struct UserProfile: Decodable {
    let id: Int64
    let email: String
    let username: String?
    let role: String
    let balance: Double
    let frozenBalance: Double?
    let concurrency: Int?
    let status: String?
    let totalRecharged: Double?

    enum CodingKeys: String, CodingKey {
        case id, email, username, role, balance, concurrency, status
        case frozenBalance = "frozen_balance"
        case totalRecharged = "total_recharged"
    }
}

// MARK: - API Keys

struct APIKeyItem: Decodable {
    let id: Int64
    let key: String
    let name: String
    let groupID: Int64?
    let status: String
    let quota: Double?
    let quotaUsed: Double?
    let expiresAt: String?
    let createdAt: String?
    let currentConcurrency: Int?
    let group: APIKeyGroup?

    enum CodingKeys: String, CodingKey {
        case id, key, name, status, group
        case groupID = "group_id"
        case quota, quotaUsed = "quota_used"
        case expiresAt = "expires_at"
        case createdAt = "created_at"
        case currentConcurrency = "current_concurrency"
    }
}

struct APIKeyGroup: Decodable {
    let id: Int64
    let name: String
    let platform: String?
    let rateMultiplier: Double?

    enum CodingKeys: String, CodingKey {
        case id, name, platform
        case rateMultiplier = "rate_multiplier"
    }
}

struct PaginatedKeys: Decodable {
    let items: [APIKeyItem]
    let total: Int64
    let page: Int
    let pageSize: Int
    let pages: Int

    enum CodingKeys: String, CodingKey {
        case items, total, page, pages
        case pageSize = "page_size"
    }
}

struct CreateAPIKeyPayload: Encodable {
    var name: String
    var groupID: Int64?

    enum CodingKeys: String, CodingKey {
        case name
        case groupID = "group_id"
    }
}

// MARK: - Dashboard

struct DashboardStats: Decodable {
    let totalAPIKeys: Int64
    let activeAPIKeys: Int64
    let totalRequests: Int64
    let totalTokens: Int64
    let totalActualCost: Double
    let todayRequests: Int64
    let todayTokens: Int64
    let todayCost: Double
    let todayActualCost: Double
    let averageDurationMs: Double
    let rpm: Int64
    let tpm: Int64

    enum CodingKeys: String, CodingKey {
        case totalAPIKeys = "total_api_keys"
        case activeAPIKeys = "active_api_keys"
        case totalRequests = "total_requests"
        case totalTokens = "total_tokens"
        case totalActualCost = "total_actual_cost"
        case todayRequests = "today_requests"
        case todayTokens = "today_tokens"
        case todayCost = "today_cost"
        case todayActualCost = "today_actual_cost"
        case averageDurationMs = "average_duration_ms"
        case rpm, tpm
    }
}

// MARK: - Subscriptions

struct UserSubscription: Decodable {
    let id: Int64
    let groupID: Int64
    let startsAt: String?
    let expiresAt: String?
    let status: String
    let dailyUsageUSD: Double?
    let weeklyUsageUSD: Double?
    let monthlyUsageUSD: Double?
    let group: APIKeyGroup?

    enum CodingKeys: String, CodingKey {
        case id, status, group
        case groupID = "group_id"
        case startsAt = "starts_at"
        case expiresAt = "expires_at"
        case dailyUsageUSD = "daily_usage_usd"
        case weeklyUsageUSD = "weekly_usage_usd"
        case monthlyUsageUSD = "monthly_usage_usd"
    }
}

// MARK: - Redeem

struct RedeemResult: Decodable {
    let code: String?
    let type: String?
    let value: Double?
    let status: String?
    let notes: String?

    enum CodingKeys: String, CodingKey {
        case code, type, value, status, notes
    }
}

struct RedeemHistoryEntry: Decodable {
    let id: Int64
    let code: String
    let type: String?
    let value: Double?
    let status: String?
    let usedAt: String?
    let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id, code, type, value, status
        case usedAt = "used_at"
        case createdAt = "created_at"
    }
}

// MARK: - Affiliate

struct AffiliateDetail: Decodable {
    let affCode: String?
    let affCount: Int?
    let affQuota: Double?
    let affFrozenQuota: Double?
    let affHistoryQuota: Double?
    let effectiveRebateRatePercent: Double?

    enum CodingKeys: String, CodingKey {
        case affCode = "aff_code"
        case affCount = "aff_count"
        case affQuota = "aff_quota"
        case affFrozenQuota = "aff_frozen_quota"
        case affHistoryQuota = "aff_history_quota"
        case effectiveRebateRatePercent = "effective_rebate_rate_percent"
    }
}

// MARK: - Generic pagination
//
// The site's `response.Paginated` envelope: `{items,total,page,page_size,pages}`.

struct Page<Item: Decodable>: Decodable {
    let items: [Item]
    let total: Int64
    let page: Int
    let pageSize: Int
    let pages: Int

    enum CodingKeys: String, CodingKey {
        case items, total, page, pages
        case pageSize = "page_size"
    }
}

// MARK: - Usage (使用记录 / 额度使用)

/// Mirrors `dto.UsageLog` — only the fields the buyer console renders.
struct UsageLogItem: Decodable, Identifiable {
    let id: Int64
    let model: String
    let inputTokens: Int
    let outputTokens: Int
    let cacheReadTokens: Int?
    let totalCost: Double
    let actualCost: Double
    let createdAt: String?
    let durationMs: Int?
    let apiKey: APIKeyRef?

    enum CodingKeys: String, CodingKey {
        case id, model
        case inputTokens = "input_tokens"
        case outputTokens = "output_tokens"
        case cacheReadTokens = "cache_read_tokens"
        case totalCost = "total_cost"
        case actualCost = "actual_cost"
        case createdAt = "created_at"
        case durationMs = "duration_ms"
        case apiKey = "api_key"
    }

    var totalTokens: Int { inputTokens + outputTokens + (cacheReadTokens ?? 0) }
}

struct APIKeyRef: Decodable {
    let id: Int64
    let name: String?
}

/// Mirrors `usagestats.UsageStats`.
struct UsageStats: Decodable {
    let totalRequests: Int64
    let totalInputTokens: Int64
    let totalOutputTokens: Int64
    let totalTokens: Int64
    let totalCost: Double
    let totalActualCost: Double
    let averageDurationMs: Double

    enum CodingKeys: String, CodingKey {
        case totalRequests = "total_requests"
        case totalInputTokens = "total_input_tokens"
        case totalOutputTokens = "total_output_tokens"
        case totalTokens = "total_tokens"
        case totalCost = "total_cost"
        case totalActualCost = "total_actual_cost"
        case averageDurationMs = "average_duration_ms"
    }
}

// MARK: - Orders (我的订单)

/// Mirrors the backend's `PaymentOrderResult`.
struct PaymentOrderItem: Decodable, Identifiable {
    let id: Int64
    let amount: Double
    let payAmount: Double
    let bonusAmount: Double?
    let currency: String?
    let paymentType: String?
    let outTradeNo: String
    let status: String
    let orderType: String?
    let createdAt: String?
    let paidAt: String?
    let completedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, amount, currency, status
        case payAmount = "pay_amount"
        case bonusAmount = "bonus_amount"
        case paymentType = "payment_type"
        case outTradeNo = "out_trade_no"
        case orderType = "order_type"
        case createdAt = "created_at"
        case paidAt = "paid_at"
        case completedAt = "completed_at"
    }

    var isCancellable: Bool { status == "pending" || status == "created" }
}

// MARK: - Channel monitors (渠道状态)

/// Mirrors `channelMonitorUserListItem`.
struct ChannelMonitorItem: Decodable, Identifiable {
    let id: Int64
    let name: String
    let provider: String?
    let groupName: String?
    let primaryModel: String?
    let primaryStatus: String?
    let primaryLatencyMs: Int?
    let availability7d: Double?

    enum CodingKeys: String, CodingKey {
        case id, name, provider
        case groupName = "group_name"
        case primaryModel = "primary_model"
        case primaryStatus = "primary_status"
        case primaryLatencyMs = "primary_latency_ms"
        case availability7d = "availability_7d"
    }
}

// MARK: - Auth

struct LoginResponse: Decodable {
    let accessToken: String
    let refreshToken: String
    let expiresIn: Int
    let user: UserProfile?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresIn = "expires_in"
        case user
    }
}

struct RefreshTokenResponse: Decodable {
    let accessToken: String
    let refreshToken: String
    let expiresIn: Int

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresIn = "expires_in"
    }
}