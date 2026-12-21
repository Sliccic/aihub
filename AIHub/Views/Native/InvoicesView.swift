import SwiftUI

/// 发票 — native rendering of `/invoices`
/// (`GET /invoices/eligible-orders`, `GET /invoices/my`, `POST /invoices`).
struct InvoicesView: View {
    @Environment(\.colorScheme) private var colorScheme

    private enum Tab: String, CaseIterable, Identifiable {
        case eligible = "可开票订单"
        case applications = "我的申请"

        var id: String { rawValue }
    }

    @State private var tab: Tab = .eligible
    @State private var eligible: [InvoiceEligibleOrder] = []
    @State private var applications: [InvoiceApplication] = []
    @State private var selected: Set<Int64> = []
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?
    @State private var showForm: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                ForEach(Tab.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.top, 8)

            ScrollView {
                VStack(spacing: 10) {
                    if let errorMessage = errorMessage {
                        DataErrorCard(message: errorMessage) {
                            Task { await reload() }
                        }
                    } else if isLoading && eligible.isEmpty && applications.isEmpty {
                        ProgressView().padding(.vertical, 40)
                    } else if tab == .eligible {
                        eligibleContent
                    } else {
                        applicationsContent
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 96)
            }
        }
        .navigationTitle("发票")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { SafariToolbar(section: .invoices) }
        .refreshable { await reload() }
        .task {
            if eligible.isEmpty && applications.isEmpty { await reload() }
        }
        .safeAreaInset(edge: .bottom) {
            if tab == .eligible && !selected.isEmpty {
                selectionBar
            }
        }
        .sheet(isPresented: $showForm) {
            InvoiceApplySheet(orderIDs: Array(selected),
                              totalAmount: selectedTotal,
                              onSubmitted: {
                                  selected = []
                                  tab = .applications
                                  Task { await reload() }
                              })
        }
    }

    // MARK: Eligible

    @ViewBuilder
    private var eligibleContent: some View {
        if eligible.isEmpty {
            EmptyHint(text: "暂无可开票订单",
                      detail: "已完成且达到开票门槛的订单才会出现在这里")
        } else {
            ForEach(eligible) { order in
                Button {
                    if selected.contains(order.id) {
                        selected.remove(order.id)
                    } else {
                        selected.insert(order.id)
                    }
                } label: {
                    NativeCard {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: selected.contains(order.id)
                                  ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selected.contains(order.id)
                                                 ? AIHubTheme.accent(for: colorScheme) : .secondary)
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(Money.usd(order.amount))
                                        .font(.subheadline.weight(.semibold))
                                    Spacer()
                                    Text(DateParser.short(order.createdAt))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                if let tradeNo = order.tradeNo, !tradeNo.isEmpty {
                                    Text(tradeNo)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var selectedTotal: Double {
        eligible.filter { selected.contains($0.id) }.reduce(0) { $0 + $1.amount }
    }

    private var selectionBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("已选 \(selected.count) 单")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(Money.usd(selectedTotal))
                    .font(.subheadline.weight(.bold))
            }
            Spacer()
            Button("申请开票") { showForm = true }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.borderedProminent)
                .tint(AIHubTheme.accent(for: colorScheme))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
    }

    // MARK: Applications

    @ViewBuilder
    private var applicationsContent: some View {
        if applications.isEmpty {
            EmptyHint(text: "暂无开票申请", detail: "提交后可在这里查看处理进度")
        } else {
            ForEach(applications) { item in
                NativeCard {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(Money.usd(item.amount))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AIHubTheme.accent(for: colorScheme))
                            StatusChip(text: invoiceStatusLabel(item.status),
                                       tone: StatusTone.color(item.status))
                            Spacer()
                            Text(DateParser.short(item.createdAt))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Text("\(item.displayOrderCount) 个订单")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        if let title = item.companyTitle, !title.isEmpty {
                            Text("抬头 \(title)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if let tax = item.taxNumber, !tax.isEmpty {
                            Text("税号 \(tax)")
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if let completed = item.completedAt, !completed.isEmpty {
                            Text("处理完成 \(DateParser.short(completed))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func invoiceStatusLabel(_ status: String) -> String {
        switch status.lowercased() {
        case "pending": return "处理中"
        case "processed", "completed", "done", "issued": return "已开具"
        case "rejected", "failed": return "已驳回"
        default: return status
        }
    }

    // MARK: Data

    private func pageQuery(_ page: Int) -> [URLQueryItem] {
        [URLQueryItem(name: "page", value: String(page)),
         URLQueryItem(name: "page_size", value: "50")]
    }

    private func reload() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let eligiblePayload = try await APIClient.shared.request(
                "GET", "/invoices/eligible-orders", query: pageQuery(1))
            if let paged = try? APIClient.decode(Page<InvoiceEligibleOrder>.self, from: eligiblePayload) {
                eligible = paged.items
            } else if let plain = try? APIClient.decode([InvoiceEligibleOrder].self, from: eligiblePayload) {
                eligible = plain
            } else {
                eligible = []
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        do {
            let myPayload = try await APIClient.shared.request(
                "GET", "/invoices/my", query: pageQuery(1))
            if let paged = try? APIClient.decode(Page<InvoiceApplication>.self, from: myPayload) {
                applications = paged.items
            } else if let plain = try? APIClient.decode([InvoiceApplication].self, from: myPayload) {
                applications = plain
            } else {
                applications = []
            }
        } catch {
            if errorMessage == nil { errorMessage = error.localizedDescription }
        }
    }
}

// MARK: - 申请表单

private struct InvoiceApplySheet: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    let orderIDs: [Int64]
    let totalAmount: Double
    let onSubmitted: () -> Void

    @State private var email: String = ""
    @State private var companyTitle: String = ""
    @State private var taxNumber: String = ""
    @State private var userNote: String = ""
    @State private var isSubmitting: Bool = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("已选订单", value: "\(orderIDs.count) 个")
                    LabeledContent("开票金额", value: Money.usd(totalAmount))
                }

                Section("接收邮箱") {
                    TextField("name@company.com", text: $email)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Section("抬头与税号（可选）") {
                    TextField("公司抬头", text: $companyTitle)
                    TextField("纳税人识别号", text: $taxNumber)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("备注", text: $userNote, axis: .vertical)
                        .lineLimit(1...3)
                }

                if let errorMessage = errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("申请开票")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await submit() }
                    } label: {
                        if isSubmitting { ProgressView() } else { Text("提交") }
                    }
                    .disabled(isSubmitting || !isValidEmail(email) || orderIDs.isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func isValidEmail(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.contains("@"), trimmed.contains("."), !trimmed.contains(" ") else { return false }
        return true
    }

    private func submit() async {
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }

        var body: [String: Any] = [
            "payment_order_ids": orderIDs,
            "email": email.trimmingCharacters(in: .whitespacesAndNewlines)
        ]
        if !companyTitle.isEmpty { body["company_title"] = companyTitle }
        if !taxNumber.isEmpty { body["tax_number"] = taxNumber }
        let note = userNote.trimmingCharacters(in: .whitespacesAndNewlines)
        if !note.isEmpty { body["user_note"] = note }

        do {
            _ = try await APIClient.shared.request("POST", "/invoices", body: body)
            onSubmitted()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}