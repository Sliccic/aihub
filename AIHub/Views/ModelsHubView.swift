import SwiftUI

enum ModelVendor: String, CaseIterable, Identifiable {
    case all = "全部"
    case favorites = "收藏"
    case openai = "OpenAI"
    case claude = "Claude"
    case gemini = "Gemini"
    case deepseek = "DeepSeek"
    case qwen = "Qwen"
    case other = "其他"

    var id: String { rawValue }

    static func classify(_ modelID: String) -> ModelVendor {
        let lower = modelID.lowercased()
        if lower.contains("gpt") || lower.hasPrefix("o1") || lower.hasPrefix("o3") || lower.hasPrefix("o4") || lower.contains("chatgpt") {
            return .openai
        }
        if lower.contains("claude") {
            return .claude
        }
        if lower.contains("gemini") {
            return .gemini
        }
        if lower.contains("deepseek") {
            return .deepseek
        }
        if lower.contains("qwen") || lower.contains("qwq") {
            return .qwen
        }
        return .other
    }
}

struct ModelsHubView: View {
    @EnvironmentObject private var store: ChatStore
    @Binding var selectedTab: Int

    @State private var selectedVendor: ModelVendor = .all
    @State private var searchText: String = ""
    @State private var testingModels: Set<String> = []

    private let defaultModels = [
        "gpt-4o",
        "gpt-4o-mini",
        "gpt-4.1",
        "o3-mini",
        "claude-sonnet-4-20250514",
        "claude-3-7-sonnet-20250219",
        "gemini-2.5-pro",
        "gemini-2.5-flash",
        "deepseek-chat",
        "deepseek-reasoner",
        "qwen-max"
    ]

    private var allModels: [String] {
        store.settings.cachedModels.isEmpty ? defaultModels : store.settings.cachedModels
    }

    private var filteredModels: [String] {
        allModels.filter { model in
            let matchesVendor: Bool
            switch selectedVendor {
            case .all:
                matchesVendor = true
            case .favorites:
                matchesVendor = store.settings.favoriteModels.contains(model)
            default:
                matchesVendor = ModelVendor.classify(model) == selectedVendor
            }

            let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            let matchesSearch = trimmed.isEmpty || model.localizedCaseInsensitiveContains(trimmed)
            return matchesVendor && matchesSearch
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    endpointHeaderCard
                }

                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(ModelVendor.allCases) { vendor in
                                Button {
                                    selectedVendor = vendor
                                } label: {
                                    Text(vendor.rawValue)
                                        .font(.caption.weight(.medium))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(selectedVendor == vendor ? Color(red: 0.01, green: 0.43, blue: 0.72) : Color(.tertiarySystemFill))
                                        .foregroundStyle(selectedVendor == vendor ? Color.white : Color.primary)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                if let err = store.modelError {
                    Section {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                Section(header: Text(store.settings.cachedModels.isEmpty ? "预置常用模型（点击右上角拉取全量模型）" : "可用模型 (\(filteredModels.count)/\(allModels.count))")) {
                    if filteredModels.isEmpty {
                        Text("没有匹配的模型")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(filteredModels, id: \.self) { model in
                            modelRow(model)
                        }
                    }
                }
            }
            .searchable(text: $searchText, prompt: "搜索模型 ID（如 gpt / claude / deepseek）")
            .navigationTitle("模型广场")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { _ = await store.refreshModels() }
                    } label: {
                        if store.isFetchingModels {
                            ProgressView()
                        } else {
                            Label("同步模型", systemImage: "arrow.clockwise")
                        }
                    }
                    .disabled(store.isFetchingModels)
                }
            }
        }
    }

    private var endpointHeaderCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.activeBaseURL)
                        .font(.subheadline.weight(.semibold))
                    Text(store.activeProfile?.name ?? "未绑定 API Key")
                        .font(.caption)
                        .foregroundStyle(store.activeAPIKey == nil ? .orange : .secondary)
                }
                Spacer()
                if let ms = store.lastModelsLatencyMs {
                    Text("\(ms) ms")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.green.opacity(0.15))
                        .foregroundStyle(.green)
                        .clipShape(Capsule())
                }
            }

            HStack(spacing: 16) {
                Label("\(allModels.count) 个模型", systemImage: "cpu")
                Label("\(store.settings.favoriteModels.count) 个收藏", systemImage: "star.fill")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private func modelRow(_ model: String) -> some View {
        let vendor = ModelVendor.classify(model)
        let isFav = store.settings.favoriteModels.contains(model)
        let latency = store.modelLatencies[model]
        let isTesting = testingModels.contains(model)

        return HStack(spacing: 10) {
            Button {
                store.toggleFavoriteModel(model)
            } label: {
                Image(systemName: isFav ? "star.fill" : "star")
                    .foregroundStyle(isFav ? .yellow : .secondary)
            }
            .buttonStyle(.plain)

            Button {
                store.createNewSession(model: model)
                selectedTab = 0
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(model)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Text(vendor.rawValue)
                            .font(.caption2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color(.tertiarySystemFill))
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        Text("点击发起对话")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                testingModels.insert(model)
                Task {
                    await store.testModelLatency(model)
                    testingModels.remove(model)
                }
            } label: {
                if isTesting {
                    ProgressView()
                        .controlSize(.small)
                } else if let ms = latency {
                    if ms >= 0 {
                        Text("\(ms) ms")
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .foregroundStyle(ms < 1500 ? .green : .orange)
                    } else {
                        Text("不可用")
                            .font(.caption2)
                            .foregroundStyle(.red)
                    }
                } else {
                    Text("测速")
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color(red: 0.01, green: 0.43, blue: 0.72).opacity(0.12))
                        .foregroundStyle(Color(red: 0.01, green: 0.43, blue: 0.72))
                        .clipShape(Capsule())
                }
            }
            .buttonStyle(.plain)
            .disabled(isTesting || store.activeAPIKey == nil)
        }
    }
}
