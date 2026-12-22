import SwiftUI

// MARK: - 使用此分组（网页 `providerHall.dialog.*`）

/// 网页行为：列出你的密钥，选一个把它的分组切到本组；也可以直接新建。
/// 切组接口是 `PUT /api/v1/keys/:id/group {group_id}`（站点自己调的就是这个）。
struct UseGroupSheet: View {
    let group: ProviderGroupRow
    var onMessage: (String) -> Void = { _ in }

    @Environment(\.dismiss) private var dismiss
    @State private var keys: [APIKeyItem] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var busyKeyID: Int64?
    @State private var newKeyName = ""
    @State private var creating = false
    @State private var createdKey: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(group.displayName).font(.headline)
                        Text("分组 #\(group.id) · " +
                             (group.multiplier.map { "×" + String(format: "%.3g", $0) } ?? "倍率未知"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("当前分组")
                }

                if let errorMessage {
                    Section { Text(errorMessage).font(.caption).foregroundStyle(.red) }
                }

                Section {
                    if isLoading && keys.isEmpty {
                        ProgressView()
                    } else if keys.isEmpty {
                        Text("还没有密钥，下面直接建一个")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(keys) { key in
                            Button {
                                switchGroup(key)
                            } label: {
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(key.name.isEmpty ? "未命名密钥" : key.name)
                                            .font(.subheadline.weight(.medium))
                                        HStack(spacing: 4) {
                                            if let bound = key.group {
                                                Text("当前：\(bound.name)")
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            } else {
                                                Text("未绑定分组")
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            }
                                            if key.groupID == group.id {
                                                Text("· 已在本组")
                                                    .font(.caption2)
                                                    .foregroundStyle(AIHubTheme.iconEmerald)
                                            }
                                        }
                                    }
                                    Spacer()
                                    if busyKeyID == key.id {
                                        ProgressView().controlSize(.mini)
                                    } else {
                                        Text(key.groupID == group.id ? "当前" : "切换")
                                            .font(.caption2.weight(.semibold))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(Capsule().fill(Color.secondary.opacity(0.12)))
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(busyKeyID != nil || key.groupID == group.id)
                        }
                    }
                } header: {
                    Text("切换到已有密钥")
                } footer: {
                    Text("切换后这个密钥的请求就走本分组计费。")
                }

                Section {
                    TextField("新密钥名称（可留空）", text: $newKeyName)
                    Button {
                        createKey()
                    } label: {
                        HStack {
                            Text("新建密钥并使用本分组")
                            Spacer()
                            if creating { ProgressView().controlSize(.mini) }
                        }
                    }
                    .disabled(creating)
                } header: {
                    Text("或新建")
                }
            }
            .navigationTitle("使用此分组")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .task { await loadKeys() }
            .sheet(isPresented: .init(get: { createdKey != nil }, set: { if !$0 { createdKey = nil } })) {
                if let createdKey {
                    SimpleCreatedKeyCard(key: createdKey) {
                        self.createdKey = nil
                        dismiss()
                    }
                }
            }
        }
    }

    private func loadKeys() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let page = try await APIClient.shared.get(PaginatedKeys.self,
                                                     path: "/keys",
                                                     query: [URLQueryItem(name: "page", value: "1"),
                                                             URLQueryItem(name: "page_size", value: "100")])
            keys = page.items
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func switchGroup(_ key: APIKeyItem) {
        busyKeyID = key.id
        Task {
            defer { busyKeyID = nil }
            do {
                _ = try await APIClient.shared.request("PUT",
                                                       "/keys/\(key.id)/group",
                                                       body: ["group_id": Int(group.id)])
                onMessage("已把「\(key.name.isEmpty ? "未命名" : key.name)」切到 \(group.displayName)")
                dismiss()
            } catch {
                errorMessage = "切换失败：" + error.localizedDescription
            }
        }
    }

    private func createKey() {
        creating = true
        Task {
            defer { creating = false }
            do {
                let name = newKeyName.trimmingCharacters(in: .whitespacesAndNewlines)
                var body: [String: Any] = ["group_id": Int(group.id)]
                if !name.isEmpty { body["name"] = name }
                let created = try await APIClient.shared.post(APIKeyItem.self, path: "/keys", body: body)
                createdKey = created.key
                onMessage("已创建密钥并绑定 \(group.displayName)")
            } catch {
                errorMessage = "创建失败：" + error.localizedDescription
            }
        }
    }
}

// MARK: - 测试（真实调用，按用量计费）

