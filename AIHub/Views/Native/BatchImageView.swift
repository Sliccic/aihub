import SwiftUI

struct BatchSummary: Identifiable {
    let id: String
    let taskName: String
    let status: String
    let model: String
    let itemCount: Int
    let successCount: Int
    let failCount: Int
    let actualCost: Double?
    let createdAt: String?
}

struct BatchItemRow: Identifiable {
    let id: String
    let customID: String
    let status: String
    let promptPreview: String
    let outputCount: Int
    let error: String?
}

enum BatchImageAPI {
    static let base = "https://aihub.dog"

    /// 新建任务：`POST /v1/images/batches`，OpenAI 风格，`Idempotency-Key` 防重。
    static func create(apiKey: String,
                       model: String,
                       taskName: String,
                       imageSize: String,
                       responseMimeType: String,
                       prompts: [String]) async throws {
        let items: [[String: Any]] = prompts.enumerated().map { index, prompt in
            ["custom_id": String(format: "img_%03d", index + 1), "prompt": prompt]
        }
        let body: [String: Any] = [
            "model": model,
            "task_name": taskName,
            "image_size": imageSize,
            "response_mime_type": responseMimeType,
            "items": items
        ]
        _ = try await raw("POST", "/v1/images/batches", body: body, key: apiKey,
                          idempotencyKey: "sub2api-ui-\(Int(Date().timeIntervalSince1970 * 1000))-\(UUID().uuidString.prefix(8))")
    }

    /// 取消任务：`POST /v1/images/batches/:id/cancel`。
    static func cancel(apiKey: String, batchID: String) async throws {
        _ = try await raw("POST", "/v1/images/batches/\(batchID)/cancel", key: apiKey)
    }

    static func list(apiKey: String, limit: Int = 100, cursor: String? = nil) async throws -> [BatchSummary] {
        var query = [URLQueryItem(name: "limit", value: String(limit))]
        if let cursor = cursor, !cursor.isEmpty {
            query.append(URLQueryItem(name: "cursor", value: cursor))
        }
        let payload = try await raw("GET", "/v1/images/batches", query: query, key: apiKey)
        let dict = payload as? [String: Any] ?? [:]
        let rows = dict["items"] as? [[String: Any]] ?? dict["data"] as? [[String: Any]] ?? []
        return rows.compactMap { raw in
            guard let id = ProviderHallParser.str(raw["id"]) else { return nil }
            return BatchSummary(id: id,
                                taskName: ProviderHallParser.str(raw["task_name"]) ?? "未命名任务",
                                status: ProviderHallParser.str(raw["status"]) ?? "",
                                model: ProviderHallParser.str(raw["model"]) ?? "",
                                itemCount: ProviderHallParser.int(raw["item_count"]) ?? 0,
                                successCount: ProviderHallParser.int(raw["success_count"]) ?? 0,
                                failCount: ProviderHallParser.int(raw["fail_count"]) ?? 0,
                                actualCost: ProviderHallParser.dbl(raw["actual_cost"]),
                                createdAt: ProviderHallParser.str(raw["created_at"]))
        }
    }

    static func items(apiKey: String, batchID: String, limit: Int = 100) async throws -> [BatchItemRow] {
        let payload = try await raw("GET", "/v1/images/batches/\(batchID)/items",
                                    query: [URLQueryItem(name: "limit", value: String(limit))],
                                    key: apiKey)
        let dict = payload as? [String: Any] ?? [:]
        let rows = dict["items"] as? [[String: Any]] ?? dict["data"] as? [[String: Any]] ?? []
        return rows.compactMap { raw in
            guard let id = ProviderHallParser.str(raw["id"]) else { return nil }
            return BatchItemRow(id: id,
                                customID: ProviderHallParser.str(raw["custom_id"]) ?? "",
                                status: ProviderHallParser.str(raw["status"]) ?? "",
                                promptPreview: ProviderHallParser.str(raw["prompt_preview"]) ?? ProviderHallParser.str(raw["prompt"]) ?? "",
                                outputCount: ProviderHallParser.int(raw["output_count"]) ?? 1,
                                error: ProviderHallParser.str(raw["error"]))
        }
    }

