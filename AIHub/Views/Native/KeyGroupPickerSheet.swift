import SwiftUI

/// 分组选择（创建/编辑密钥、故障转移候选、换组共用）。
/// 站点按厂商分组展示：Anthropic / OpenAI / 国产 / 其他，并支持搜索。
struct KeyGroupPickerSheet: View {
    let title: String
    let groups: [KeyGroupOption]
    let allowsNone: Bool
    let multiSelect: Bool
    /// 传入当前选中（单选时取第一个）。
    let initial: Set<Int64>
    let onConfirm: (Set<Int64>) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var selected: Set<Int64> = []
    @State private var search = ""

    private var filtered: [KeyGroupOption] {
        guard !search.isEmpty else { return groups }
        let needle = search.lowercased()
        return groups.filter {
            $0.name.lowercased().contains(needle) || ($0.publicCode ?? "").lowercased().contains(needle)
        }
    }

    private var sections: [(String, [KeyGroupOption])] {
        let order = ["anthropic", "openai", "gemini", "grok", "domestic", "other"]
        let labels = ["anthropic": "Anthropic / Claude", "openai": "OpenAI / GPT",
                      "gemini": "Gemini", "grok": "Grok / xAI",
                      "domestic": "国产模型", "other": "其他 / 混合"]
        var buckets: [String: [KeyGroupOption]] = [:]
        for group in filtered {
            buckets[group.providerKey, default: []].append(group)
        }
        return order.compactMap { key in
            guard let items = buckets[key], !items.isEmpty else { return nil }
            return (labels[key] ?? key, items)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if allowsNone {
                    Button {
                        if multiSelect {
                            selected.removeAll()
                        } else {
                            selected = []
                            onConfirm([])
                            dismiss()
                        }
                    } label: {
                        HStack {
                            Text("无分组").font(.caption)
                            Spacer()
                            if selected.isEmpty {
                                Image(systemName: "checkmark").font(.caption)
                            }
                        }
                    }
                    .foregroundStyle(.primary)
                }

                ForEach(sections, id: \.0) { section in
                    Section(section.0) {
                        ForEach(section.1) { group in
                            Button {
                                toggle(group)
                            } label: {
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(group.name).font(.caption.weight(.medium))
                                            .foregroundStyle(.primary)
                                        HStack(spacing: 6) {
                                            if let multiplier = group.rateMultiplier {
                                                Text(String(format: "×%.4g", multiplier))
                                                    .font(.system(size: 9, design: .monospaced))
                                                    .foregroundStyle(.secondary)
                                            }
                                            if group.isExclusive == true {
                                                Text("专属").font(.system(size: 8, weight: .semibold))
                                                    .padding(.horizontal, 4).padding(.vertical, 1)
                                                    .background(Capsule().fill(AIHubTheme.iconAmber.opacity(0.16)))
                                                    .foregroundStyle(AIHubTheme.iconAmber)
                                            }
                                            if let sub = group.subscriptionType, sub != "standard" {
                                                Text(sub).font(.system(size: 8))
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                    }
                                    Spacer(minLength: 4)
                                    if selected.contains(group.id) {
                                        Image(systemName: "checkmark")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(AIHubTheme.accent(for: colorScheme))
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .searchable(text: $search, prompt: "搜索分组…")
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                if multiSelect {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("确定") {
                            onConfirm(selected)
                            dismiss()
                        }
                    }
                }
            }
            .onAppear { selected = initial }
        }
    }

    private func toggle(_ group: KeyGroupOption) {
        if multiSelect {
            if selected.contains(group.id) { selected.remove(group.id) }
            else { selected.insert(group.id) }
        } else {
            onConfirm([group.id])
            dismiss()
        }
    }
}

/// 行内「更换分组」的轻量入口。
struct KeyGroupChangeSheet: View {
    let item: APIKeyItem
    let groups: [KeyGroupOption]
    let onChanged: (Int64?) -> Void

    @State private var showPicker = false
    @State private var picked: Set<Int64> = []

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button("选择分组…") {
                        picked = item.groupID.map { [$0] } ?? []
                        showPicker = true
                    }
                    .font(.caption.weight(.semibold))
                    Button("无分组") {
                        onChanged(nil)
                    }
                    .font(.caption)
                } footer: {
                    Text("站点对「换成分组」走 PUT /keys/{id}/group；置空走 PUT /keys/{id} {group_id:null}。")
                        .font(.caption2)
                }
            }
            .navigationTitle("更换分组")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showPicker) {
                KeyGroupPickerSheet(title: "选择分组", groups: groups, allowsNone: true,
                                    multiSelect: false, initial: picked) { result in
                    onChanged(result.first)
                }
            }
        }
        .presentationDetents([.height(220)])
    }
}
