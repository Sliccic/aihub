import SwiftUI

struct SessionsSheet: View {
    @EnvironmentObject private var store: ChatStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.sessions) { item in
                    Button {
                        store.selectSession(item.id)
                        dismiss()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title)
                                    .font(.body.weight(item.id == store.activeSession?.id ? .semibold : .regular))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                HStack(spacing: 8) {
                                    Text(item.model)
                                    Text("·")
                                    Text("\(item.messages.count) 条消息")
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if item.id == store.activeSession?.id {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            store.deleteSession(item.id)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle("历史对话")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        store.createNewSession()
                        dismiss()
                    } label: {
                        Label("新建", systemImage: "plus")
                    }
                }
            }
        }
    }
}

struct ModelPickerSheet: View {
    @EnvironmentObject private var store: ChatStore
    @Environment(\.dismiss) private var dismiss

    @State private var searchText: String = ""
    @State private var customModel: String = ""

    private let fallbackModels = [
        "gpt-4o",
        "gpt-4o-mini",
        "gpt-4.1",
        "o3-mini",
        "claude-sonnet-4-20250514",
        "claude-3-7-sonnet-20250219",
        "deepseek-chat",
        "deepseek-reasoner",
        "gemini-2.5-pro",
        "gemini-2.5-flash"
    ]

    private var displayedModels: [String] {
        let base = store.settings.cachedModels.isEmpty ? fallbackModels : store.settings.cachedModels
        if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return base
        }
        return base.filter { $0.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("自定义模型 ID") {
                    HStack {
                        TextField("例如 gpt-4o / claude-sonnet-4", text: $customModel)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("使用") {
                            store.updateCurrentModel(customModel)
                            dismiss()
                        }
                        .disabled(customModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                if let err = store.modelError {
                    Section {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                Section(store.settings.cachedModels.isEmpty ? "常用模型（点击右上角刷新拉取站点全部模型）" : "站点可用模型 (\(displayedModels.count))") {
                    ForEach(displayedModels, id: \.self) { model in
                        Button {
                            store.updateCurrentModel(model)
                            dismiss()
                        } label: {
                            HStack {
                                Text(model)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if store.activeSession?.model == model {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                    }
                }
            }
            .searchable(text: $searchText, prompt: "搜索模型名称")
            .navigationTitle("选择模型")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { _ = await store.refreshModels() }
                    } label: {
                        if store.isFetchingModels {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .disabled(store.isFetchingModels)
                }
            }
        }
    }
}

struct SessionConfigSheet: View {
    @EnvironmentObject private var store: ChatStore
    @Environment(\.dismiss) private var dismiss

    @State private var promptText: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("系统提示词 (System Prompt)") {
                    TextEditor(text: $promptText)
                        .frame(minHeight: 140)
                }

                Section("生成参数") {
                    VStack(alignment: .leading) {
                        HStack {
                            Text("Temperature")
                            Spacer()
                            Text(String(format: "%.1f", store.settings.temperature))
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $store.settings.temperature, in: 0...1.5, step: 0.1)
                    }

                    Stepper("携带上下文消息数：\(store.settings.maxContextMessages)", value: $store.settings.maxContextMessages, in: 2...60, step: 2)
                }
            }
            .navigationTitle("对话设置")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                promptText = store.activeSession?.systemPrompt ?? ""
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") {
                        store.updateCurrentSystemPrompt(promptText)
                        store.saveSettings()
                        dismiss()
                    }
                }
            }
        }
    }
}

struct PromptPresetsSheet: View {
    @EnvironmentObject private var store: ChatStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("点击角色预设，直接应用到当前对话") {
                    ForEach(PromptPreset.defaults) { preset in
                        Button {
                            store.updateCurrentSystemPrompt(preset.systemPrompt)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: preset.icon)
                                    .font(.title3)
                                    .foregroundStyle(Color(red: 0.01, green: 0.43, blue: 0.72))
                                    .frame(width: 28)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(preset.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text(preset.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }

                Section {
                    Button(role: .destructive) {
                        store.updateCurrentSystemPrompt("")
                        dismiss()
                    } label: {
                        Label("清除当前系统提示词", systemImage: "xmark.circle")
                    }
                }
            }
            .navigationTitle("角色预设库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}