    static func models(apiKey: String) async throws -> [String] {
        let payload = try await raw("GET", "/v1/images/batches/models", key: apiKey)
        let dict = payload as? [String: Any] ?? [:]
        let rows = dict["items"] as? [[String: Any]] ?? dict["models"] as? [[String: Any]] ?? []
        return rows.compactMap { ProviderHallParser.str($0["id"]) ?? ProviderHallParser.str($0["model"]) }
    }

    /// 兼容两类网关：`{code,message,data}` 与 OpenAI 风格的 `{error:{message}}`。
    private static func raw(_ method: String,
                            _ path: String,
                            query: [URLQueryItem] = [],
                            body: [String: Any]? = nil,
                            key: String,
                            idempotencyKey: String? = nil) async throws -> Any {
        guard var components = URLComponents(string: base + path) else { throw APIError.badResponse }
        if !query.isEmpty { components.queryItems = query }
        guard let url = components.url else { throw APIError.badResponse }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(APIClient.userAgent, forHTTPHeaderField: "User-Agent")
        if let idempotencyKey = idempotencyKey {
            request.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key")
        }
        if let body = body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
        let object = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any]
        if (200..<300).contains(http.statusCode) {
            return object?["data"] ?? object ?? NSNull()
        }
        let error = object?["error"] as? [String: Any]
        let message = (error?["message"] as? String)
            ?? (object?["message"] as? String)
            ?? "HTTP \(http.statusCode)"
        throw APIError.server(code: http.statusCode, message: message, reason: nil)
    }
}

/// 批量生图 — 原生渲染 `/batch-image`
/// 数据：`GET /v1/images/batches`、`GET /v1/images/batches/:id/items`，使用用户的 sk- 密钥。
struct BatchImageView: View {
    @Environment(\.colorScheme) private var colorScheme

    @State private var keys: [APIKeyItem] = []
    @State private var key: APIKeyItem?
    @State private var batches: [BatchSummary] = []
    @State private var expanded: String?
    @State private var itemsByBatch: [String: [BatchItemRow]] = [:]
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?
    @State private var showComposer: Bool = false

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                if let errorMessage = errorMessage {
                    DataErrorCard(message: errorMessage) {
                        Task { await reload() }
                    }
                }

