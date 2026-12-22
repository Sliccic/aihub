import SwiftUI

/// 批量编辑 — 对齐网页「批量编辑」弹窗：勾选要改的字段，未勾选保持原值；
/// 站点没有批量接口，前端按每 5 个一组并发 PUT /keys/{id}。
struct KeyBulkEditSheet: View {
    let selectedIDs: [Int64]
    let groups: [KeyGroupOption]
    let onDone: (String) async -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var editGroup = false
    @State private var groupID: Int64?
    @State private var editStatus = false
    @State private var status = "active"
    @State private var editQuota = false
    @State private var quotaText = ""
    @State private var editRate = false
    @State private var rate5h = ""
    @State private var rate1d = ""
    @State private var rate7d = ""
    @State private var editExpiry = false
    @State private var expiryDate = Date().addingTimeInterval(30 * 24 * 3600)
    @State private var permanent = true
    @State private var editWhitelist = false
    @State private var whitelistText = ""
    @State private var editBlacklist = false
    @State private var blacklistText = ""

    @State private var showGroupPicker = false
    @State private var applying = false
    @State private var resultText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("已选择 \(selectedIDs.count) 个密钥") {
                    Text("勾选需要修改的字段，未勾选的字段保持原值。").font(.caption2).foregroundStyle(.secondary)
                }

                Section("分组与状态") {
                    Toggle("分组", isOn: $editGroup)
                    if editGroup {
                        Button {
                            showGroupPicker = true
                        } label: {
                            HStack {
                                Text(groupLabel).font(.caption)
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption2)
                            }
                        }
                    }
                    Toggle("状态", isOn: $editStatus)
                    if editStatus {
                        Picker("状态", selection: $status) {
                            Text("启用").tag("active")
                            Text("禁用").tag("inactive")
                        }
                        .pickerStyle(.segmented)
                    }
                }

                Section("额度与速率限制") {
                    Toggle("额度金额 (USD)", isOn: $editQuota)
                    if editQuota {
                        TextField("0 表示不限制；已用额度保持不变", text: $quotaText)
                            .keyboardType(.decimalPad)
                    }
                    Toggle("速率限制", isOn: $editRate)
                    if editRate {
                        TextField("5 小时限额 (USD)", text: $rate5h).keyboardType(.decimalPad)
                        TextField("日限额 (USD)", text: $rate1d).keyboardType(.decimalPad)
                        TextField("7 天限额 (USD)", text: $rate7d).keyboardType(.decimalPad)
                    }
                }

                Section("有效期") {
                    Toggle("过期时间", isOn: $editExpiry)
                    if editExpiry {
                        Toggle("永久有效", isOn: $permanent)
                        if !permanent {
                            DatePicker("过期时间", selection: $expiryDate, displayedComponents: .date)
                        }
                    }
                }

                Section {
                    Toggle("IP 白名单", isOn: $editWhitelist)
                    if editWhitelist {
                        TextEditor(text: $whitelistText)
                            .font(.system(size: 11, design: .monospaced))
                            .frame(minHeight: 56)
                    }
                    Toggle("IP 黑名单", isOn: $editBlacklist)
                    if editBlacklist {
                        TextEditor(text: $blacklistText)
                            .font(.system(size: 11, design: .monospaced))
                            .frame(minHeight: 56)
                    }
                } header: {
                    Text("IP 名单")
                } footer: {
                    Text("每行一个 IP 或 CIDR；留空将清空所选密钥的此项名单。").font(.caption2)
                }

                if let resultText {
                    Section { Text(resultText).font(.caption) }
                }
            }
            .navigationTitle("批量编辑")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if applying { ProgressView() } else {
                        Button("应用到 \(selectedIDs.count) 个密钥") { Task { await apply() } }
                            .disabled(!hasSelection)
                    }
                }
            }
            .sheet(isPresented: $showGroupPicker) {
                KeyGroupPickerSheet(title: "批量更换分组", groups: groups, allowsNone: true,
                                    multiSelect: false, initial: groupID.map { [$0] } ?? []) { result in
                    groupID = result.first
                }
            }
        }
    }

    private var hasSelection: Bool {
        editGroup || editStatus || editQuota || editRate || editExpiry || editWhitelist || editBlacklist
    }

    private var groupLabel: String {
        guard let groupID else { return "无分组" }
        return groups.first { $0.id == groupID }?.name ?? "#\(groupID)"
    }

    private func number(_ text: String) -> Double {
        Double(text.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces)) ?? 0
    }

    private func lines(_ text: String) -> [String] {
        text.split(whereSeparator: { $0 == "\n" || $0 == "," })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private func iso(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    private func apply() async {
        var body: [String: Any] = [:]
        if editGroup { body["group_id"] = groupID.map { $0 as Any } ?? NSNull() }
        if editStatus { body["status"] = status }
        if editQuota { body["quota"] = number(quotaText) }
        if editRate {
            body["rate_limit_5h"] = number(rate5h)
            body["rate_limit_1d"] = number(rate1d)
            body["rate_limit_7d"] = number(rate7d)
        }
        if editExpiry {
            body["expires_at"] = permanent ? NSNull() : iso(expiryDate)
        }
        if editWhitelist { body["ip_whitelist"] = lines(whitelistText) }
        if editBlacklist { body["ip_blacklist"] = lines(blacklistText) }

        guard !body.isEmpty else { return }
        applying = true
        defer { applying = false }

        let outcome = await KeysService.bulkUpdate(ids: selectedIDs, body: body)
        let message: String
        if outcome.failures.isEmpty {
            message = "已更新 \(outcome.succeeded.count) 个密钥"
        } else {
            let detail = outcome.failures.prefix(2)
                .map { "#\($0.0): \($0.1)" }
                .joined(separator: "；")
            message = "已更新 \(outcome.succeeded.count) 个密钥，\(outcome.failures.count) 个失败：\(detail)"
        }
        resultText = message
        Haptics.success()
        await onDone(message)
        dismiss()
    }
}
