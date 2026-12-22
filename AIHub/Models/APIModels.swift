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

    // 网页「API 密钥」表格 / 编辑弹窗里出现、之前没接的字段。
    let userID: Int64?
    let ipWhitelist: [String]?
    let ipBlacklist: [String]?
    let modelRestrictions: [String]?
    let lastUsedAt: String?
    let lastUsedIP: String?
    let maxRateMultiplier: Double?
    let rateChangeNotifyEnabled: Bool?
    let rateLimit5h: Double?
    let rateLimit1d: Double?
    let rateLimit7d: Double?
    let usage5h: Double?
    let usage1d: Double?
    let usage7d: Double?
    let updatedAt: String?
    let failoverEnabled: Bool?
    let failoverReminderEnabled: Bool?
    let failoverStrategy: String?
    let failoverImplicitStrategy: String?
    let failoverRecoveryMode: String?
    let failoverAllowOtherGroups: Bool?
    let failoverGroupIDs: [Int64]?
    let failoverExcludedGroupIDs: [Int64]?
    let failoverRequiredModels: [String]?
    let failoverMinSuccessRate: Double?
    let failoverMinCacheHitRate: Double?
    let failoverMinRateMultiplier: Double?
    let failoverRankingWindow: String?
    let failoverSkipHallWarnings: Bool?
    let failoverSkipInputWarning: Bool?
    let failoverRequireModelDetectionPassed: Bool?
    let failoverMinGridPassPercent: Double?
    let failoverRecoveryMinImprovementPercent: Double?
    let failoverRecoveryCooldownMinutes: Double?

    enum CodingKeys: String, CodingKey {
        case id, key, name, status, group
        case groupID = "group_id"
        case quota, quotaUsed = "quota_used"
        case expiresAt = "expires_at"
        case createdAt = "created_at"
        case currentConcurrency = "current_concurrency"
        case userID = "user_id"
        case ipWhitelist = "ip_whitelist"
        case ipBlacklist = "ip_blacklist"
        case modelRestrictions = "model_restrictions"
        case lastUsedAt = "last_used_at"
        case lastUsedIP = "last_used_ip"
        case maxRateMultiplier = "max_rate_multiplier"
        case rateChangeNotifyEnabled = "rate_change_notify_enabled"
        case rateLimit5h = "rate_limit_5h"
        case rateLimit1d = "rate_limit_1d"
        case rateLimit7d = "rate_limit_7d"
        case usage5h = "usage_5h"
        case usage1d = "usage_1d"
        case usage7d = "usage_7d"
        case updatedAt = "updated_at"
        case failoverEnabled = "failover_enabled"
        case failoverReminderEnabled = "failover_reminder_enabled"
        case failoverStrategy = "failover_strategy"
        case failoverImplicitStrategy = "failover_implicit_strategy"
        case failoverRecoveryMode = "failover_recovery_mode"
        case failoverAllowOtherGroups = "failover_allow_other_groups"
        case failoverGroupIDs = "failover_group_ids"
        case failoverExcludedGroupIDs = "failover_excluded_group_ids"
        case failoverRequiredModels = "failover_required_models"
        case failoverMinSuccessRate = "failover_min_success_rate"
        case failoverMinCacheHitRate = "failover_min_cache_hit_rate"
        case failoverMinRateMultiplier = "failover_min_rate_multiplier"
        case failoverRankingWindow = "failover_ranking_window"
        case failoverSkipHallWarnings = "failover_skip_hall_warnings"
        case failoverSkipInputWarning = "failover_skip_input_warning"
        case failoverRequireModelDetectionPassed = "failover_require_model_detection_passed"
        case failoverMinGridPassPercent = "failover_min_grid_pass_percent"
        case failoverRecoveryMinImprovementPercent = "failover_recovery_min_improvement_percent"
        case failoverRecoveryCooldownMinutes = "failover_recovery_cooldown_minutes"
    }

    /// 网页「额度」列：0 / null 表示不限。
    var hasQuotaLimit: Bool { (quota ?? 0) > 0 }
    var hasRateLimit: Bool { (rateLimit5h ?? 0) > 0 || (rateLimit1d ?? 0) > 0 || (rateLimit7d ?? 0) > 0 }
    var hasIPRestriction: Bool { !(ipWhitelist ?? []).isEmpty || !(ipBlacklist ?? []).isEmpty }
    var statusLabel: String {
        switch status {
        case "active": return "活跃"
        case "inactive": return "已停用"
        case "quota_exhausted": return "额度耗尽"
        case "expired": return "已过期"
        default: return status
        }
    }
}

extension APIKeyItem: Identifiable {}

extension APIKeyRef: Identifiable {}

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