                if keys.isEmpty && isLoading {
                    ProgressView().padding(.vertical, 40)
                } else if keys.isEmpty {
                    EmptyHint(text: "还没有 API 密钥", detail: "批量生图需要一条 sk- 开头的密钥")
                } else {
                    banner
                    keyPicker
                    if batches.isEmpty && !isLoading {
                        EmptyHint(text: "这个密钥下还没有批量任务")
                    }
                    ForEach(batches) { batch in
                        batchCard(batch)
                    }
                }
            }
            .padding(16)
        }
        .navigationTitle("批量生图")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            SafariToolbar(section: .batchImage)
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showComposer = true
                } label: {
                    Image(systemName: "plus")
                }
                .disabled(key == nil)
                .accessibilityLabel("新建批量任务")
            }
        }
        .sheet(isPresented: $showComposer) {
            if let key = key {
                BatchCreateSheet(apiKey: key.key) {
                    Task { await reload() }
                }
            }
        }
        .refreshable { await reload() }
        .task { await loadKeys() }
    }

    private var banner: some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 4) {
                Text("批量图片任务")
                    .font(.caption.weight(.semibold))
                Text("当前部署未提供 `/v1/images/batches/models`（返回 supplier image groups 不可用），因此页面只展示任务列表与明细；新建任务在网页版完成。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var keyPicker: some View {
        NativeCard {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("API 密钥")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(key.map { "\($0.name) · #\($0.id)" } ?? "未选择")
                        .font(.subheadline.weight(.semibold))
                }
                Spacer()
                Menu {
                    ForEach(keys, id: \.id) { item in
                        Button("\(item.name) · #\(item.id)") {
                            key = item
                            Task { await reload() }
                        }
                    }
                } label: {
                    Image(systemName: "chevron.up.chevron.down")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func batchCard(_ batch: BatchSummary) -> some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    Task { await toggle(batch) }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(batch.taskName)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            HStack(spacing: 6) {
                                if !batch.model.isEmpty {
                                    Text(batch.model)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                                Text("\(batch.successCount)/\(batch.itemCount) 成功")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                if let cost = batch.actualCost {
                                    Text(Money.usd(cost))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        Spacer()
                        StatusChip(text: StatusTone.label(batch.status), tone: StatusTone.color(batch.status))
                        Image(systemName: expanded == batch.id ? "chevron.up" : "chevron.down")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)

                if expanded == batch.id {
                    if let items = itemsByBatch[batch.id] {
                        ForEach(items) { item in
                            HStack(alignment: .top, spacing: 8) {
                                Circle()
                                    .fill(StatusTone.color(item.status))
                                    .frame(width: 6, height: 6)
                                    .padding(.top, 5)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.promptPreview)
                                        .font(.caption2)
                                        .lineLimit(2)
                                    Text("\(item.customID) · \(item.outputCount) 张 · \(StatusTone.label(item.status))")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    if let error = item.error, !error.isEmpty {
                                        Text(error)
                                            .font(.caption2)
                                            .foregroundStyle(.red)
                                    }
                                }
                            }
                            .padding(.top, 4)
                        }
                    } else {
                        ProgressView().padding(.vertical, 8)
                    }
                }
            }
        }
    }

    private func toggle(_ batch: BatchSummary) async {
        if expanded == batch.id {
            expanded = nil
            return
        }
        expanded = batch.id
        guard itemsByBatch[batch.id] == nil, let key = key else { return }
        do {
            itemsByBatch[batch.id] = try await BatchImageAPI.items(apiKey: key.key, batchID: batch.id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadKeys() async {
        do {
            let page = try await APIClient.shared.get(
                PaginatedKeys.self, path: "/keys",
                query: [URLQueryItem(name: "page", value: "1"),
                        URLQueryItem(name: "page_size", value: "100")])
            keys = page.items
            if key == nil { key = keys.first }
            if let current = key { await loadBatches(current) }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func reload() async {
        if key == nil { await loadKeys() } else if let current = key { await loadBatches(current) }
    }

    private func loadBatches(_ apiKey: APIKeyItem) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            batches = try await BatchImageAPI.list(apiKey: apiKey.key)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
// MARK: - 新建批量任务

private struct BatchCreateSheet: View {
    @Environment(\.dismiss) private var dismiss

    let apiKey: String
    let onCreated: () -> Void

    @State private var model: String = ""
    @State private var taskName: String = ""
    @State private var imageSize: String = "1K"
    @State private var responseMimeType: String = "image/png"
    @State private var prompts: String = ""
    @State private var isSubmitting: Bool = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("任务") {
                    TextField("模型（如 gemini-3-pro-image）", text: $model)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("任务名（留空用时间）", text: $taskName)
                    Picker("尺寸", selection: $imageSize) {
                        ForEach(["1K", "2K", "4K"], id: \.self) { Text($0).tag($0) }
                    }
                    Picker("格式", selection: $responseMimeType) {
                        ForEach(["image/png", "image/jpeg", "image/webp"], id: \.self) { Text($0).tag($0) }
                    }
                }

                Section("提示词（每行一条）") {
                    TextEditor(text: $prompts)
                        .frame(minHeight: 120)
                        .font(.footnote)
                }

                if let errorMessage = errorMessage {
                    Section {
                        Text(errorMessage).font(.footnote).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("新建批量任务")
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
                    .disabled(isSubmitting || model.trimmingCharacters(in: .whitespaces).isEmpty || promptList.isEmpty)
                }
            }
        }
    }

    private var promptList: [String] {
        prompts.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private func submit() async {
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        do {
            try await BatchImageAPI.create(apiKey: apiKey,
                                           model: model.trimmingCharacters(in: .whitespaces),
                                           taskName: taskName.trimmingCharacters(in: .whitespaces),
                                           imageSize: imageSize,
                                           responseMimeType: responseMimeType,
                                           prompts: promptList)
            onCreated()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
