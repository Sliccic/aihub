import SwiftUI
import UIKit

/// API 密钥 — 与网页「API 密钥」页同源同功能：
/// 列表（搜索 / 分组 / 状态 / 列设置 / 多选）、单条编辑（额度、速率限制、IP 名单、
/// 模型限制、有效期、故障转移）、换组、启停、重置额度、重置速率用量、批量编辑、删除、
/// 以及「使用密钥」里的端点与客户端配置。
struct KeysView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.colorScheme) private var colorScheme

    enum KeyColumn: String, CaseIterable, Identifiable {
        case group, concurrency, usage, quota, lastUsed, ip, models, created, expires
        var id: String { rawValue }
        var title: String {
            switch self {
            case .group: return "分组"
            case .concurrency: return "当前并发"
            case .usage: return "用量"
            case .quota: return "额度"
            case .lastUsed: return "上次使用"
            case .ip: return "最近 IP"
            case .models: return "模型限制"
            case .created: return "创建时间"
            case .expires: return "过期时间"
            }
        }
    }

    @State private var keys: [APIKeyItem] = []
    @State private var groups: [KeyGroupOption] = []
    @State private var page = 1
    @State private var pages = 0
    @State private var total: Int64 = 0
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorMessage: String?

    @State private var search = ""
    @State private var groupFilter: Int64?          // nil = 全部分组；0 = 无分组
    @State private var statusFilter: String?        // nil = 全部状态
    @State private var visibleColumns: Set<KeyColumn> = Set(KeyColumn.allCases)

    @State private var selectionMode = false
    @State private var selectedIDs: Set<Int64> = []

    @State private var editorTarget: KeyEditorTarget?
    @State private var accessKey: APIKeyItem?
    @State private var showColumnSettings = false
    @State private var showBulkEdit = false
    @State private var showLoginCover = false
    @State private var toast: String?

    @State private var createdKey: APIKeyItem?
    @State private var pendingGroupKey: APIKeyItem?

    private let pageSize = 50

    var body: some View {
        Group {
            if !session.isSignedIn {
                ScrollView { LoginPromptCard { showLoginCover = true }.padding(16) }
            } else {
                content
            }
        }
        .navigationTitle("API 密钥")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button {
                        editorTarget = .create
                    } label: {
                        Label("创建密钥", systemImage: "plus")
                    }
                    Button {
                        showBulkEdit = true
                    } label: {
                        Label("批量编辑", systemImage: "square.stack.3d.up")
                    }
                    .disabled(selectedIDs.isEmpty)
                    Button {
                        selectionMode.toggle()
                        if !selectionMode { selectedIDs.removeAll() }
                    } label: {
                        Label(selectionMode ? "退出多选" : "多选", systemImage: "checklist")
                    }
                    Divider()
                    Button {
                        showColumnSettings = true
                    } label: {
                        Label("列设置", systemImage: "slider.horizontal.3")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .refreshable { await reload() }
        .task {
            if session.isSignedIn {
                await reload()
                await loadGroups()
            }
        }
        .onChange(of: session.isSignedIn) { signedIn in
            if signedIn && keys.isEmpty { Task { await reload() } }
        }
        .fullScreenCover(isPresented: $showLoginCover) { LoginWebCover(isPresented: $showLoginCover) }
        .sheet(item: $editorTarget) { target in
            KeyEditorSheet(target: target, groups: groups) { saved in
                await reload()
                if target.key == nil, let saved { createdKey = saved }
                toast = target.key == nil ? "API 密钥创建成功" : "API 密钥更新成功"
            }
        }
        .sheet(item: $accessKey) { key in
            KeyAccessSheet(item: key)
        }
        .sheet(isPresented: $showColumnSettings) {
            columnSettingsSheet
        }
        .sheet(isPresented: $showBulkEdit) {
            KeyBulkEditSheet(selectedIDs: Array(selectedIDs), groups: groups) { message in
                toast = message
                selectedIDs.removeAll()
                selectionMode = false
                await reload()
            }
        }
        .sheet(item: $createdKey) { key in
            KeyAccessSheet(item: key, highlightCreated: true)
        }
        .sheet(item: $pendingGroupKey) { key in
            KeyGroupChangeSheet(item: key, groups: groups) { groupID in
                pendingGroupKey = nil
                Task { await applyGroupChange(key, groupID: groupID) }
            }
        }
        .overlay(alignment: .bottom) {
            if let toast {
                Text(toast)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Capsule().fill(.ultraThinMaterial))
                    .padding(.bottom, 18)
                    .transition(.opacity)
                    .task {
                        try? await Task.sleep(nanoseconds: 2_200_000_000)
                        self.toast = nil
                    }
            }
        }
    }

    // MARK: - 列表

    private var content: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                filterBar
                if let errorMessage {
                    DataErrorCard(message: errorMessage) { Task { await reload() } }
                } else if isLoading && keys.isEmpty {
                    ProgressView().padding(.vertical, 50)
                } else if filteredKeys.isEmpty {
                    EmptyHint(text: "暂无 API 密钥", detail: "点右上角 ⋯ → 创建密钥 开始使用")
                } else {
                    ForEach(filteredKeys) { item in
                        row(item)
                    }
                    if page < pages {
                        LoadMoreRow(isLoading: isLoadingMore) { Task { await loadMore() } }
                    } else if total > 0 {
                        Text("共 \(total) 个密钥").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 32)
        }
    }

    private var filteredKeys: [APIKeyItem] {
        keys.filter { item in
            if !search.isEmpty {
                let needle = search.lowercased()
                let hay = (item.name + " " + item.key).lowercased()
                if !hay.contains(needle) { return false }
            }
            if let groupFilter {
                if groupFilter == 0 {
                    if item.groupID != nil { return false }
                } else if item.groupID != groupFilter {
                    return false
                }
            }
            if let statusFilter, item.status != statusFilter { return false }
            return true
        }
    }

    private var filterBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.caption).foregroundStyle(.secondary)
                    TextField("搜索名称或 Key…", text: $search)
                        .font(.caption)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 9).fill(Color.secondary.opacity(0.10)))

                Menu {
                    Button { groupFilter = nil } label: {
                        Label("全部分组", systemImage: groupFilter == nil ? "checkmark" : "square.grid.2x2")
                    }
                    Button { groupFilter = 0 } label: {
                        Label("无分组", systemImage: groupFilter == 0 ? "checkmark" : "minus.circle")
                    }
                    Divider()
                    ForEach(groups) { group in
                        Button {
                            groupFilter = group.id
                        } label: {
                            Label(groupLabel(group), systemImage: groupFilter == group.id ? "checkmark" : "folder")
                        }
                    }
                } label: {
                    chip(groupFilterLabel, active: groupFilter != nil)
                }

                Menu {
                    Button { statusFilter = nil } label: {
                        Label("全部状态", systemImage: statusFilter == nil ? "checkmark" : "circle")
                    }
                    ForEach(["active", "inactive", "quota_exhausted", "expired"], id: \.self) { status in
                        Button {
                            statusFilter = status
                        } label: {
                            Label(statusLabel(status), systemImage: statusFilter == status ? "checkmark" : "circle.dashed")
                        }
                    }
                } label: {
                    chip(statusFilterLabel, active: statusFilter != nil)
                }
            }

            if selectionMode {
                HStack(spacing: 8) {
                    Text("已选择 \(selectedIDs.count) 个密钥").font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                    Button("全选本页") { selectedIDs = Set(filteredKeys.map(\.id)) }
                        .font(.caption2.weight(.semibold))
                    Button("取消选择") { selectedIDs.removeAll() }
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Button {
                        showBulkEdit = true
                    } label: {
                        Text("批量编辑").font(.caption2.weight(.semibold))
                    }
                    .disabled(selectedIDs.isEmpty)
                }
            }
        }
    }

    private var groupFilterLabel: String {
        guard let groupFilter else { return "全部分组" }
        if groupFilter == 0 { return "无分组" }
        return groups.first { $0.id == groupFilter }?.name ?? "#\(groupFilter)"
    }

    private var statusFilterLabel: String {
        statusFilter.map { statusLabel($0) } ?? "全部状态"
    }

    private func statusLabel(_ status: String) -> String {
        switch status {
        case "active": return "活跃"
        case "inactive": return "已停用"
        case "quota_exhausted": return "额度耗尽"
        case "expired": return "已过期"
        default: return status
        }
    }

    private func groupLabel(_ group: KeyGroupOption) -> String {
        let multiplier = group.rateMultiplier.map { String(format: " ×%.3g", $0) } ?? ""
        return group.name + multiplier
    }

    private func chip(_ title: String, active: Bool) -> some View {
        Text(title)
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(Capsule().fill(active
                                       ? AIHubTheme.accent(for: colorScheme).opacity(0.16)
                                       : Color.secondary.opacity(0.10)))
            .foregroundStyle(active ? AIHubTheme.accent(for: colorScheme) : .secondary)
    }

    // MARK: - 单行

    private func row(_ item: APIKeyItem) -> some View {
        HStack(alignment: .top, spacing: 10) {
            if selectionMode {
                Button {
                    if selectedIDs.contains(item.id) { selectedIDs.remove(item.id) }
                    else { selectedIDs.insert(item.id) }
                } label: {
                    Image(systemName: selectedIDs.contains(item.id) ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 18))
                        .foregroundStyle(selectedIDs.contains(item.id)
                                         ? AIHubTheme.accent(for: colorScheme) : .secondary)
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }

            Button {
                editorTarget = .edit(item)
            } label: {
                KeyRowCard(item: item,
                           visible: visibleColumns,
                           groupName: item.group?.name ?? groupName(for: item.groupID))
            }
            .buttonStyle(.plain)

            Menu {
                Button { editorTarget = .edit(item) } label: {
                    Label("编辑密钥", systemImage: "square.and.pencil")
                }
                Button { accessKey = item } label: {
                    Label("使用密钥", systemImage: "terminal")
                }
                Button {
                    Task { await changeGroup(item) }
                } label: {
                    Label("更换分组", systemImage: "arrow.triangle.swap")
                }
                Button {
                    Task { await toggle(item) }
                } label: {
                    Label(item.status == "active" ? "禁用" : "启用",
                          systemImage: item.status == "active" ? "pause.circle" : "play.circle")
                }
                Divider()
                Button {
                    Task { await resetQuota(item) }
                } label: {
                    Label("重置已用额度", systemImage: "arrow.counterclockwise")
                }
                .disabled(!item.hasQuotaLimit && (item.quotaUsed ?? 0) == 0)
                Button {
                    Task { await resetRateLimit(item) }
                } label: {
                    Label("重置速率限制用量", systemImage: "gauge.with.needle")
                }
                .disabled(!item.hasRateLimit)
                Divider()
                Button(role: .destructive) {
                    Task { await delete(item) }
                } label: {
                    Label("删除密钥", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 30)
            }
        }
    }

    private func groupName(for id: Int64?) -> String? {
        guard let id else { return nil }
        return groups.first { $0.id == id }?.name
    }

    // MARK: - 列设置

    private var columnSettingsSheet: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(KeyColumn.allCases) { column in
                        Toggle(column.title, isOn: Binding(
                            get: { visibleColumns.contains(column) },
                            set: { on in
                                if on { visibleColumns.insert(column) } else { visibleColumns.remove(column) }
                            }))
                        .font(.caption)
                    }
                } footer: {
                    Text("名称、密钥、状态、操作固定显示，不可隐藏。")
                        .font(.caption2)
                }
                Section {
                    Button("恢复默认") {
                        visibleColumns = Set(KeyColumn.allCases)
                    }
                    .font(.caption)
                }
            }
            .navigationTitle("列设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { showColumnSettings = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - 数据

    private func reload() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let result = try await KeysService.list(page: 1, pageSize: pageSize)
            keys = result.items
            page = result.page
            pages = result.pages
            total = result.total
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadMore() async {
        guard !isLoadingMore, page < pages else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let result = try await KeysService.list(page: page + 1, pageSize: pageSize)
            keys.append(contentsOf: result.items)
            page = result.page
            pages = result.pages
            total = result.total
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadGroups() async {
        guard groups.isEmpty else { return }
        groups = (try? await KeysService.groups()) ?? []
    }

    private func replace(_ item: APIKeyItem) {
        if let index = keys.firstIndex(where: { $0.id == item.id }) {
            keys[index] = item
        }
    }

    private func toggle(_ item: APIKeyItem) async {
        do {
            let updated = try await KeysService.setStatus(id: item.id,
                                                          status: item.status == "active" ? "inactive" : "active")
            replace(updated)
            toast = updated.status == "active" ? "API 密钥已启用" : "API 密钥已禁用"
            Haptics.success()
        } catch {
            toast = error.localizedDescription
            Haptics.failure()
        }
    }

    private func resetQuota(_ item: APIKeyItem) async {
        do {
            let updated = try await KeysService.resetQuota(id: item.id)
            replace(updated)
            toast = "额度重置成功"
            Haptics.success()
        } catch {
            toast = "重置额度失败：" + error.localizedDescription
        }
    }

    private func resetRateLimit(_ item: APIKeyItem) async {
        do {
            let updated = try await KeysService.resetRateLimit(id: item.id)
            replace(updated)
            toast = "速率限制已重置"
            Haptics.success()
        } catch {
            toast = "重置速率限制失败：" + error.localizedDescription
        }
    }

    private func delete(_ item: APIKeyItem) async {
        do {
            try await KeysService.delete(id: item.id)
            keys.removeAll { $0.id == item.id }
            total = max(0, total - 1)
            toast = "API 密钥删除成功"
            Haptics.success()
        } catch {
            toast = "删除失败：" + error.localizedDescription
        }
    }

    private func changeGroup(_ item: APIKeyItem) async {
        pendingGroupKey = item
    }

    private func applyGroupChange(_ item: APIKeyItem, groupID: Int64?) async {
        do {
            let updated = try await KeysService.setGroup(id: item.id, groupID: groupID)
            replace(updated)
            toast = "分组更换成功"
            Haptics.success()
        } catch {
            toast = "更换分组失败：" + error.localizedDescription
            Haptics.failure()
        }
    }
}

// MARK: - 行卡片

struct KeyRowCard: View {
    let item: APIKeyItem
    let visible: Set<KeysView.KeyColumn>
    let groupName: String?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Text(item.name.isEmpty ? "未命名密钥" : item.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    statusBadge
                    if item.hasIPRestriction {
                        badge("IP 限制", AIHubTheme.iconAmber)
                    }
                    if item.failoverEnabled == true {
                        badge("故障转移", AIHubTheme.iconBlue)
                    }
                    if item.rateChangeNotifyEnabled == true {
                        badge("倍率邮件", AIHubTheme.iconSky)
                    }
                    Spacer(minLength: 2)
                    Text("ID \(item.id)")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 6) {
                    Text(maskedKey(item.key))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Button {
                        UIPasteboard.general.string = item.key
                        Haptics.success()
                    } label: {
                        Image(systemName: "doc.on.doc").font(.system(size: 10))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    if let groupName {
                        Text(groupName)
                            .font(.system(size: 9, weight: .semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.secondary.opacity(0.12)))
                            .lineLimit(1)
                    } else {
                        Text("无分组")
                            .font(.system(size: 9, weight: .semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(AIHubTheme.iconRose.opacity(0.14)))
                            .foregroundStyle(AIHubTheme.iconRose)
                    }
                }

                if visible.contains(.usage), item.hasRateLimit {
                    usageBars
                }
                if visible.contains(.quota), item.hasQuotaLimit {
                    quotaBar
                }

                HStack(spacing: 8) {
                    if visible.contains(.concurrency) {
                        info("并发", "\(item.currentConcurrency ?? 0)")
                    }
                    if visible.contains(.models) {
                        info("模型", (item.modelRestrictions ?? []).isEmpty
                             ? "不限" : "\(item.modelRestrictions?.count ?? 0) 个")
                    }
                    if (item.maxRateMultiplier ?? 0) > 0 {
                        info("最大倍率", String(format: "%.4g", item.maxRateMultiplier ?? 0))
                    }
                    Spacer(minLength: 0)
                }

                HStack(spacing: 8) {
                    if visible.contains(.lastUsed) {
                        Text("上次 " + (item.lastUsedAt.map { DateParser.short($0) } ?? "未使用"))
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }
                    if visible.contains(.ip), let ip = item.lastUsedIP {
                        Text(ip).font(.system(size: 9, design: .monospaced)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    if visible.contains(.expires) {
                        Text(item.expiresAt.map { "到期 " + DateParser.short($0) } ?? "永久有效")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }
                }

                if let created = item.createdAt, visible.contains(.created) {
                    Text("创建 " + DateParser.short(created))
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var usageBars: some View {
        VStack(spacing: 3) {
            bar("5h", item.usage5h ?? 0, item.rateLimit5h ?? 0)
            bar("1d", item.usage1d ?? 0, item.rateLimit1d ?? 0)
            bar("7d", item.usage7d ?? 0, item.rateLimit7d ?? 0)
        }
    }

    private func bar(_ label: String, _ used: Double, _ limit: Double) -> some View {
        let ratio = limit > 0 ? min(1, used / limit) : 0
        let tint: Color = ratio >= 1 ? AIHubTheme.iconRose
            : (ratio >= 0.8 ? AIHubTheme.iconAmber : AIHubTheme.accent(for: colorScheme))
        return HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 8, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 18, alignment: .leading)
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.12))
                    Capsule().fill(tint.opacity(0.75))
                        .frame(width: max(1, geometry.size.width * ratio))
                }
            }
            .frame(height: 4)
            Text(String(format: "$%.2f/$%.2f", used, limit))
                .font(.system(size: 8, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 78, alignment: .trailing)
        }
    }

    private var quotaBar: some View {
        let quota = item.quota ?? 0
        let used = item.quotaUsed ?? 0
        let ratio = quota > 0 ? min(1, used / quota) : 0
        let tint: Color = ratio >= 1 ? AIHubTheme.iconRose
            : (ratio >= 0.8 ? AIHubTheme.iconAmber : AIHubTheme.accent(for: colorScheme))
        return VStack(spacing: 3) {
            HStack(spacing: 6) {
                Text("额度").font(.system(size: 8, weight: .semibold)).foregroundStyle(.secondary)
                    .frame(width: 18, alignment: .leading)
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.secondary.opacity(0.12))
                        Capsule().fill(tint.opacity(0.75))
                            .frame(width: max(1, geometry.size.width * ratio))
                    }
                }
                .frame(height: 4)
                Text(String(format: "$%.2f/$%.2f", used, quota))
                    .font(.system(size: 8, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 78, alignment: .trailing)
            }
        }
    }

    private func info(_ title: String, _ value: String) -> some View {
        HStack(spacing: 3) {
            Text(title).font(.system(size: 9)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 9, weight: .semibold))
        }
    }

    private var statusBadge: some View {
        Text(item.statusLabel)
            .font(.system(size: 9, weight: .semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(statusColor.opacity(0.16)))
            .foregroundStyle(statusColor)
    }

    private var statusColor: Color {
        switch item.status {
        case "active": return AIHubTheme.iconEmerald
        case "quota_exhausted", "expired": return AIHubTheme.iconRose
        default: return Color.secondary
        }
    }

    private func badge(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.system(size: 8, weight: .semibold))
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(Capsule().fill(color.opacity(0.14)))
            .foregroundStyle(color)
    }

    private func maskedKey(_ key: String) -> String {
        guard key.count > 12 else { return key }
        return String(key.prefix(8)) + "••••" + String(key.suffix(4))
    }
}
