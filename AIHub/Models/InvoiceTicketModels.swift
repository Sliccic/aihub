import Foundation

// MARK: - Invoices (发票)
//
// `GET /invoices/eligible-orders`, `GET /invoices/my`, `POST /invoices`.
// The submit body is confirmed from the live bundle:
// `{payment_order_ids, company_title, tax_number, email, user_note}`.

/// 可开票订单 — 来自 `GET /invoices/eligible-orders`。
struct InvoiceEligibleOrder: Decodable, Identifiable {
    let id: Int64
    let tradeNo: String?
    let amount: Double
    let createdAt: String?
    let status: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: FlexibleKey.self)
        id = c.aliasInt64("id", "order_id", "orderId") ?? 0
        tradeNo = c.alias("out_trade_no", "outTradeNo", "order_no", "orderNo", "trade_no")
        amount = c.aliasDouble("pay_amount", "payAmount", "amount", "total") ?? 0
        createdAt = c.alias("paid_at", "paidAt", "created_at", "createdAt", "completed_at")
        status = c.alias("status")
    }
}

/// 我的开票申请 — 来自 `GET /invoices/my`。
struct InvoiceApplication: Decodable, Identifiable {
    let id: Int64
    let amount: Double
    let status: String
    let createdAt: String?
    let completedAt: String?
    let companyTitle: String?
    let taxNumber: String?
    let email: String?
    let userNote: String?
    let orderIDs: [Int64]
    let orderCount: Int?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: FlexibleKey.self)
        id = c.aliasInt64("id") ?? 0
        amount = c.aliasDouble("amount", "total", "total_amount") ?? 0
        status = c.alias("status") ?? ""
        createdAt = c.alias("created_at", "createdAt")
        completedAt = c.alias("completed_at", "completedAt")
        companyTitle = c.alias("company_title", "companyTitle")
        taxNumber = c.alias("tax_number", "taxNumber")
        email = c.alias("email")
        userNote = c.alias("user_note", "userNote")
        orderIDs = c.aliasInt64Array("payment_order_ids", "order_ids", "orderIds") ?? []
        orderCount = c.aliasInt("order_count", "orderCount")
    }

    var displayOrderCount: Int { orderCount ?? orderIDs.count }
}

// MARK: - Tickets (支持工单)
//
// `GET /tickets`, `GET /tickets/categories`, `GET /tickets/:id`,
// `GET /tickets/:id/messages`, `POST /tickets`, `POST /tickets/:id/replies`.
// Create/reply are multipart: `category_id`, `title`, `body`, `version`.

struct TicketCategory: Decodable, Identifiable {
    let id: Int64
    let name: String

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: FlexibleKey.self)
        id = c.aliasInt64("id", "category_id") ?? 0
        name = c.alias("name", "title", "label") ?? "分类 \(id)"
    }
}

struct TicketListItem: Decodable, Identifiable {
    let id: Int64
    let publicID: String?
    let title: String
    let status: String
    let categoryName: String?
    let unreadCount: Int
    let lastActivityAt: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: FlexibleKey.self)
        id = c.aliasInt64("id") ?? 0
        publicID = c.alias("public_id", "publicId", "no")
        title = c.alias("title", "subject") ?? "工单 #\(id)"
        status = c.alias("status") ?? ""
        categoryName = c.alias("category_name", "categoryName", "category")
        unreadCount = c.aliasInt("unread_count", "unreadCount") ?? 0
        lastActivityAt = c.alias("last_activity_at", "lastActivityAt",
                                 "last_message_at", "lastMessageAt",
                                 "updated_at", "created_at")
    }
}

/// `GET /tickets/:id` — 详情里带 `version`（回复时的并发控制字段）。
struct TicketDetail: Decodable {
    let id: Int64
    let publicID: String?
    let title: String
    let status: String
    let version: String?
    let categoryName: String?
    let createdAt: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: FlexibleKey.self)
        id = c.aliasInt64("id") ?? 0
        publicID = c.alias("public_id", "publicId", "no")
        title = c.alias("title", "subject") ?? "工单 #\(id)"
        status = c.alias("status") ?? ""
        if let numeric = c.aliasInt64("version") {
            version = String(numeric)
        } else {
            version = c.alias("version", "etag")
        }
        categoryName = c.alias("category_name", "categoryName", "category")
        createdAt = c.alias("created_at", "createdAt")
    }
}

struct TicketMessage: Decodable, Identifiable {
    let id: Int64
    let body: String
    let authorType: String
    let authorName: String?
    let createdAt: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: FlexibleKey.self)
        id = c.aliasInt64("id", "message_id") ?? 0
        body = c.alias("body", "content", "message") ?? ""
        authorType = c.alias("author_type", "authorType", "role") ?? "user"
        authorName = c.alias("display_name", "displayName", "username", "author_name")
        createdAt = c.alias("created_at", "createdAt")
    }

    var isStaff: Bool {
        let type = authorType.lowercased()
        return type == "staff" || type == "admin" || type == "agent" || type == "support"
    }
}