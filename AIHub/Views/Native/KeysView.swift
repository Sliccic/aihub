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
                    Task { await load() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(isLoading)
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                NavigationLink {
                    WebRouteView(section: .apiKeys)
                } label: {
                    Image(systemName: "safari")
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    newName = ""
                    showCreateSheet = true
                } label: {
                    Image(systemName: "plus")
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
                } header: {
                    Text("新建 API 密钥")
                } footer: {
                    Text("调用与网页「API 密钥 → 创建」完全一致的后端接口 POST /api/v1/keys。")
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
                    .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }

    // MARK: Actions

    private struct AlertPayload: Identifiable {
        let id = UUID()
        let title: String
        let message: String
    }
    @State private var alertPayload: AlertPayload?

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
        do {
            let created = try await APIClient.shared.post(APIKeyItem.self,
                                                          path: "/keys",
                                                          body: ["name": name])
            showCreateSheet = false
            createdKey = created
            alertPayload = AlertPayload(title: "创建成功",
                                        message: "请立即复制保存，密钥仅完整显示一次：\n\(created.key)")
            Haptics.success()
            await load()
        } catch {
            showCreateSheet = false
            alertPayload = AlertPayload(title: "创建失败", message: error.localizedDescription)
            Haptics.failure()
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