struct GroupTestSheet: View {
    let group: ProviderGroupRow

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var options: GroupTestOptions?
    @State private var loading = false
    @State private var loadError: String?
    @State private var model = ""
    @State private var templateIndex: Int? = 0
    @State private var customPrompt = ""
    @State private var width = 1024
    @State private var height = 1024
    @State private var running = false
    @State private var output = ""
    @State private var status: String?
    @State private var errorText: String?
    @State private var elapsed: Double = 0
    @State private var timer: Timer?

    private var useCustom: Bool { templateIndex == nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    headerCard

                    if let loadError {
                        DataErrorCard(message: loadError) { Task { await load() } }
                    } else if loading && options == nil {
                        ProgressView().frame(maxWidth: .infinity).padding(.vertical, 30)
                    } else if let options {
                        configCard(options)
                        runCard
                        resultCard(options)
                    }
                }
                .padding(16)
            }
            .navigationTitle("测试 \(group.displayName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        if running {
                            errorText = "测试仍在进行，关闭后结果不可见；已产生的用量仍可能计费。"
                        } else {
                            dismiss()
                        }
                    }
                }
            }
            .task { await load() }
            .onDisappear { timer?.invalidate() }
        }
    }

    private var headerCard: some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 4) {
                Text(group.displayName).font(.headline)
                Text("真实调用一次本分组，按实际用量计费；结果会出现在使用记录里。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let model = group.probeModel, !model.isEmpty {
                    Text("站点探针模型：\(model)").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func configCard(_ options: GroupTestOptions) -> some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("测试设置").font(.caption.weight(.semibold)).foregroundStyle(.secondary)

                Picker("模型", selection: $model) {
                    ForEach(options.models, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.menu)

                if !options.templates.isEmpty {
                    Picker("模板", selection: $templateIndex) {
                        ForEach(Array(options.templates.enumerated()), id: \.offset) { index, template in
                            Text(template.title).tag(Optional(index))
                        }
                        Text("自定义提示词").tag(Optional<Int>.none)
                    }
                    .pickerStyle(.menu)
                }

                if useCustom {
                    TextEditor(text: $customPrompt)
                        .frame(height: 80)
                        .font(.system(size: 13))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.2)))
                    if let limit = options.limit?.inputCharacters, limit > 0 {
                        Text("\(customPrompt.count)/\(limit) 字符")
                            .font(.caption2)
                            .foregroundStyle(customPrompt.count > limit ? .red : .secondary)
                    }
                } else if let index = templateIndex, index < options.templates.count {
                    Text(options.templates[index].content)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }

                if options.isImage {
                    HStack(spacing: 12) {
                        Stepper("宽 \(width)", value: $width, in: 64...4096, step: 64)
                        Stepper("高 \(height)", value: $height, in: 64...4096, step: 64)
                    }
                    .font(.caption)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var runCard: some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("每次测试将按实际用量计费。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if running {
                        ProgressView().controlSize(.mini)
                    }
                    if running || elapsed > 0 {
                        Text(String(format: "%.2fs", elapsed))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                Button {
                    run()
                } label: {
                    Text(running ? "测试中…" : (output.isEmpty ? "开始测试" : "再次测试"))
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(AIHubTheme.accent(for: colorScheme)))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .disabled(running || options == nil)
            }
        }
    }

    private func resultCard(_ options: GroupTestOptions) -> some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("结果").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer()
                    if let status {
                        Text(status).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                if let errorText {
                    Text(errorText).font(.caption).foregroundStyle(.red)
                }
                if output.isEmpty && errorText == nil {
                    Text(running ? "等待模型开始回答…" : "还没有结果")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text(output)
                        .font(.system(size: 13))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if options.isImage {
                    Text("图片按正常价格计费，实际费用请查看使用记录。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func load() async {
        loading = true
        loadError = nil
        defer { loading = false }
        do {
            let fetched = try await ProviderGroupTests.options(groupID: group.id)
            options = fetched
            model = fetched.defaultModel ?? fetched.models.first ?? ""
            if fetched.templates.isEmpty { templateIndex = nil }
        } catch {
            options = nil
            loadError = "这个分组暂不可测试：\(error.localizedDescription)"
        }
    }

    private func run() {
        guard let options, !running else { return }
        running = true
        output = ""
        errorText = nil
        status = "已提交"
        elapsed = 0

        let start = Date()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
            elapsed = Date().timeIntervalSince(start)
        }

        let prompt = useCustom ? customPrompt : nil
        let template = useCustom ? nil : templateIndex

        Task {
            do {
                try await ProviderGroupTests.run(groupID: group.id,
                                                 model: model,
                                                 revision: options.revision,
                                                 prompt: prompt,
                                                 templateIndex: template,
                                                 width: options.isImage ? width : nil,
                                                 height: options.isImage ? height : nil) { event in
                    Task { @MainActor in
                        switch event {
                        case .text(let text):
                            output += text
                            status = "生成中"
                        case .image(let url, let size):
                            var line = "\n[图片]"
                            if let url { line += " " + url }
                            if let size { line += "（\(size)）" }
                            output += line
                        case .usage(let label):
                            if let label { status = label }
                        case .done:
                            status = "测试完成"
                        case .failure(let code):
                            errorText = Self.errorText(code)
                            status = "失败"
                        }
                    }
                }
                if status != "失败" { status = "测试完成" }
            } catch {
                errorText = Self.errorText(error.localizedDescription)
                status = "失败"
            }
            running = false
            timer?.invalidate()
            elapsed = Date().timeIntervalSince(start)
        }
    }

    private static func errorText(_ raw: String) -> String {
        let lower = raw.lowercased()
        if lower.contains("busy") { return "已有测试正在发送，请勿重复点击。" }
        if lower.contains("changed") { return "分组或测试设置已变更，请重新加载后确认。" }
        if lower.contains("denied") || lower.contains("401") || lower.contains("403") {
            return "请检查登录状态、分组权限、可用余额及额度。"
        }
        if lower.contains("limited") || lower.contains("429") { return "请求已达限额，请稍后再试。" }
        if lower.contains("rejected") { return "请求被拒绝，请检查模型、提示词或限制设置。" }
        if lower.contains("incomplete") { return "未收到完整结果，已产生的用量仍可能计费。" }
        if lower.contains("unavailable") { return "服务暂不可用。" }
        return raw
    }
}

/// 新建密钥后的展示卡（网页同样只显示一次完整 key）。
struct SimpleCreatedKeyCard: View {
    let key: String
    var onClose: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var copied = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text("密钥创建成功").font(.headline)
                Text("完整密钥只显示这一次，请立刻复制保存。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(key)
                    .font(.system(size: 12, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8)
                        .fill(Color.secondary.opacity(0.10)))
                Button {
                    UIPasteboard.general.string = key
                    copied = true
                    Haptics.success()
                } label: {
                    Text(copied ? "已复制" : "复制密钥")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 10)
                            .fill(AIHubTheme.accent(for: colorScheme)))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                Spacer()
            }
            .padding(20)
            .navigationTitle("新密钥")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        onClose()
                        dismiss()
                    }
                }
            }
        }
    }
}

