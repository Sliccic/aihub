import SwiftUI
import UIKit

/// 创建 / 编辑密钥的完整表单 — 对齐网页弹窗：
/// 名称、分组（按厂商分组）、状态、自定义密钥、IP 白/黑名单、额度、速率限制（5h/1d/7d）、
/// 最大倍率、倍率变动通知、模型限制、有效期，以及「自动故障转移」的开关、策略、
/// 优先级/排除分组、回切策略与质量门槛。
enum KeyEditorTarget: Identifiable {
    case create
    case edit(APIKeyItem)

    var id: String {
        switch self {
        case .create: return "create"
        case .edit(let key): return "edit-\(key.id)"
        }
    }

    var key: APIKeyItem? {
        if case .edit(let key) = self { return key }
        return nil
    }
}

struct KeyEditorSheet: View {
    let target: KeyEditorTarget
    let groups: [KeyGroupOption]
    let onSaved: (APIKeyItem?) async -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var groupID: Int64?
    @State private var status = "active"

    @State private var useCustomKey = false
    @State private var customKey = ""

    @State private var ipRestrictionEnabled = false
    @State private var ipWhitelistText = ""
    @State private var ipBlacklistText = ""

    @State private var quotaEnabled = false
    @State private var quotaText = ""

    @State private var rateLimitEnabled = false
    @State private var rate5hText = ""
    @State private var rate1dText = ""
    @State private var rate7dText = ""

    @State private var maxMultiplierText = ""

    @State private var rateNotifyEnabled = false

    @State private var modelRestrictionEnabled = false
    @State private var modelsText = ""

    /// 0 = 永久有效，1 = N 天后，2 = 指定日期
    @State private var expiryMode = 0
    @State private var expiryDaysText = "30"
    @State private var expiryDate = Date().addingTimeInterval(30 * 24 * 3600)

    @State private var failoverEnabled = false
    @State private var failoverStrategy = "real_price"
    @State private var failoverImplicitStrategy = "real_price"
    @State private var failoverRecoveryMode = "cache_preferred"
    @State private var failoverMinImprovement = "15"
    @State private var failoverCooldown = "10"
    @State private var failoverAllowOther = true
    @State private var failoverRequireDetection = false
    @State private var failoverSkipHallWarnings = false
    @State private var failoverSkipInputWarning = false
    @State private var failoverRequiredModelsText = ""
    @State private var failoverGroupIDs: [Int64] = []
    @State private var failoverExcludedIDs: [Int64] = []

    @State private var showGroupPicker = false
    @State private var showPriorityPicker = false
    @State private var showExcludedPicker = false

    @State private var saving = false
    @State private var errorText: String?

    private var isEdit: Bool { target.key != nil }

