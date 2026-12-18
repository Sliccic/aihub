import SwiftUI

enum AIHubTheme {
    static let brandBlue = Color(red: 3 / 255, green: 110 / 255, blue: 184 / 255)
    static let emerald = Color(red: 5 / 255, green: 150 / 255, blue: 105 / 255)
    static let mintLight = Color(red: 236 / 255, green: 253 / 255, blue: 245 / 255)

    static func activePillBackground(for scheme: ColorScheme) -> Color {
        scheme == .dark ? emerald.opacity(0.20) : mintLight
    }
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
        case .topUp: return "充值/订阅"
        case .myOrders: return "我的订单"
        case .invoices: return "自助发票"
        case .redeem: return "兑换"
        case .tickets: return "支持工单"
        case .affiliate: return "邀请返利"
        }
    }

    var subtitle: String {
        switch self {
        case .dashboard: return "账户概览与运行状态"
        case .suppliers: return "查看与接入可用供应商"
        case .apiKeys: return "创建、管理与复制令牌"
        case .usageLogs: return "接口调用日志与额度消耗"
        case .mySubscriptions: return "当前已开通的订阅套餐"
        case .topUp: return "余额充值与购买订阅"
        case .myOrders: return "历史订单与支付记录"
        case .invoices: return "在线申请与下载发票"
        case .redeem: return "输入兑换码充入额度"
        case .tickets: return "提交支持工单与跟踪回复"
        case .affiliate: return "推广链接与返利明细"
        }
    }

    var systemImage: String {
        switch self {
        case .dashboard: return "square.grid.2x2"
        case .suppliers: return "storefront"
        case .apiKeys: return "key"
        case .usageLogs: return "chart.bar"
        case .mySubscriptions: return "creditcard"
        case .topUp: return "yensign.circle"
        case .myOrders: return "doc.text"
        case .invoices: return "doc.plaintext"
        case .redeem: return "gift"
        case .tickets: return "ticket"
        case .affiliate: return "person.2"
        }
    }

    var matchKeywords: [String] {
        switch self {
        case .apiKeys: return ["API 密钥", "API密钥"]
        default: return [title]
        }
    }

    static let workspaceItems: [ConsoleSection] = [.dashboard, .suppliers]
    static let apiItems: [ConsoleSection] = [.apiKeys, .usageLogs]
    static let subscriptionItems: [ConsoleSection] = [.mySubscriptions, .topUp]
    static let orderItems: [ConsoleSection] = [.myOrders, .invoices, .redeem]
    static let serviceItems: [ConsoleSection] = [.tickets, .affiliate]
}
