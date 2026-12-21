import SwiftUI

/// 支持工单 — native rendering of `/tickets`
/// (`GET /tickets`, `GET /tickets/categories`, `POST /tickets` multipart).
struct TicketsView: View {
    @Environment(\.colorScheme) private var colorScheme

    @State private var items: [TicketListItem] = []
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?
    @State private var showComposer: Bool = false
    @State private var opened: TicketListItem?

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
                    EmptyHint(text: "暂无工单", detail: "遇到充值、额度、渠道问题时在这里提交")
                } else {
                    ForEach(items) { item in
                        Button {
                            opened = item
                        } label: {
                            row(item)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .navigationTitle("支持工单")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showComposer = true
                } label: {
                    Image(systemName: "square.and.pencil")
                }
                .accessibilityLabel("新建工单")
            }
        }
        .refreshable { await reload() }
        .task {
            if items.isEmpty { await reload() }
        }
        .sheet(isPresented: $showComposer) {
            TicketComposerSheet {
                Task { await reload() }
            }
        }
        .sheet(item: $opened) { ticket in
            TicketDetailView(ticketID: ticket.id, fallbackTitle: ticket.title)
                .onDisappear { Task { await reload() } }
        }
    }

    private func row(_ item: TicketListItem) -> some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(item.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                    Spacer()
                    if item.unreadCount > 0 {
                        Text("\(item.unreadCount)")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(.red))
                            .foregroundStyle(.white)
                    }
                    StatusChip(text: StatusTone.label(item.status), tone: StatusTone.color(item.status))
                }
                HStack(spacing: 10) {
                    if let publicID = item.publicID, !publicID.isEmpty {
                        Text(publicID)
                            .font(.caption2.monospaced())
                    }
                    if let category = item.categoryName, !category.isEmpty {
                        Text(category)
                    }
                    Text(DateParser.short(item.lastActivityAt))
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
    }

    private func reload() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let payload = try await APIClient.shared.request(
                "GET", "/tickets",
                query: [URLQueryItem(name: "page", value: "1"),
                        URLQueryItem(name: "page_size", value: "50")])
            if let paged = try? APIClient.decode(Page<TicketListItem>.self, from: payload) {
                items = paged.items
            } else if let plain = try? APIClient.decode([TicketListItem].self, from: payload) {
                items = plain
            } else {
                items = []
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - 新建工单

private struct TicketComposerSheet: View {
    @Environment(\.dismiss) private var dismiss

    let onCreated: () -> Void

    @State private var categories: [TicketCategory] = []
    @State private var categoryID: Int64?
    @State private var title: String = ""
    @State private var body_: String = ""
    @State private var isSubmitting: Bool = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("分类") {
                    if categories.isEmpty {
                        Text("加载中…").foregroundStyle(.secondary)
                    } else {
                        Picker("分类", selection: $categoryID) {
                            ForEach(categories) { category in
                                Text(category.name).tag(Optional(category.id))
                            }
                        }
                    }
                }

                Section("标题") {
                    TextField("简要描述问题", text: $title)
                }

                Section("内容") {
                    TextField("详细描述，便于客服定位", text: $body_, axis: .vertical)
                        .lineLimit(4...8)
                }

                if let errorMessage = errorMessage {
                    Section {
                        Text(errorMessage).font(.footnote).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("新建工单")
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
                    .disabled(isSubmitting || categoryID == nil || title.isEmpty)
                }
            }
        }
        .task { await loadCategories() }
    }

    private func loadCategories() async {
        do {
            let payload = try await APIClient.shared.request("GET", "/tickets/categories")
            if let list = try? APIClient.decode([TicketCategory].self, from: payload) {
                categories = list
            } else if let list = try? APIClient.decode(ItemList<TicketCategory>.self, from: payload) {
                categories = list.items
            }
            if categoryID == nil { categoryID = categories.first?.id }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func submit() async {
        guard let categoryID = categoryID else { return }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        do {
            _ = try await APIClient.shared.postMultipart(
                EmptyResponse.self,
                path: "/tickets",
                fields: ["category_id": String(categoryID), "title": title, "body": body_])
            onCreated()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - 工单详情

private struct TicketDetailView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    let ticketID: Int64
    let fallbackTitle: String

    @State private var detail: TicketDetail?
    @State private var messages: [TicketMessage] = []
    @State private var reply: String = ""
    @State private var isLoading: Bool = false
    @State private var isSending: Bool = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    if let errorMessage = errorMessage {
                        DataErrorCard(message: errorMessage) {
                            Task { await reload() }
                        }
                    }

                    if isLoading && messages.isEmpty {
                        ProgressView().padding(.vertical, 30)
                    }

                    ForEach(messages) { message in
                        bubble(message)
                    }

                    if messages.isEmpty && !isLoading {
                        EmptyHint(text: "暂无消息")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 90)
            }
            .safeAreaInset(edge: .bottom) { replyBar }
            .navigationTitle(detail?.title ?? fallbackTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if (detail?.status.lowercased() ?? "") != "closed" {
                        Button("结束工单") {
                            Task { await closeTicket() }
                        }
                        .font(.caption.weight(.semibold))
                    }
                }
            }
            .refreshable { await reload() }
            .task { await reload() }
        }
    }

    private func bubble(_ message: TicketMessage) -> some View {
        HStack {
            if !message.isStaff { Spacer(minLength: 30) }
            VStack(alignment: message.isStaff ? .leading : .trailing, spacing: 4) {
                Text(message.body)
                    .font(.subheadline)
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(message.isStaff
                                  ? AIHubTheme.cardBackground(for: colorScheme)
                                  : AIHubTheme.accent(for: colorScheme).opacity(0.16))
                    )
                HStack(spacing: 6) {
                    Text(message.isStaff ? (message.authorName ?? "客服") : "我")
                    Text(DateParser.short(message.createdAt))
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            if message.isStaff { Spacer(minLength: 30) }
        }
    }

    private var replyBar: some View {
        HStack(spacing: 8) {
            TextField("回复…", text: $reply, axis: .vertical)
                .lineLimit(1...4)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(AIHubTheme.cardBackground(for: colorScheme))
                )
            Button {
                Task { await sendReply() }
            } label: {
                if isSending {
                    ProgressView()
                } else {
                    Image(systemName: "paperplane.fill")
                }
            }
            .disabled(isSending || reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
    }

    private func reload() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            detail = try await APIClient.shared.get(TicketDetail.self, path: "/tickets/\(ticketID)")
        } catch {
            // 详情拿不到不影响消息列表
        }
        do {
            let payload = try await APIClient.shared.request("GET", "/tickets/\(ticketID)/messages")
            if let paged = try? APIClient.decode(Page<TicketMessage>.self, from: payload) {
                messages = paged.items
            } else if let list = try? APIClient.decode(ItemList<TicketMessage>.self, from: payload) {
                messages = list.items
            } else if let plain = try? APIClient.decode([TicketMessage].self, from: payload) {
                messages = plain
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func sendReply() async {
        let text = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        isSending = true
        defer { isSending = false }
        do {
            var fields: [String: String] = ["body": text]
            if let version = detail?.version, !version.isEmpty {
                fields["version"] = version
            }
            _ = try await APIClient.shared.postMultipart(
                EmptyResponse.self,
                path: "/tickets/\(ticketID)/replies",
                fields: fields)
            reply = ""
            await reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func closeTicket() async {
        do {
            var body: [String: Any] = [:]
            if let version = detail?.version, !version.isEmpty {
                body["version"] = version
            }
            _ = try await APIClient.shared.request("POST", "/tickets/\(ticketID)/close", body: body)
            await reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// 空响应体（`POST /tickets` 的返回体不需要解析）。
struct EmptyResponse: Decodable {
    init(from decoder: Decoder) throws {}
}