// MARK: - 黑名单管理

struct BlacklistSheet: View {
    var onChange: () async -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @State private var entries: [ProviderHallBlacklist.Entry] = []
    @State private var limit = 200
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var busyID: Int64?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if isLoading && entries.isEmpty {
                        ProgressView()
                    } else if entries.isEmpty {
                        Text("黑名单是空的").font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(entries) { entry in
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.code ?? entry.name ?? "分组 #\(entry.groupID)")
                                        .font(.subheadline.weight(.medium))
                                    HStack(spacing: 4) {
                                        if let platform = entry.platform, !platform.isEmpty {
                                            Text(platform.uppercased())
                                        }
                                        Text("拉黑于 \(entry.blockedAt ?? "—")")
                                    }
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("解除") { unblock(entry.groupID) }
                                    .font(.caption2.weight(.semibold))
                                    .disabled(busyID != nil)
                            }
                        }
                    }
                } header: {
                    Text("已拉黑 \(entries.count)/\(limit)")
                } footer: {
                    Text("拉黑只影响你自己的大厅展示，不影响分组本身是否可用。")
                }

                if let errorMessage {
                    Section { Text(errorMessage).font(.caption).foregroundStyle(.red) }
                }
            }
            .navigationTitle("我的黑名单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .task { await load() }
            .refreshable { await load() }
        }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let payload = try await ProviderHallBlacklist.list()
            entries = payload.items
            limit = payload.limit
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func unblock(_ id: Int64) {
        busyID = id
        Task {
            defer { busyID = nil }
            do {
                try await ProviderHallBlacklist.unblock(id)
                entries.removeAll { $0.groupID == id }
                await onChange()
            } catch {
                errorMessage = "解除失败：" + error.localizedDescription
            }
        }
    }
}
