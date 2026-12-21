import SwiftUI

/// Single source of truth for "does this section render natively or in the
/// webview?". Every entry point (tab pill, 资产 list, 我的 list, dashboard
/// quick links) routes through here so a section can never be native in one
/// place and a webview in another.
struct SectionDestination: View {
    let section: ConsoleSection

    var body: some View {
        switch section {
        case .dashboard:
            DashboardView()
        case .providers:
            ProviderHallView()
        case .apiKeys:
            KeysView()
        case .redeem:
            RedeemView()
        case .profile:
            ProfileView()
        case .usageLogs:
            UsageView()
        case .mySubscriptions:
            SubscriptionsView()
        case .myOrders:
            OrdersView()
        case .channelStatus:
            ChannelStatusView()
        case .affiliate:
            AffiliateView()
        case .invoices:
            InvoicesView()
        case .tickets:
            TicketsView()
        case .topUp:
            TopUpView()
        case .keyUsage:
            KeyUsageView()
        case .availableChannels:
            AvailableChannelsView()
        case .batchImage:
            BatchImageView()
        default:
            WebRouteView(section: section)
        }
    }
}