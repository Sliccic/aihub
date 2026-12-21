import SwiftUI

enum AIHubTheme {
    // Exact tokens extracted from https://aihub.dog CSS & dashboard screenshots
    static let teal = Color(red: 13 / 255, green: 148 / 255, blue: 136 / 255)          // #0D9488
    static let tealBright = Color(red: 20 / 255, green: 184 / 255, blue: 166 / 255)    // #14B8A6
    static let tealDarkHighlight = Color(red: 45 / 255, green: 212 / 255, blue: 191 / 255) // #2DD4BF
    static let tealLightTint = Color(red: 240 / 255, green: 253 / 255, blue: 250 / 255)    // #F0FDFA

    static let iconEmerald = Color(red: 16 / 255, green: 185 / 255, blue: 129 / 255)   // #10B981
    static let iconBlue = Color(red: 59 / 255, green: 130 / 255, blue: 246 / 255)      // #3B82F6
    static let iconPurple = Color(red: 139 / 255, green: 92 / 255, blue: 246 / 255)    // #8B5CF6
    static let iconAmber = Color(red: 245 / 255, green: 158 / 255, blue: 11 / 255)     // #F59E0B
    static let iconIndigo = Color(red: 99 / 255, green: 102 / 255, blue: 241 / 255)    // #6366F1
    static let iconSky = Color(red: 14 / 255, green: 165 / 255, blue: 233 / 255)       // #0EA5E9
    static let iconRose = Color(red: 244 / 255, green: 63 / 255, blue: 94 / 255)       // #F43F5E

    static let lightBgTL = Color(red: 237 / 255, green: 246 / 255, blue: 246 / 255)    // #EDF6F6
    static let lightBgMid = Color(red: 225 / 255, green: 244 / 255, blue: 244 / 255)   // #E1F4F4
    static let lightBgBR = Color(red: 242 / 255, green: 248 / 255, blue: 250 / 255)    // #F2F8FA

    static let darkBg = Color(red: 2 / 255, green: 6 / 255, blue: 23 / 255)            // #020617
    static let darkBgTint = Color(red: 8 / 255, green: 26 / 255, blue: 38 / 255)       // #081A26
    static let darkSurface = Color(red: 15 / 255, green: 23 / 255, blue: 42 / 255)     // #0F172A
    static let lightBorder = Color(red: 229 / 255, green: 231 / 255, blue: 235 / 255)  // #E5E7EB
    static let darkBorder = Color(red: 30 / 255, green: 41 / 255, blue: 59 / 255)      // #1E293B

    static func accent(for scheme: ColorScheme) -> Color {
        scheme == .dark ? tealDarkHighlight : teal
    }

    static func pageGradient(for scheme: ColorScheme) -> LinearGradient {
        if scheme == .dark {
            return LinearGradient(colors: [darkBg, darkBgTint, darkSurface],
                                  startPoint: .topLeading,
                                  endPoint: .bottomTrailing)
        }
        return LinearGradient(colors: [lightBgTL, lightBgMid, lightBgBR],
                              startPoint: .topLeading,
                              endPoint: .bottomTrailing)
    }

    static func pageBackground(for scheme: ColorScheme) -> Color {
        scheme == .dark ? darkBg : lightBgTL
    }

    static func cardBackground(for scheme: ColorScheme) -> Color {
        scheme == .dark ? darkSurface : .white
    }

    static func separator(for scheme: ColorScheme) -> Color {
        scheme == .dark ? darkBorder : lightBorder
    }

    static func activePill(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 19 / 255, green: 78 / 255, blue: 74 / 255).opacity(0.32)
            : tealLightTint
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

/// One section == one route of the live aihub.dog console.
///
/// `path` is copied verbatim from the site's own vue-router table
/// (`frontend/src/router/*`), so tapping a section navigates to the exact same
/// screen the website's sidebar entry points at. No text matching, no guessing.
enum ConsoleSection: String, CaseIterable, Identifiable {
    case dashboard
    case providers
    case apiKeys
    case usageLogs
    case keyUsage
    case availableChannels
    case channelStatus
    case batchImage
    case mySubscriptions
    case topUp
    case myOrders
    case invoices
    case redeem
    case tickets
    case affiliate
    case profile

    var id: String { rawValue }

    /// Authoritative SPA path on https://aihub.dog
    var path: String {
        switch self {
        case .dashboard: return "/dashboard"
        case .providers: return "/providers"
        case .apiKeys: return "/keys"
        case .usageLogs: return "/usage"
        case .keyUsage: return "/key-usage"
        case .availableChannels: return "/available-channels"
        case .channelStatus: return "/monitor"
        case .batchImage: return "/batch-image"
        case .mySubscriptions: return "/subscriptions"
        case .topUp: return "/purchase"
        case .myOrders: return "/orders"
        case .invoices: return "/invoices"
        case .redeem: return "/redeem"
        case .tickets: return "/tickets"
        case .affiliate: return "/affiliate"
        case .profile: return "/profile"
        }
    }

