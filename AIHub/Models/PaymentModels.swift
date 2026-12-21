import Foundation

// MARK: - 充值 / 支付（`/purchase`，站点路由名 PurchaseSubscription）

struct PaymentConfig: Decodable {
    let enabled: Bool?
    let minAmount: Double?
    let maxAmount: Double?
    let dailyLimit: Double?
    let orderTimeoutMinutes: Int?
    let maxPendingOrders: Int?
    let enabledPaymentTypes: [String]?
    let balanceDisabled: Bool?
    let rechargeFeeRate: Double?
    let bonusTiers: [BonusTier]?
    let bonusMode: String?
    let bonusNotice: String?
    let helpText: String?
    let helpImageUrl: String?

    enum CodingKeys: String, CodingKey {
        case enabled
        case minAmount = "min_amount"
        case maxAmount = "max_amount"
        case dailyLimit = "daily_limit"
        case orderTimeoutMinutes = "order_timeout_minutes"
        case maxPendingOrders = "max_pending_orders"
        case enabledPaymentTypes = "enabled_payment_types"
        case balanceDisabled = "balance_disabled"
        case rechargeFeeRate = "recharge_fee_rate"
        case bonusTiers = "recharge_bonus_tiers"
        case bonusMode = "recharge_bonus_mode"
        case bonusNotice = "recharge_bonus_notice"
        case helpText = "help_text"
        case helpImageUrl = "help_image_url"
    }
}

struct BonusTier: Decodable, Identifiable {
    let minAmount: Double
    let bonusPercent: Double

    var id: Double { minAmount }

    enum CodingKeys: String, CodingKey {
        case minAmount = "min_amount"
        case bonusPercent = "bonus_percent"
    }
}

struct PaymentLimits: Decodable {
    let methods: [String: PaymentMethodLimit]?
    let globalMin: Double?
    let globalMax: Double?

    enum CodingKeys: String, CodingKey {
        case methods
        case globalMin = "global_min"
        case globalMax = "global_max"
    }
}

struct PaymentMethodLimit: Decodable {
    let paymentType: String?
    let displayName: String?
    let currency: String?
    let feeRate: Double?
    let dailyLimit: Double?
    let singleMin: Double?
    let singleMax: Double?

    enum CodingKeys: String, CodingKey {
        case paymentType = "payment_type"
        case displayName = "display_name"
        case currency
        case feeRate = "fee_rate"
        case dailyLimit = "daily_limit"
        case singleMin = "single_min"
        case singleMax = "single_max"
    }
}

struct CreatedPaymentOrder: Decodable {
    let orderID: Int64
    let amount: Double?
    let payAmount: Double?
    let bonusAmount: Double?
    let status: String?
    let paymentType: String?
    let outTradeNo: String?
    let payUrl: String?
    let expiresAt: String?
    let paymentMode: String?

    enum CodingKeys: String, CodingKey {
        case orderID = "order_id"
        case amount
        case payAmount = "pay_amount"
        case bonusAmount = "bonus_amount"
        case status
        case paymentType = "payment_type"
        case outTradeNo = "out_trade_no"
        case payUrl = "pay_url"
        case expiresAt = "expires_at"
        case paymentMode = "payment_mode"
    }
}

extension CreatedPaymentOrder: Identifiable {
    var id: Int64 { orderID }
}

struct PaymentOrderStatus: Decodable {
    let status: String?
    let amount: Double?
    let payAmount: Double?
    let outTradeNo: String?

    enum CodingKeys: String, CodingKey {
        case status, amount
        case payAmount = "pay_amount"
        case outTradeNo = "out_trade_no"
    }
}

// MARK: - 单个密钥的日用量（`/key-usage`）

struct KeyDailyUsage: Decodable {
    let days: Int
    let startDate: String
    let endDate: String
    let items: [KeyDailyPoint]

    enum CodingKeys: String, CodingKey {
        case days, items
        case startDate = "start_date"
        case endDate = "end_date"
    }
}

struct KeyDailyPoint: Decodable, Identifiable {
    let date: String
    let requests: Int
    let inputTokens: Int
    let outputTokens: Int
    let cacheReadTokens: Int
    let cacheWriteTokens: Int
    let totalTokens: Int
    let cost: Double
    let actualCost: Double

    var id: String { date }

    enum CodingKeys: String, CodingKey {
        case date, requests, cost
        case inputTokens = "input_tokens"
        case outputTokens = "output_tokens"
        case cacheReadTokens = "cache_read_tokens"
        case cacheWriteTokens = "cache_write_tokens"
        case totalTokens = "total_tokens"
        case actualCost = "actual_cost"
    }
}