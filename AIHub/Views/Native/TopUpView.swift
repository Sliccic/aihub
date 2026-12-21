import SwiftUI

/// 充值 / 订阅 — 原生渲染 `/purchase`
/// 数据：`GET /payment/config`、`GET /payment/limits`、`POST /payment/orders`、
/// `POST /payment/orders/verify`、`POST /payment/orders/:id/cancel`。
struct TopUpView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.colorScheme) private var colorScheme

    @State private var config: PaymentConfig?
    @State private var limits: PaymentLimits?
    @State private var amountText: String = ""
    @State private var method: String = ""
    @State private var isLoading: Bool = false
    @State private var isSubmitting: Bool = false
    @State private var errorMessage: String?
    @State private var createdOrder: CreatedPaymentOrder?

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                balanceCard

                if let errorMessage = errorMessage {
                    DataErrorCard(message: errorMessage) {
                        Task { await reload() }
                    }
                }

                if isLoading && config == nil {
                    ProgressView().padding(.vertical, 30)
                } else if let config = config {
                    amountCard(config)
                    if !methods.isEmpty { methodCard }
                    submitButton(config)
                    if let notice = config.bonusNotice, !notice.isEmpty {
                        noticeCard(notice)
                    }
                } else {
                    EmptyHint(text: "充值功能当前未开启", detail: "管理员未启用在线充值")
                }
            }
            .padding(16)
        }
        .navigationTitle("充值 / 订阅")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { SafariToolbar(section: .topUp) }
        .refreshable { await reload() }
        .task {
            if config == nil { await reload() }
        }
        .sheet(item: $createdOrder) { order in
            PaymentSheet(order: order) {
                Task {
                    await session.loadProfile()
                    await reload()
                }
            }
        }
    }

    // MARK: 余额

    private var balanceCard: some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 4) {
                Text("当前余额")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(Money.usd(session.profile?.balance))
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(AIHubTheme.accent(for: colorScheme))
                if let frozen = session.profile?.frozenBalance, frozen > 0 {
                    Text("冻结中 \(Money.usd(frozen))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: 金额

    private func amountCard(_ config: PaymentConfig) -> some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("充值金额（美元）")
                    .font(.caption.weight(.semibold))
                TextField("输入金额", text: $amountText)
                    .keyboardType(.decimalPad)
                    .textFieldStyle(.roundedBorder)

                HStack(spacing: 8) {
                    ForEach([10.0, 50.0, 100.0, 200.0, 500.0], id: \.self) { preset in
                        Button {
                            amountText = String(format: "%.0f", preset)
                        } label: {
                            Text("\(Int(preset))")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    Capsule().fill(AIHubTheme.accent(for: colorScheme).opacity(0.12))
                                )
                                .foregroundStyle(AIHubTheme.accent(for: colorScheme))
                        }
                        .buttonStyle(.plain)
                    }
                }

                if let tiers = config.bonusTiers, !tiers.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(tiers) { tier in
                            Text("满 \(formatAmount(tier.minAmount)) 送 \(formatPercent(tier.bonusPercent))%")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if let hint = validationHint(config) {
                    Text(hint)
                        .font(.caption2)
                        .foregroundStyle(.orange)
                } else if let estimate = bonusEstimate(config) {
                    Text(estimate)
                        .font(.caption2)
                        .foregroundStyle(AIHubTheme.iconEmerald)
                }
            }
        }
    }

    private var methods: [String] {
        if let limits = limits, let map = limits.methods, !map.isEmpty {
            return map.keys.sorted()
        }
        return config?.enabledPaymentTypes ?? []
    }

    private func methodTitle(_ key: String) -> String {
        if let name = limits?.methods?[key]?.displayName, !name.isEmpty { return name }
        switch key.lowercased() {
        case "alipay": return "支付宝"
        case "wxpay", "wechat": return "微信支付"
        case "usdt": return "USDT"
        case "easypay": return "易支付"
        case "stripe": return "Stripe"
        case "airwallex": return "Airwallex"
        default: return key
        }
    }

    private var methodCard: some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 8) {
                Text("支付方式")
                    .font(.caption.weight(.semibold))
                HStack(spacing: 8) {
                    ForEach(methods, id: \.self) { item in
                        let selected = (method.isEmpty ? methods.first : method) == item
                        Button {
                            method = item
                        } label: {
                            Text(methodTitle(item))
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(
                                    Capsule().fill(selected
                                                   ? AIHubTheme.accent(for: colorScheme).opacity(0.18)
                                                   : AIHubTheme.pageBackground(for: colorScheme))
                                )
                                .foregroundStyle(selected ? AIHubTheme.accent(for: colorScheme) : .secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                if let selected = limits?.methods?[method.isEmpty ? (methods.first ?? "") : method] {
                    HStack(spacing: 10) {
                        if let currency = selected.currency { Text("币种 \(currency)") }
                        if let fee = selected.feeRate, fee > 0 { Text("手续费 \(formatPercent(fee))%") }
                        if let min = selected.singleMin, min > 0 { Text("单笔下限 \(formatAmount(min))") }
                        if let max = selected.singleMax, max > 0 { Text("单笔上限 \(formatAmount(max))") }
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func noticeCard(_ notice: String) -> some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 4) {
                Text("充值说明")
                    .font(.caption.weight(.semibold))
                Text(notice)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func submitButton(_ config: PaymentConfig) -> some View {
        Button {
            Task { await createOrder(config) }
        } label: {
            HStack {
                if isSubmitting { ProgressView().tint(.white) }
                Text(isSubmitting ? "创建订单中…" : "立即充值")
                    .font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(canSubmit(config) ? AIHubTheme.accent(for: colorScheme) : Color.secondary.opacity(0.3))
            )
            .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .disabled(!canSubmit(config) || isSubmitting)
    }

    // MARK: 校验

    private var amountValue: Double? {
        Double(amountText.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces))
    }

    private func canSubmit(_ config: PaymentConfig) -> Bool {
        guard config.enabled ?? true else { return false }
        guard let amount = amountValue, amount > 0 else { return false }
        guard validationHint(config) == nil else { return false }
        return !methods.isEmpty
    }

    private func validationHint(_ config: PaymentConfig) -> String? {
        guard let amount = amountValue else {
            return amountText.isEmpty ? nil : "请输入有效金额"
        }
        if let min = config.minAmount, min > 0, amount < min {
            return "最低充值 \(formatAmount(min))"
        }
        if let max = config.maxAmount, max > 0, amount > max {
            return "单笔最高 \(formatAmount(max))"
        }
        if let max = limits?.globalMax, max > 0, amount > max {
            return "单笔最高 \(formatAmount(max))"
        }
        if let min = limits?.globalMin, min > 0, amount < min {
            return "最低充值 \(formatAmount(min))"
        }
        return nil
    }

    private func bonusEstimate(_ config: PaymentConfig) -> String? {
        guard let amount = amountValue, amount > 0,
              let tiers = config.bonusTiers, !tiers.isEmpty else { return nil }
        let tier = tiers.filter { amount >= $0.minAmount }.max { $0.minAmount < $1.minAmount }
        guard let tier = tier, tier.bonusPercent > 0 else { return nil }
        if (config.bonusMode ?? "bonus") == "discount" {
            let pay = amount * (1 - tier.bonusPercent / 100)
            return String(format: "实付 %.2f，优惠 %.0f%%", pay, tier.bonusPercent)
        }
        let bonus = amount * tier.bonusPercent / 100
        return String(format: "到账 %.2f（含赠送 %.2f）", amount + bonus, bonus)
    }

    private func formatAmount(_ value: Double) -> String {
        value == value.rounded() ? String(format: "%.0f", value) : String(format: "%.2f", value)
    }

    private func formatPercent(_ value: Double) -> String {
        value == value.rounded() ? String(format: "%.0f", value) : String(format: "%.1f", value)
    }

    // MARK: 数据

    private func reload() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            config = try await APIClient.shared.get(PaymentConfig.self, path: "/payment/config")
            limits = try? await APIClient.shared.get(PaymentLimits.self, path: "/payment/limits")
            if method.isEmpty, let first = methods.first { method = first }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func createOrder(_ config: PaymentConfig) async {
        guard let amount = amountValue else { return }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        do {
            let payload = try await APIClient.shared.request(
                "POST", "/payment/orders",
                body: ["amount": amount,
                       "payment_type": method.isEmpty ? (methods.first ?? "") : method])
            let data = try JSONSerialization.data(withJSONObject: payload, options: [.fragmentsAllowed])
            let order = try JSONDecoder().decode(CreatedPaymentOrder.self, from: data)
            createdOrder = order
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - 支付弹层

private struct PaymentSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    let order: CreatedPaymentOrder
    let onPaid: () -> Void

    @State private var verifying: Bool = false
    @State private var cancelling: Bool = false
    @State private var statusText: String = ""
    @State private var errorMessage: String?
    @State private var openSafari: Bool = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    NativeCard {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("待支付")
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Text("订单 #\(order.orderID)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            HStack(spacing: 14) {
                                metric("应付", value: Money.usd(order.payAmount ?? order.amount))
                                if let bonus = order.bonusAmount, bonus > 0 {
                                    metric("赠送", value: Money.usd(bonus))
                                }
                            }
                            if let number = order.outTradeNo {
                                Text("单号 \(number)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                            if let expires = order.expiresAt {
                                Text("有效期至 \(DateParser.short(expires))")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    if let urlString = order.payUrl, let url = URL(string: urlString) {
                        NativeCard {
                            VStack(spacing: 10) {
                                if let qr = QRCodeRenderer.image(from: urlString) {
                                    Image(uiImage: qr)
                                        .interpolation(.none)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 180, height: 180)
                                }
                                Text("用另一台设备扫码，或在本机打开支付页")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Button {
                                    openSafari = true
                                } label: {
                                    Label("打开支付页", systemImage: "safari")
                                        .font(.subheadline.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .background(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .fill(AIHubTheme.accent(for: colorScheme))
                                        )
                                        .foregroundStyle(.white)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if let errorMessage = errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    if !statusText.isEmpty {
                        Text(statusText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 10) {
                        Button {
                            Task { await verify() }
                        } label: {
                            HStack {
                                if verifying { ProgressView() }
                                Text("我已完成支付")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(AIHubTheme.accent(for: colorScheme).opacity(0.15))
                            )
                            .foregroundStyle(AIHubTheme.accent(for: colorScheme))
                        }
                        .buttonStyle(.plain)
                        .disabled(verifying)

                        Button {
                            Task { await cancel() }
                        } label: {
                            HStack {
                                if cancelling { ProgressView() }
                                Text("取消订单")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.red.opacity(0.12))
                            )
                            .foregroundStyle(.red)
                        }
                        .buttonStyle(.plain)
                        .disabled(cancelling)
                    }
                }
                .padding(16)
            }
            .navigationTitle("支付订单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .fullScreenCover(isPresented: $openSafari) {
                if let urlString = order.payUrl, let url = URL(string: urlString) {
                    SafariView(url: url).ignoresSafeArea()
                }
            }
        }
        .presentationDetents([.large])
    }

    private func metric(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.subheadline.weight(.semibold))
        }
    }

    private func verify() async {
        guard let outTradeNo = order.outTradeNo, !outTradeNo.isEmpty else { return }
        verifying = true
        errorMessage = nil
        defer { verifying = false }
        do {
            _ = try await APIClient.shared.request("POST", "/payment/orders/verify",
                                                   body: ["out_trade_no": outTradeNo])
            let payload = try await APIClient.shared.request("GET", "/payment/orders/\(order.orderID)")
            let data = try JSONSerialization.data(withJSONObject: payload, options: [.fragmentsAllowed])
            let status = try JSONDecoder().decode(PaymentOrderStatus.self, from: data)
            let value = (status.status ?? "").uppercased()
            if value == "PAID" || value == "COMPLETED" || value == "SUCCESS" {
                onPaid()
                dismiss()
            } else {
                statusText = "服务端状态：\(StatusTone.label(status.status ?? "pending"))，稍后再试"
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func cancel() async {
        cancelling = true
        errorMessage = nil
        defer { cancelling = false }
        do {
            _ = try await APIClient.shared.request("POST", "/payment/orders/\(order.orderID)/cancel")
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}