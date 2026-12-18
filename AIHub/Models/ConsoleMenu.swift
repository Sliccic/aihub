import SwiftUI

enum AIHubTheme {
    static let emerald = Color(red: 5 / 255, green: 150 / 255, blue: 105 / 255)
    static let brandBlue = Color(red: 3 / 255, green: 110 / 255, blue: 184 / 255)
}

enum ConsoleTab: Int, CaseIterable, Identifiable {
    case workspace = 0
    case api = 1
    case billing = 2
    case mine = 3

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .workspace: return "工作台"
        case .api: return "接口"
        case .billing: return "资产"
        case .mine: return "我的"
        }
    }

    var systemImage: String {
        switch self {
        case .workspace: return "square.grid.2x2"
        case .api: return "key"
        case .billing: return "creditcard"
        case .mine: return "person"
        }
    }
}

enum ConsoleSection: String, CaseIterable, Identifiable {
    case dashboard
    case suppliers
    case apiKeys
    case usageLogs
    case mySubscriptions
    case topUp
    case myOrders
    case invoices
    case redeem
    case tickets
    case affiliate

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: return "仪表盘"
        case .suppliers: return "供应商大厅"
        case .apiKeys: return "API 密钥"
        case .usageLogs: return "使用记录"
        case .mySubscriptions: return "我的订阅"
        case .topUp: return "充值 / 订阅"
        case .myOrders: return "我的订单"
        case .invoices: return "自助发票"
        case .redeem: return "兑换额度"
        case .tickets: return "支持工单"
        case .affiliate: return "邀请返利"
        }
    }

    var shortTitle: String {
        switch self {
        case .suppliers: return "供应商"
        default: return title
        }
    }

    var subtitle: String {
        switch self {
        case .dashboard: return "账户概览与实时状态"
        case .suppliers: return "浏览并接入可用供应商"
        case .apiKeys: return "创建、复制与管理令牌"
        case .usageLogs: return "调用日志与额度消耗"
        case .mySubscriptions: return "查看已开通的订阅方案"
        case .topUp: return "账户余额充值与购买套餐"
        case .myOrders: return "历史订单与支付状态"
        case .invoices: return "在线申请与下载电子发票"
        case .redeem: return "使用兑换码充入账户额度"
        case .tickets: return "提交支持工单与查看回复"
        case .affiliate: return "分享邀请链接与返利明细"
        }
    }

    var systemImage: String {
        switch self {
        case .dashboard: return "square.grid.2x2.fill"
        case .suppliers: return "storefront.fill"
        case .apiKeys: return "key.fill"
        case .usageLogs: return "chart.bar.fill"
        case .mySubscriptions: return "creditcard.fill"
        case .topUp: return "yensign"
        case .myOrders: return "doc.text.fill"
        case .invoices: return "newspaper.fill"
        case .redeem: return "gift.fill"
        case .tickets: return "ticket.fill"
        case .affiliate: return "person.2.fill"
        }
    }

    var badgeColor: Color {
        switch self {
        case .dashboard, .mySubscriptions: return AIHubTheme.emerald
        case .suppliers, .apiKeys: return AIHubTheme.brandBlue
        case .usageLogs, .invoices: return .teal
        case .topUp: return .orange
        case .myOrders, .tickets: return .indigo
        case .redeem: return .pink
        case .affiliate: return .purple
        }
    }

    var matchKeywords: [String] {
        switch self {
        case .apiKeys: return ["API 密钥", "API密钥"]
        case .topUp: return ["充值/订阅", "充值 / 订阅"]
        case .redeem: return ["兑换", "兑换额度"]
        default: return [title]
        }
    }

    static let workspaceItems: [ConsoleSection] = [.dashboard, .suppliers]
    static let apiItems: [ConsoleSection] = [.apiKeys, .usageLogs]
    static let subscriptionItems: [ConsoleSection] = [.mySubscriptions, .topUp]
    static let orderItems: [ConsoleSection] = [.myOrders, .invoices, .redeem]
    static let serviceItems: [ConsoleSection] = [.tickets, .affiliate]
}