    private var customKeyError: String? {
        guard useCustomKey, !customKey.isEmpty else { return nil }
        if customKey.count < 16 { return "自定义密钥至少需要 16 个字符" }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-")
        if customKey.unicodeScalars.contains(where: { !allowed.contains($0) }) {
            return "自定义密钥只能包含字母、数字、下划线和连字符"
        }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                basicSection
                keySection
                restrictionSection
                expirationSection
                failoverSection
                if let errorText {
                    Section {
                        Text(errorText).font(.caption).foregroundStyle(AIHubTheme.iconRose)
                    }
                }
            }
            .navigationTitle(isEdit ? "编辑密钥" : "创建密钥")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saving {
                        ProgressView()
                    } else {
                        Button("保存") { Task { await save() } }
                            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || customKeyError != nil)
                    }
                }
            }
            .sheet(isPresented: $showGroupPicker) {
                KeyGroupPickerSheet(title: "选择分组", groups: groups, allowsNone: true,
                                    multiSelect: false, initial: groupID.map { [$0] } ?? []) { result in
                    groupID = result.first
                }
            }
            .sheet(isPresented: $showPriorityPicker) {
                KeyGroupPickerSheet(title: "优先分组顺序", groups: groups, allowsNone: true,
                                    multiSelect: true, initial: Set(failoverGroupIDs)) { result in
                    failoverGroupIDs = Array(result)
                }
            }
            .sheet(isPresented: $showExcludedPicker) {
                KeyGroupPickerSheet(title: "排除分组", groups: groups, allowsNone: true,
                                    multiSelect: true, initial: Set(failoverExcludedIDs)) { result in
                    failoverExcludedIDs = Array(result)
                }
            }
            .onAppear(perform: loadInitial)
        }
    }

    // MARK: - Sections

    private var basicSection: some View {
        Section("基本") {
            TextField("名称", text: $name)
            Button {
                showGroupPicker = true
            } label: {
                HStack {
                    Text("分组").foregroundStyle(.primary)
                    Spacer()
                    Text(groupLabel).font(.caption).foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
                }
            }
            Picker("状态", selection: $status) {
                Text("活跃").tag("active")
                Text("已停用").tag("inactive")
            }
            .pickerStyle(.segmented)
        }
    }

    private var groupLabel: String {
        guard let groupID else { return "无分组" }
        guard let group = groups.first(where: { $0.id == groupID }) else { return "#\(groupID)" }
        let multiplier = group.rateMultiplier.map { String(format: " ×%.4g", $0) } ?? ""
        return group.name + multiplier
    }

    private var keySection: some View {
        Section {
            if isEdit, let key = target.key {
                HStack {
                    Text(key.key).font(.system(size: 10, design: .monospaced))
                        .lineLimit(1)
                    Spacer()
                    Button {
                        UIPasteboard.general.string = key.key
                        Haptics.success()
                    } label: {
                        Image(systemName: "doc.on.doc").font(.caption)
                    }
                    .buttonStyle(.plain)
                }
            }
            Toggle("自定义密钥", isOn: $useCustomKey)
            if useCustomKey {
                TextField("至少 16 位，字母/数字/下划线/连字符", text: $customKey)
                    .font(.system(size: 12, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if let customKeyError {
                    Text(customKeyError).font(.caption2).foregroundStyle(AIHubTheme.iconRose)
                }
            }
        } header: {
            Text("密钥")
        } footer: {
            Text(isEdit ? "留空则保持现有密钥不变。" : "不填则站点自动生成 sk- 开头的密钥。")
                .font(.caption2)
        }
    }

    private var restrictionSection: some View {
        Section("限制") {
            Toggle("IP 限制", isOn: $ipRestrictionEnabled)
            if ipRestrictionEnabled {
                VStack(alignment: .leading, spacing: 4) {
                    Text("IP 白名单（每行一个 IP 或 CIDR）").font(.caption2).foregroundStyle(.secondary)
                    TextEditor(text: $ipWhitelistText)
                        .font(.system(size: 11, design: .monospaced))
                        .frame(minHeight: 60)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("IP 黑名单（每行一个 IP 或 CIDR）").font(.caption2).foregroundStyle(.secondary)
                    TextEditor(text: $ipBlacklistText)
                        .font(.system(size: 11, design: .monospaced))
                        .frame(minHeight: 60)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }

            Toggle("额度限制", isOn: $quotaEnabled)
            if quotaEnabled {
                TextField("额度金额 (USD)，0 = 不限制", text: $quotaText)
                    .keyboardType(.decimalPad)
            }

            Toggle("速率限制", isOn: $rateLimitEnabled)
            if rateLimitEnabled {
                TextField("5 小时限额 (USD)", text: $rate5hText).keyboardType(.decimalPad)
                TextField("日限额 (USD)", text: $rate1dText).keyboardType(.decimalPad)
                TextField("7 天限额 (USD)", text: $rate7dText).keyboardType(.decimalPad)
            }

            HStack {
                Text("最大倍率")
                Spacer()
                TextField("0 = 不限制，例如 0.07", text: $maxMultiplierText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 170)
            }

            Toggle("分组倍率变动邮件通知", isOn: $rateNotifyEnabled)

            Toggle("限制模型使用", isOn: $modelRestrictionEnabled)
            if modelRestrictionEnabled {
                VStack(alignment: .leading, spacing: 4) {
                    Text("每行一个精确模型 ID；留空 = 不限制").font(.caption2).foregroundStyle(.secondary)
                    TextEditor(text: $modelsText)
                        .font(.system(size: 11, design: .monospaced))
                        .frame(minHeight: 60)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }
        }
    }

    private var expirationSection: some View {
        Section("密钥有效期") {
            Picker("有效期", selection: $expiryMode) {
                Text("永久有效").tag(0)
                Text("N 天后").tag(1)
                Text("指定日期").tag(2)
            }
            .pickerStyle(.segmented)
            if expiryMode == 1 {
                TextField("天数", text: $expiryDaysText).keyboardType(.numberPad)
            }
            if expiryMode == 2 {
                DatePicker("过期时间", selection: $expiryDate, displayedComponents: .date)
            }
        }
    }

    private var failoverSection: some View {
        Section {
            Toggle("启用故障转移", isOn: $failoverEnabled)
            if failoverEnabled {
                Picker("选择后备分组的策略", selection: $failoverStrategy) {
                    Text("最低实际价格").tag("real_price")
                    Text("最低倍率").tag("lowest_rate")
                    Text("最快首字").tag("fastest")
                    Text("最高可用率").tag("highest_availability")
                    Text("最高缓存命中").tag("highest_cache_hit_rate")
                    Text("手动优先级").tag("manual")
                }
                Picker("其余分组排序", selection: $failoverImplicitStrategy) {
                    Text("最低实际价格").tag("real_price")
                    Text("最低倍率").tag("lowest_rate")
                    Text("最快首字").tag("fastest")
                    Text("最高可用率").tag("highest_availability")
                    Text("最高缓存命中").tag("highest_cache_hit_rate")
                }
                Toggle("允许其他符合条件的分组作为后备", isOn: $failoverAllowOther)

                Button {
                    showPriorityPicker = true
                } label: {
                    HStack {
                        Text("优先分组顺序").foregroundStyle(.primary)
                        Spacer()
                        Text("\(failoverGroupIDs.count) 个").font(.caption).foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                if !failoverGroupIDs.isEmpty {
                    Text(failoverGroupIDs.map(groupName).joined(separator: " → "))
                        .font(.caption2).foregroundStyle(.secondary)
                }

                Button {
                    showExcludedPicker = true
                } label: {
                    HStack {
                        Text("绝不使用这些分组").foregroundStyle(.primary)
                        Spacer()
                        Text("\(failoverExcludedIDs.count) 个").font(.caption).foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                if !failoverExcludedIDs.isEmpty {
                    Text(failoverExcludedIDs.map(groupName).joined(separator: "、"))
                        .font(.caption2).foregroundStyle(.secondary)
                }

                Picker("回切策略", selection: $failoverRecoveryMode) {
                    Text("保持当前主分组").tag("cache_preferred")
                    Text("自然回切").tag("natural_recovery")
                }
                HStack {
                    Text("最低改善幅度 (%)")
                    Spacer()
                    TextField("15", text: $failoverMinImprovement)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 90)
                }
                HStack {
                    Text("回切冷却 (分钟)")
                    Spacer()
                    TextField("10", text: $failoverCooldown)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 90)
                }

                Toggle("仅切换到「检测通过」的分组", isOn: $failoverRequireDetection)
                Toggle("跳过供应商大厅黄色警告分组", isOn: $failoverSkipHallWarnings)
                Toggle("跳过有上报输入量警告的分组", isOn: $failoverSkipInputWarning)

                VStack(alignment: .leading, spacing: 4) {
                    Text("还要求这些模型（每行一个）").font(.caption2).foregroundStyle(.secondary)
                    TextEditor(text: $failoverRequiredModelsText)
                        .font(.system(size: 11, design: .monospaced))
                        .frame(minHeight: 54)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }
        } header: {
            Text("自动故障转移")
        } footer: {
            Text("候选分组只影响切换目标，不会改变当前分组或模型权限。")
                .font(.caption2)
        }
    }

    private func groupName(_ id: Int64) -> String {
        groups.first { $0.id == id }?.name ?? "#\(id)"
    }

    // MARK: - 初始化 / 保存

    private func loadInitial() {
        guard let key = target.key else {
            if groupID == nil { groupID = nil }
            return
        }
        name = key.name
        groupID = key.groupID
        status = key.status == "active" ? "active" : "inactive"
        ipRestrictionEnabled = key.hasIPRestriction
        ipWhitelistText = (key.ipWhitelist ?? []).joined(separator: "\n")
        ipBlacklistText = (key.ipBlacklist ?? []).joined(separator: "\n")
        quotaEnabled = (key.quota ?? 0) > 0
        quotaText = (key.quota ?? 0) > 0 ? String(format: "%.2f", key.quota ?? 0) : ""
        rateLimitEnabled = key.hasRateLimit
        rate5hText = (key.rateLimit5h ?? 0) > 0 ? String(format: "%.2f", key.rateLimit5h ?? 0) : ""
        rate1dText = (key.rateLimit1d ?? 0) > 0 ? String(format: "%.2f", key.rateLimit1d ?? 0) : ""
        rate7dText = (key.rateLimit7d ?? 0) > 0 ? String(format: "%.2f", key.rateLimit7d ?? 0) : ""
        maxMultiplierText = (key.maxRateMultiplier ?? 0) > 0
            ? String(format: "%.4g", key.maxRateMultiplier ?? 0) : ""
        rateNotifyEnabled = key.rateChangeNotifyEnabled == true
        modelRestrictionEnabled = !(key.modelRestrictions ?? []).isEmpty
        modelsText = (key.modelRestrictions ?? []).joined(separator: "\n")
        expiryMode = key.expiresAt == nil ? 0 : 2
        if let expires = key.expiresAt, let date = DateParser.parse(expires) {
            expiryDate = date
        }
        failoverEnabled = key.failoverEnabled == true
        failoverStrategy = key.failoverStrategy ?? "real_price"
        failoverImplicitStrategy = key.failoverImplicitStrategy ?? "real_price"
        failoverRecoveryMode = key.failoverRecoveryMode ?? "cache_preferred"
        failoverMinImprovement = String(format: "%.4g", key.failoverRecoveryMinImprovementPercent ?? 15)
        failoverCooldown = String(format: "%.0f", key.failoverRecoveryCooldownMinutes ?? 10)
        failoverAllowOther = key.failoverAllowOtherGroups ?? true
        failoverRequireDetection = key.failoverRequireModelDetectionPassed == true
        failoverSkipHallWarnings = key.failoverSkipHallWarnings == true
        failoverSkipInputWarning = key.failoverSkipInputWarning == true
        failoverRequiredModelsText = (key.failoverRequiredModels ?? []).joined(separator: "\n")
        failoverGroupIDs = key.failoverGroupIDs ?? []
        failoverExcludedIDs = key.failoverExcludedGroupIDs ?? []
    }

    private func lines(_ text: String) -> [String] {
        text.split(whereSeparator: { $0 == "\n" || $0 == "," || $0 == " " })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private func number(_ text: String) -> Double? {
        Double(text.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces))
    }

    private func save() async {
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        guard !trimmedName.isEmpty else {
            errorText = "请输入名称"
            return
        }
        saving = true
        errorText = nil
        defer { saving = false }

        var body: [String: Any] = [:]
        body["name"] = trimmedName
        body["status"] = status
        if let groupID {
            body["group_id"] = groupID
        } else if isEdit {
            body["group_id"] = NSNull()
        }
        body["max_rate_multiplier"] = number(maxMultiplierText) ?? 0
        body["rate_change_notify_enabled"] = rateNotifyEnabled

        if useCustomKey, !customKey.isEmpty {
            body["custom_key"] = customKey
        }
        body["ip_whitelist"] = ipRestrictionEnabled ? lines(ipWhitelistText) : []
        body["ip_blacklist"] = ipRestrictionEnabled ? lines(ipBlacklistText) : []
        body["quota"] = quotaEnabled ? (number(quotaText) ?? 0) : 0
        body["rate_limit_5h"] = rateLimitEnabled ? (number(rate5hText) ?? 0) : 0
        body["rate_limit_1d"] = rateLimitEnabled ? (number(rate1dText) ?? 0) : 0
        body["rate_limit_7d"] = rateLimitEnabled ? (number(rate7dText) ?? 0) : 0
        body["model_restrictions"] = modelRestrictionEnabled ? lines(modelsText) : []

        switch expiryMode {
        case 0:
            if isEdit { body["expires_at"] = NSNull() }
        case 1:
            let days = Int(expiryDaysText) ?? 30
            if isEdit {
                let date = Calendar.current.date(byAdding: .day, value: days, to: Date()) ?? Date()
                body["expires_at"] = iso(date)
            } else {
                body["expires_in_days"] = days
            }
        default:
            body["expires_at"] = iso(expiryDate)
        }

        body["failover_enabled"] = failoverEnabled
        if failoverEnabled {
            body["failover_strategy"] = failoverStrategy
            body["failover_implicit_strategy"] = failoverImplicitStrategy
            body["failover_recovery_mode"] = failoverRecoveryMode
            body["failover_recovery_min_improvement_percent"] = number(failoverMinImprovement) ?? 15
            body["failover_recovery_cooldown_minutes"] = number(failoverCooldown) ?? 10
            body["failover_allow_other_groups"] = failoverAllowOther
            body["failover_require_model_detection_passed"] = failoverRequireDetection
            body["failover_skip_hall_warnings"] = failoverSkipHallWarnings
            body["failover_skip_input_warning"] = failoverSkipInputWarning
            body["failover_required_models"] = lines(failoverRequiredModelsText)
            body["failover_group_ids"] = failoverGroupIDs
            body["failover_excluded_group_ids"] = failoverExcludedIDs
        }

        do {
            let saved: APIKeyItem
            if let key = target.key {
                saved = try await KeysService.update(id: key.id, body)
            } else {
                saved = try await KeysService.create(body)
            }
            Haptics.success()
            await onSaved(saved)
            dismiss()
        } catch {
            errorText = error.localizedDescription
            Haptics.failure()
        }
    }

    private func iso(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }
}