/// `GET /groups/available?include_failover_destinations=true` 的一项。
struct KeyGroupOption: Decodable, Identifiable {
    let id: Int64
    let name: String
    let platform: String?
    let rateMultiplier: Double?
    let isExclusive: Bool?
    let subscriptionType: String?
    let status: String?
    let description: String?
    let publicCode: String?
    let failoverDestinationEligible: Bool?

    enum CodingKeys: String, CodingKey {
        case id, name, platform, status, description
        case rateMultiplier = "rate_multiplier"
        case isExclusive = "is_exclusive"
        case subscriptionType = "subscription_type"
        case publicCode = "public_code"
        case failoverDestinationEligible = "failover_destination_eligible"
    }

    var providerKey: String {
        let p = (platform ?? "").lowercased()
        if p.contains("anthropic") || p.contains("claude") { return "anthropic" }
        if p.contains("openai") || p.contains("gpt") { return "openai" }
        if p.contains("gemini") || p.contains("google") { return "gemini" }
        if p.contains("grok") || p.contains("xai") { return "grok" }
        if ["deepseek", "kimi", "moonshot", "glm", "zhipu", "minimax", "qwen", "doubao"].contains(where: { p.contains($0) }) { return "domestic" }
        return "other"
    }

    var providerLabel: String {
        switch providerKey {
        case "anthropic": return "Anthropic / Claude"
        case "openai": return "OpenAI / GPT"
        case "gemini": return "Gemini"
        case "grok": return "Grok / xAI"
        case "domestic": return "国产模型"
        default: return "其他 / 混合"
        }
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

/// Mirrors `dto.UsageLog` — 网页「使用记录」表格里的每一列都在这里。
struct UsageLogItem: Decodable, Identifiable {
    let id: Int64
    let model: String
    let inputTokens: Int
    let outputTokens: Int
    let cacheReadTokens: Int?
    let cacheCreationTokens: Int?
    let totalCost: Double
    let actualCost: Double
    let createdAt: String?
    let durationMs: Int?
    let firstTokenMs: Int?
    let apiKey: APIKeyRef?
    let apiKeyID: Int64?
    let groupID: Int64?
    let subscriptionID: Int64?
    let rateMultiplier: Double?
    let stream: Bool?
    let requestType: String?
    let inboundEndpoint: String?
    let ipAddress: String?
    let requestID: String?
    let billingMode: String?
    let userAgent: String?
    let mediaType: String?
    let imageCount: Int?
    let inputCost: Double?
    let outputCost: Double?
    let cacheReadCost: Double?
    let cacheCreationCost: Double?

    /// 网页列里还显示、但早先没接的字段（真实响应里都带着）。
    let group: UsageGroupRef?
    let billingType: Int?
    let nativeCompactionV2: Bool?
    let openaiWSMode: Bool?
    let longContextBillingApplied: Bool?
    let cacheTTLOverridden: Bool?
    let cacheCreation5mTokens: Int?
    let cacheCreation30mTokens: Int?
    let cacheCreation1hTokens: Int?
    let cacheCreation12hTokens: Int?
    let imageSize: String?
    let imageSizeSource: String?
    let imageInputSize: String?
    let imageOutputSize: String?
    let imageInputTokens: Int?
    let imageOutputTokens: Int?
    let imageInputCost: Double?
    let imageOutputCost: Double?
    let rateMode: String?
    let rateSource: String?
    let ratePeriod: String?
    let pricingAt: String?
    let accountID: Int64?
    let userID: Int64?

    enum CodingKeys: String, CodingKey {
        case id, model, stream
        case inputTokens = "input_tokens"
        case outputTokens = "output_tokens"
        case cacheReadTokens = "cache_read_tokens"
        case cacheCreationTokens = "cache_creation_tokens"
        case totalCost = "total_cost"
        case actualCost = "actual_cost"
        case createdAt = "created_at"
        case durationMs = "duration_ms"
        case firstTokenMs = "first_token_ms"
        case apiKey = "api_key"
        case apiKeyID = "api_key_id"
        case groupID = "group_id"
        case subscriptionID = "subscription_id"
        case rateMultiplier = "rate_multiplier"
        case requestType = "request_type"
        case inboundEndpoint = "inbound_endpoint"
        case ipAddress = "ip_address"
        case requestID = "request_id"
        case billingMode = "billing_mode"
        case userAgent = "user_agent"
        case mediaType = "media_type"
        case imageCount = "image_count"
        case inputCost = "input_cost"
        case outputCost = "output_cost"
        case cacheReadCost = "cache_read_cost"
        case cacheCreationCost = "cache_creation_cost"
        case group
        case billingType = "billing_type"
        case nativeCompactionV2 = "native_compaction_v2"
        case openaiWSMode = "openai_ws_mode"
        case longContextBillingApplied = "long_context_billing_applied"
        case cacheTTLOverridden = "cache_ttl_overridden"
        case cacheCreation5mTokens = "cache_creation_5m_tokens"
        case cacheCreation30mTokens = "cache_creation_30m_tokens"
        case cacheCreation1hTokens = "cache_creation_1h_tokens"
        case cacheCreation12hTokens = "cache_creation_12h_tokens"
        case imageSize = "image_size"
        case imageSizeSource = "image_size_source"
        case imageInputSize = "image_input_size"
        case imageOutputSize = "image_output_size"
        case imageInputTokens = "image_input_tokens"
        case imageOutputTokens = "image_output_tokens"
        case imageInputCost = "image_input_cost"
        case imageOutputCost = "image_output_cost"
        case rateMode = "rate_mode"
        case rateSource = "rate_source"
        case ratePeriod = "rate_period"
        case pricingAt = "pricing_at"
        case accountID = "account_id"
        case userID = "user_id"
    }

    var totalTokens: Int { inputTokens + outputTokens + (cacheReadTokens ?? 0) }
}

struct APIKeyRef: Decodable {
    let id: Int64
    let name: String?
}

struct UsageGroupRef: Decodable {
    let id: Int64?
    let name: String?
}

/// `GET /usage/errors` 的一行（网页「错误请求」tab 的列）。
/// 该部署把这一栏关掉了（返回 403），模型仍按网页字段定义，开着就能用。
struct UsageErrorItem: Decodable, Identifiable {
    let id: Int64
    let model: String?
    let ipAddress: String?
    let createdAt: String?
    let statusCode: Int?
    let upstreamStatusCode: Int?
    let category: String?
    let platform: String?
    let message: String?
    let keyName: String?
    let requestType: String?
    let userAgent: String?
    let group: UsageGroupRef?

    enum CodingKeys: String, CodingKey {
        case id, model, category, platform, message
        case ipAddress = "ip_address"
        case createdAt = "created_at"
        case statusCode = "status_code"
        case upstreamStatusCode = "upstream_status_code"
        case keyName = "key_name"
        case requestType = "request_type"
        case userAgent = "user_agent"
        case group
    }
}

/// Mirrors `usagestats.UsageStats`.
struct UsageStats: Decodable {
    let totalRequests: Int64
    let totalInputTokens: Int64
    let totalOutputTokens: Int64
    let totalCacheTokens: Int64?
    let totalTokens: Int64
    let totalCost: Double
    let totalActualCost: Double
    let averageDurationMs: Double
    let endpoints: [UsageEndpointStat]?

    enum CodingKeys: String, CodingKey {
        case totalRequests = "total_requests"
        case totalInputTokens = "total_input_tokens"
        case totalOutputTokens = "total_output_tokens"
        case totalCacheTokens = "total_cache_tokens"
        case totalTokens = "total_tokens"
        case totalCost = "total_cost"
        case totalActualCost = "total_actual_cost"
        case averageDurationMs = "average_duration_ms"
        case endpoints
    }
}

/// `GET /usage/stats` → `endpoints[]`（网页「端点分布」那一栏）
struct UsageEndpointStat: Decodable, Identifiable {
    let endpoint: String
    let requests: Int64
    let totalTokens: Int64
    let cost: Double
    let actualCost: Double

    var id: String { endpoint }

    enum CodingKeys: String, CodingKey {
        case endpoint, requests, cost
        case totalTokens = "total_tokens"
        case actualCost = "actual_cost"
    }
}

/// `GET /usage/dashboard/models` → 排行 tab
struct UsageRankingResponse: Decodable {
    let endDate: String?
    let models: [UsageRankingRow]

    enum CodingKeys: String, CodingKey {
        case endDate = "end_date"
        case models
    }
}

struct UsageRankingRow: Decodable, Identifiable {
    let model: String
    let requests: Int64
    let inputTokens: Int64
    let outputTokens: Int64
    let cacheReadTokens: Int64?
    let totalTokens: Int64
    let cost: Double
    let actualCost: Double

    var id: String { model }

    enum CodingKeys: String, CodingKey {
        case model, requests, cost
        case inputTokens = "input_tokens"
        case outputTokens = "output_tokens"
        case cacheReadTokens = "cache_read_tokens"
        case totalTokens = "total_tokens"
        case actualCost = "actual_cost"
    }
}

/// `GET /usage/failovers` → 失败转移 tab（该部署当前为空）
struct FailoverLogItem: Decodable, Identifiable {
    let id: Int64
    let model: String?
    let apiKey: APIKeyRef?
    let reason: String?
    let status: String?
    let probe: String?
    let strategy: String?
    let multiplier: Double?
    let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id, model, reason, status, probe, strategy, multiplier
        case apiKey = "api_key"
        case createdAt = "created_at"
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