    /// vue-router `name` of the same route, used by the parity inspector.
    var routeName: String {
        switch self {
        case .dashboard: return "Dashboard"
        case .providers: return "ProviderHall"
        case .apiKeys: return "Keys"
        case .usageLogs: return "Usage"
        case .keyUsage: return "KeyUsage"
        case .availableChannels: return "UserAvailableChannels"
        case .channelStatus: return "ChannelStatus"
        case .batchImage: return "BatchImageGuide"
        case .mySubscriptions: return "Subscriptions"
        case .topUp: return "PurchaseSubscription"
        case .myOrders: return "OrderList"
        case .invoices: return "Invoices"
        case .redeem: return "Redeem"
        case .tickets: return "Tickets"
        case .affiliate: return "Affiliate"
        case .profile: return "Profile"
        }
    }

    var title: String {
        switch self {
        case .dashboard: return "仪表盘"
        case .providers: return "供应商大厅"
        case .apiKeys: return "API 密钥"
        case .usageLogs: return "使用记录"
        case .keyUsage: return "额度使用"
        case .availableChannels: return "可用渠道"
        case .channelStatus: return "渠道状态"
        case .batchImage: return "批量生图"
        case .mySubscriptions: return "我的订阅"
        case .topUp: return "充值 / 订阅"
        case .myOrders: return "我的订单"
        case .invoices: return "自助发票"
        case .redeem: return "兑换额度"
        case .tickets: return "支持工单"
        case .affiliate: return "邀请返利"
        case .profile: return "个人资料"
        }
    }

    var shortTitle: String {
        switch self {
        case .providers: return "供应商"
        case .apiKeys: return "密钥"
        case .usageLogs: return "用量"
        case .mySubscriptions: return "订阅"
        case .topUp: return "充值"
        case .channelStatus: return "渠道"
        case .availableChannels: return "渠道"
        default: return title
        }
    }

    var subtitle: String {
        switch self {
        case .dashboard: return "余额、今日消耗与账户概览"
        case .providers: return "浏览并接入可用供应商"
        case .apiKeys: return "创建、复制与管理令牌"
        case .usageLogs: return "调用日志与额度消耗"
        case .keyUsage: return "单个令牌的额度消耗"
        case .availableChannels: return "查看当前可用渠道"
        case .channelStatus: return "渠道实时可用状态"
        case .batchImage: return "批量图片生成指南"
        case .mySubscriptions: return "查看已开通的订阅方案"
        case .topUp: return "账户余额充值与购买套餐"
        case .myOrders: return "历史订单与支付状态"
        case .invoices: return "在线申请与下载电子发票"
        case .redeem: return "使用兑换码充入账户额度"
        case .tickets: return "提交支持工单与查看回复"
        case .affiliate: return "分享邀请链接与返利明细"
        case .profile: return "账号资料与安全设置"
        }
    }

    var systemImage: String {
        switch self {
        case .dashboard: return "square.grid.2x2"
        case .providers: return "storefront"
        case .apiKeys: return "key"
        case .usageLogs: return "chart.bar"
        case .keyUsage: return "chart.line.uptrend.xyaxis"
        case .availableChannels: return "antenna.radiowaves.left.and.right"
        case .channelStatus: return "waveform.path.ecg"
        case .batchImage: return "photo.stack"
        case .mySubscriptions: return "creditcard"
        case .topUp: return "yensign.circle"
        case .myOrders: return "doc.text"
        case .invoices: return "newspaper"
        case .redeem: return "gift"
        case .tickets: return "ticket"
        case .affiliate: return "person.2"
        case .profile: return "person.crop.circle"
        }
    }

    var iconColor: Color {
        switch self {
        case .dashboard, .mySubscriptions: return AIHubTheme.iconEmerald
        case .providers, .myOrders: return AIHubTheme.iconBlue
        case .apiKeys, .tickets: return AIHubTheme.iconSky
        case .usageLogs, .invoices, .keyUsage: return AIHubTheme.iconIndigo
        case .topUp, .batchImage: return AIHubTheme.iconAmber
        case .redeem: return AIHubTheme.iconPurple
        case .affiliate, .profile: return AIHubTheme.iconRose
        case .availableChannels, .channelStatus: return AIHubTheme.iconBlue
        }
    }

    /// Sections that have a first-class native screen.
    var hasNativeScreen: Bool {
        switch self {
        case .dashboard, .apiKeys, .redeem, .profile,
             .usageLogs, .mySubscriptions, .myOrders,
             .channelStatus, .affiliate, .invoices, .tickets,
             .providers, .topUp, .keyUsage, .availableChannels, .batchImage:
            return true
        default:
            return false
        }
    }

    static let workspaceItems: [ConsoleSection] = [.dashboard, .providers]
    static let apiItems: [ConsoleSection] = [.apiKeys, .usageLogs]
    static let subscriptionItems: [ConsoleSection] = [.mySubscriptions, .topUp]
    static let orderItems: [ConsoleSection] = [.myOrders, .invoices, .redeem]
    static let serviceItems: [ConsoleSection] = [.tickets, .affiliate]
    static let extraItems: [ConsoleSection] = [.profile, .keyUsage, .availableChannels, .channelStatus, .batchImage]
}