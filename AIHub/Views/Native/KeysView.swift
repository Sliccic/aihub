import SwiftUI
import UIKit

/// 原生 API 密钥管理 — same endpoints as the website's 密钥 page
/// (`/keys` list / create / delete / status toggle).
struct KeysView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.colorScheme) private var colorScheme

    @State private var keys: [APIKeyItem] = []
    @State private var errorMessage: String?
    @State private var isLoading: Bool = false
    @State private var showLoginCover: Bool = false
    @State private var showCreateSheet: Bool = false
    @State private var newName: String = ""
    @State private var createdKey: APIKeyItem?
    @State private var actionMessage: String?

    var body: some View {
        Group {
            if !session.isSignedIn {
                ScrollView {
                    LoginPromptCard { showLoginCover = true }
                        .padding(16)
                }
            } else {
                keyList
            }
        }
        .navigationTitle("API 密钥")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showCreateSheet = true
                } label: {
                    Label("新建密钥", systemImage: "plus")
                }
            }
        }
        .refreshable { await load() }
        .task {
            if session.isSignedIn && keys.isEmpty {
                await load()
            }
        }
        .onChange(of: session.isSignedIn) { signedIn in
            if signedIn && keys.isEmpty {
                Task { await load() }
            }
        }
        .fullScreenCover(isPresented: $showLoginCover) {
            LoginWebCover(isPresented: $showLoginCover)
        }
        .sheet(isPresented: $showCreateSheet) {
            createSheet
        }
        .onChange(of: showCreateSheet) { presented in
            guard presented else { return }
            newName = ""
            quotaText = ""
            ipWhitelist = ""
            useExpiry = false
            selectedGroupID = nil
        }
        .sheet(item: $createdKey) { key in
            CreatedKeySheet(key: key)
        }
        .alert(item: $alertPayload) { payload in
            Alert(title: Text(payload.title), message: Text(payload.message), dismissButton: .default(Text("好")))
        }
    }

    // MARK: List

    private var keyList: some View {
        ScrollView {
            VStack(spacing: 12) {
                if let errorMessage = errorMessage {
                    DataErrorCard(message: errorMessage) {
                        Task { await load() }
                    }
                }

                if keys.isEmpty && errorMessage == nil {
                    VStack(spacing: 10) {
                        if isLoading {
                            ProgressView()
                        } else {
                            PastelIconBadge(systemName: "key.slash", color: AIHubTheme.iconSky)
                            Text("还没有 API 密钥")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.top, 60)
                }

                LazyVStack(spacing: 10) {
                    ForEach(keys, id: \.id) { item in
                        keyRow(item)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
    }

    private func keyRow(_ item: APIKeyItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(item.name.isEmpty ? "未命名密钥" : item.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                statusBadge(item.status)
            }

            Text(masked(item.key))
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .lineLimit(1)

            HStack(spacing: 10) {
                if let group = item.group {
                    Label(group.name, systemImage: "square.stack.3d.up")
                } else {
                    Label("默认分组", systemImage: "square.stack.3d.up")
                }
                Spacer()
                Text("已用 \(Money.usd(item.quotaUsed))")
                if let quota = item.quota, quota > 0 {
                    Text("/ 限额 \(Money.usd(quota))")
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)

            HStack(spacing: 14) {
                Button {
                    copy(item.key)
                } label: {
                    Label("复制", systemImage: "doc.on.doc")
                }
                Button {
                    Task { await toggleStatus(item) }
                } label: {
                    Label(item.status == "active" ? "停用" : "启用",
                          systemImage: item.status == "active" ? "pause.circle" : "play.circle")
                }
                Spacer()
                Text("创建于 \(DateParser.short(item.createdAt))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .font(.caption.weight(.medium))
            .buttonStyle(.borderless)
            .tint(AIHubTheme.accent(for: colorScheme))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(AIHubTheme.cardBackground(for: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(AIHubTheme.separator(for: colorScheme), lineWidth: 0.8)
        )
        .contextMenu {
            Button {
                copy(item.key)
            } label: {
                Label("复制完整密钥", systemImage: "doc.on.doc")
            }
            Button(role: .destructive) {
                Task { await deleteKey(item) }
            } label: {
                Label("删除密钥", systemImage: "trash")
            }
        }
    }

    private func statusBadge(_ status: String) -> some View {
        Text(status == "active" ? "启用" : "停用")
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background((status == "active" ? AIHubTheme.iconEmerald : AIHubTheme.iconRose).opacity(0.14))
            .foregroundStyle(status == "active" ? AIHubTheme.iconEmerald : AIHubTheme.iconRose)
            .clipShape(Capsule())
    }

    // MARK: Create sheet

    private var createSheet: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("密钥名称（例如：我的测试端）", text: $newName)
                    NavigationLink {
                        GroupPickerView(groups: groups, selected: $selectedGroupID)
                    } label: {
                        HStack {
                            Text("分组")
                            Spacer()
                            Text(selectedGroupName)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                } header: {
                    Text("基本信息")
                } footer: {
                    Text("留空分组则使用账号默认分组。创建后完整密钥只显示一次。")
                }

                Section {
                    DisclosureGroup("额度与限制（可选）") {
                        TextField("额度上限（美元，留空不限）", text: $quotaText)
                            .keyboardType(.decimalPad)
                        TextField("IP 白名单（逗号分隔，留空不限）", text: $ipWhitelist)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Toggle("设置过期时间", isOn: $useExpiry)
                        if useExpiry {
                            DatePicker("过期于", selection: $expiryDate, displayedComponents: [.date, .hourAndMinute])
                        }
                    }
                } footer: {
                    Text("对应网页创建弹窗里的 quota / ip_whitelist / expires_at 字段。")
                }
            }
            .navigationTitle("新建密钥")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { showCreateSheet = false }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("创建") {
                        Task { await createKey() }
                    }
                    .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty || isCreating)
                }
            }
            .task { await loadGroupsIfNeeded() }
        }
        .presentationDetents([.medium, .large])
    }

    private var selectedGroupName: String {
        guard let id = selectedGroupID,
              let group = groups.first(where: { $0.id == id }) else { return "默认分组" }
        return group.name
    }

    // MARK: Actions

    private struct AlertPayload: Identifiable {
        let id = UUID()
        let title: String
        let message: String
    }
    @State private var alertPayload: AlertPayload?
    @State private var groups: [AvailableGroupOption] = []
    @State private var selectedGroupID: Int64?
    @State private var quotaText: String = ""
    @State private var ipWhitelist: String = ""
    @State private var useExpiry: Bool = false
    @State private var expiryDate: Date = Date().addingTimeInterval(30 * 24 * 3600)
    @State private var isCreating: Bool = false

    private func copy(_ value: String) {
        UIPasteboard.general.string = value
        alertPayload = AlertPayload(title: "已复制", message: "完整密钥已复制到剪贴板")
        Haptics.success()
    }

    @MainActor
    private func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let result = try await APIClient.shared.get(PaginatedKeys.self,
                                                         path: "/keys",
                                                         query: [URLQueryItem(name: "page", value: "1"),
                                                                 URLQueryItem(name: "page_size", value: "100")])
            keys = result.items
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func createKey() async {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        isCreating = true
        defer { isCreating = false }

        var body: [String: Any] = ["name": name]
        if let groupID = selectedGroupID { body["group_id"] = groupID }
        if let quota = Double(quotaText.replacingOccurrences(of: ",", with: "")), quota > 0 {
            body["quota"] = quota
        }
        let whitelist = ipWhitelist
            .split(whereSeparator: { $0 == "," || $0 == " " })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if !whitelist.isEmpty { body["ip_whitelist"] = whitelist }
        if useExpiry {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime]
            body["expires_at"] = formatter.string(from: expiryDate)
        }

        do {
            let created = try await APIClient.shared.post(APIKeyItem.self, path: "/keys", body: body)
            showCreateSheet = false
            newName = ""
            quotaText = ""
            ipWhitelist = ""
            useExpiry = false
            selectedGroupID = nil
            Haptics.success()
            await load()
            createdKey = created
        } catch {
            alertPayload = AlertPayload(title: "创建失败", message: error.localizedDescription)
            Haptics.failure()
        }
    }

    @MainActor
    private func loadGroupsIfNeeded() async {
        guard groups.isEmpty else { return }
        do {
            let payload = try await APIClient.shared.request("GET", "/groups/available")
            guard let rows = payload as? [[String: Any]] else { return }
            groups = rows.compactMap { raw in
                guard let id = ProviderHallParser.int(raw["id"]) else { return nil }
                let name = ProviderHallParser.str(raw["name"]) ?? ProviderHallParser.str(raw["public_code"]) ?? "分组 #\(id)"
                return AvailableGroupOption(id: Int64(id),
                                            name: name,
                                            platform: ProviderHallParser.str(raw["platform"]) ?? "",
                                            multiplier: ProviderHallParser.dbl(raw["rate_multiplier"]))
            }
        } catch {
            // 分组列表拉不到就继续用默认分组，不阻塞创建。
        }
    }

    @MainActor
    private func toggleStatus(_ item: APIKeyItem) async {
        let next = item.status == "active" ? "inactive" : "active"
        do {
            _ = try await APIClient.shared.request("PUT", "/keys/\(item.id)", body: ["status": next])
            await load()
        } catch {
            alertPayload = AlertPayload(title: "操作失败", message: error.localizedDescription)
        }
    }

    @MainActor
    private func deleteKey(_ item: APIKeyItem) async {
        do {
            _ = try await APIClient.shared.request("DELETE", "/keys/\(item.id)")
            keys.removeAll { $0.id == item.id }
            Haptics.success()
        } catch {
            alertPayload = AlertPayload(title: "删除失败", message: error.localizedDescription)
        }
    }
}

private func masked(_ key: String) -> String {
    guard key.count > 12 else { return key }
    let head = String(key.prefix(8))
    let tail = String(key.suffix(4))
    return "\(head)••••\(tail)"
}

// MARK: - 分组选择与创建结果

struct AvailableGroupOption: Identifiable {
    let id: Int64
    let name: String
    let platform: String
    let multiplier: Double?
}

private struct GroupPickerView: View {
    let groups: [AvailableGroupOption]
    @Binding var selected: Int64?
    @Environment(\.dismiss) private var dismiss

    @State private var search: String = ""

    private var filtered: [AvailableGroupOption] {
        let keyword = search.trimmingCharacters(in: .whitespaces).lowercased()
        guard !keyword.isEmpty else { return groups }
        return groups.filter {
            $0.name.lowercased().contains(keyword) || $0.platform.lowercased().contains(keyword)
        }
    }

    var body: some View {
        List {
            Button {
                selected = nil
                dismiss()
            } label: {
                HStack {
                    Text("默认分组")
                    Spacer()
                    if selected == nil { Image(systemName: "checkmark") }
                }
            }
            ForEach(filtered) { group in
                Button {
                    selected = group.id
                    dismiss()
                } label: {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(group.name).font(.subheadline)
                            if !group.platform.isEmpty {
                                Text(group.platform).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if let multiplier = group.multiplier {
                            Text("×" + String(format: "%.3g", multiplier))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        if selected == group.id { Image(systemName: "checkmark") }
                    }
                }
            }
        }
        .listStyle(.plain)
        .searchable(text: $search, prompt: "搜索分组名或平台")
        .navigationTitle("选择分组")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct CreatedKeySheet: View {
    let key: APIKeyItem
    @Environment(\.dismiss) private var dismiss

    @State private var copied: Bool = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Image(systemName: "key.horizontal.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(AIHubTheme.iconAmber)
                    .padding(.top, 24)

                Text(key.name)
                    .font(.headline)

                Text(key.key)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
                    .multilineTextAlignment(.center)
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.secondary.opacity(0.12))
                    )
                    .padding(.horizontal, 16)

                Text("完整密钥只显示这一次，关掉这个弹层后只能看到掩码。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)

                Button {
                    UIPasteboard.general.string = key.key
                    copied = true
                    Haptics.success()
                } label: {
                    Label(copied ? "已复制" : "复制密钥", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(AIHubTheme.accent(for: .light))
                        )
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)

                Spacer()
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .navigationTitle("密钥已创建")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium])
    }
}
