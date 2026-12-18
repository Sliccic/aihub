import SwiftUI
import UIKit

struct KeysSettingsView: View {
    @EnvironmentObject private var store: ChatStore

    @State private var showAddKey: Bool = false
    @State private var showAddEndpoint: Bool = false
    @State private var testResultMessage: String?
    @State private var testSucceeded: Bool = false

    @State private var newEndpointName: String = ""
    @State private var newEndpointURL: String = ""

    var body: some View {
        NavigationStack {
            List {
                Section("当前连接状态") {
                    HStack {
                        Label("活动端点", systemImage: "network")
                        Spacer()
                        Text(store.activeBaseURL)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    HStack {
                        Label("当前密钥", systemImage: "key.fill")
                        Spacer()
                        if let active = store.activeProfile {
                            Text("\(active.name) (\(active.maskedKey))")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("未设置")
                                .font(.footnote)
                                .foregroundStyle(.orange)
                        }
                    }

                    Button {
                        Task {
                            let models = await store.refreshModels()
                            if let err = store.modelError {
                                testSucceeded = false
                                testResultMessage = err
                            } else {
                                testSucceeded = true
                                testResultMessage = "连接成功，共拉取到 \(models.count) 个可用模型"
                            }
                        }
                    } label: {
                        HStack {
                            Label("测试连通性并同步模型", systemImage: "bolt.horizontal.circle")
                            Spacer()
                            if store.isFetchingModels {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(store.activeAPIKey == nil || store.isFetchingModels)

                    if let msg = testResultMessage {
                        Text(msg)
                            .font(.caption)
                            .foregroundStyle(testSucceeded ? .green : .red)
                    }
                }

                Section {
                    if store.profiles.isEmpty {
                        Text("暂无 API Key。请点击右上角「+」添加从 AIHub 获取的令牌（以 Keychain 安全存储于本机）。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(store.profiles) { profile in
                            Button {
                                store.selectProfile(profile.id)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(profile.name)
                                            .font(.body.weight(.medium))
                                            .foregroundStyle(.primary)
                                        Text("\(profile.maskedKey) · \(profile.baseURL)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if store.activeProfile?.id == profile.id {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(Color.accentColor)
                                    }
                                }
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    store.deleteProfile(profile.id)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                    }
                } header: {
                    HStack {
                        Text("API 密钥列表")
                        Spacer()
                        Button {
                            showAddKey = true
                        } label: {
                            Label("添加", systemImage: "plus.circle.fill")
                                .font(.caption.weight(.semibold))
                        }
                    }
                }

                Section {
                    ForEach(store.settings.endpoints) { ep in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ep.name)
                                .font(.subheadline.weight(.medium))
                            Text(ep.baseURL)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Button {
                        showAddEndpoint = true
                    } label: {
                        Label("添加自定义端点", systemImage: "plus")
                    }
                } header: {
                    Text("可用端点")
                }

                Section("默认对话参数") {
                    VStack(alignment: .leading) {
                        HStack {
                            Text("Temperature")
                            Spacer()
                            Text(String(format: "%.1f", store.settings.temperature))
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $store.settings.temperature, in: 0...1.5, step: 0.1)
                            .onChange(of: store.settings.temperature) { _ in store.saveSettings() }
                    }

                    Stepper("上下文保留条数：\(store.settings.maxContextMessages)", value: $store.settings.maxContextMessages, in: 2...60, step: 2)
                        .onChange(of: store.settings.maxContextMessages) { _ in store.saveSettings() }
                }
            }
            .navigationTitle("密钥与端点")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAddKey = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showAddKey) {
                AddAPIKeySheet()
            }
            .alert("添加自定义端点", isPresented: $showAddEndpoint) {
                TextField("名称（如 备用节点）", text: $newEndpointName)
                TextField("URL（如 https://aihub.dog）", text: $newEndpointURL)
                Button("取消", role: .cancel) {
                    newEndpointName = ""
                    newEndpointURL = ""
                }
                Button("保存") {
                    store.addEndpoint(name: newEndpointName, url: newEndpointURL)
                    newEndpointName = ""
                    newEndpointURL = ""
                }
            }
        }
    }
}

private struct AddAPIKeySheet: View {
    @EnvironmentObject private var store: ChatStore
    @Environment(\.dismiss) private var dismiss

    @State private var name: String = "我的 AIHub 令牌"
    @State private var selectedURL: String = "https://aihub.dog"
    @State private var apiKey: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("令牌备注") {
                    TextField("例如：主力 Key", text: $name)
                }

                Section("接入端点") {
                    Picker("选择端点", selection: $selectedURL) {
                        ForEach(store.settings.endpoints) { ep in
                            Text(ep.name).tag(ep.baseURL)
                        }
                    }
                    TextField("或手动输入端点地址", text: $selectedURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                }

                Section("API Key") {
                    SecureField("sk-...", text: $apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button {
                        if let clip = UIPasteboard.general.string {
                            apiKey = clip.trimmingCharacters(in: .whitespacesAndNewlines)
                        }
                    } label: {
                        Label("从剪贴板粘贴", systemImage: "doc.on.clipboard")
                    }
                }
            }
            .navigationTitle("添加 API Key")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                selectedURL = store.settings.endpoints.first?.baseURL ?? "https://aihub.dog"
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") {
                        store.addProfile(name: name, baseURL: selectedURL, rawKey: apiKey)
                        dismiss()
                    }
                    .disabled(apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
