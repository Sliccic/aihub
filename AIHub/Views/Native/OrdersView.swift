import SwiftUI

/// 我的订单 — native rendering of `/orders` (`GET /payment/orders/my`).
struct OrdersView: View {
    @Environment(\.colorScheme) private var colorScheme

    @State private var items: [PaymentOrderItem] = []
    @State private var page: Int = 1
    @State private var pages: Int = 0
    @State private var isLoading: Bool = false
    @State private var isLoadingMore: Bool = false
    @State private var errorMessage: String?
    @State private var pendingCancel: PaymentOrderItem?
    @State private var isCancelling: Bool = false

    private let pageSize = 20

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                if let errorMessage = errorMessage {
                    DataErrorCard(message: errorMessage) {
                        Task { await reload() }
                    }
                } else if isLoading && items.isEmpty {
                    ProgressView().padding(.vertical, 40)
                } else if items.isEmpty {
                    EmptyHint(text: "暂无订单", detail: "在网页版充值/订阅后，订单会出现在这里")
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(items) { item in
                            row(item)
                        }
                        if page < pages {
                            LoadMoreRow(isLoading: isLoadingMore) {
                                Task { await loadMore() }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .navigationTitle("我的订单")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { SafariToolbar(section: .myOrders) }
        .refreshable { await reload() }
        .task {
            if items.isEmpty { await reload() }
        }
        .alert(item: $pendingCancel) { order in
            Alert(
                title: Text("取消订单？"),
                message: Text("订单 \(order.outTradeNo) 将被取消，已支付金额请走退款流程。"),
                primaryButton: .destructive(Text("取消订单")) {
                    Task { await cancel(order) }
                },
                secondaryButton: .cancel(Text("返回"))
            )
        }
    }

    private func row(_ item: PaymentOrderItem) -> some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline) {
                    Text(Money.usd(item.payAmount))
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                        .foregroundStyle(AIHubTheme.accent(for: colorScheme))
                    StatusChip(text: StatusTone.label(item.status), tone: StatusTone.color(item.status))
                    Spacer()
                    if item.isCancellable {
                        Button("取消") {
                            pendingCancel = item
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.borderless)
                        .disabled(isCancelling)
                    }
                }

                if let bonus = item.bonusAmount, bonus > 0 {
                    Text("含赠送 \(Money.usd(bonus))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Text(item.outTradeNo)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                HStack(spacing: 10) {
                    Text(DateParser.short(item.createdAt))
                    if let type = item.orderType, !type.isEmpty {
                        Text(type == "subscription" ? "订阅" : "充值")
                    }
                    if let method = item.paymentType, !method.isEmpty {
                        Text(method)
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
    }

    private func query(page: Int) -> [URLQueryItem] {
        [
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "page_size", value: String(pageSize))
        ]
    }

    private func reload() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let result = try await APIClient.shared.get(Page<PaymentOrderItem>.self,
                                                       path: "/payment/orders/my",
                                                       query: query(page: 1))
            items = result.items
            page = result.page
            pages = result.pages
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadMore() async {
        guard !isLoadingMore, page < pages else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let result = try await APIClient.shared.get(Page<PaymentOrderItem>.self,
                                                        path: "/payment/orders/my",
                                                        query: query(page: page + 1))
            items.append(contentsOf: result.items)
            page = result.page
            pages = result.pages
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func cancel(_ order: PaymentOrderItem) async {
        isCancelling = true
        defer { isCancelling = false }
        do {
            _ = try await APIClient.shared.request("POST", "/payment/orders/\(order.id)/cancel")
            await reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}