import SafariServices
import SwiftUI

struct ConsolePortalView: View {
    @EnvironmentObject private var store: ChatStore
    @Binding var selectedTab: Int

    @State private var activeSafariURL: IdentifiableURL?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            Image(systemName: "cpu.fill")
                                .font(.title2)
                                .foregroundStyle(.white)
                                .frame(width: 46, height: 46)
                                .background(Color(red: 0.01, green: 0.43, blue: 0.72))
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                            VStack(alignment: .leading, spacing: 2) {
                                Text("AIHub API Gateway")
                                    .font(.headline)
                                Text(store.activeAPIKey == nil ? "未绑定 API Key" : "已连接 · \(store.activeBaseURL)")
                                    .font(.caption)
                                    .foregroundStyle(store.activeAPIKey == nil ? .orange : .green)
                            }
                        }

                        Text("登录、订阅充值、生成令牌或提交工单需在 AIHub 网页控制台完成。获取 `sk-` 令牌后回到「密钥」页粘贴即可使用全原生对话。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }

                Section("平台服务入口") {
                    Button {
                        activeSafariURL = IdentifiableURL(url: URL(string: "https://aihub.dog")!)
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("打开 AIHub 控制台 (aihub.dog)")
                                    .foregroundStyle(.primary)
                                Text("登录账户 / 创建 API Key / 查看额度与账单")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "safari.fill")
                                .foregroundStyle(Color(red: 0.01, green: 0.43, blue: 0.72))
                        }
                    }

                    Button {
                        activeSafariURL = IdentifiableURL(url: URL(string: "https://aihub.top/tutorial")!)
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("接入教程与文档")
                                    .foregroundStyle(.primary)
                                Text("aihub.top/tutorial")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "book.closed.fill")
                                .foregroundStyle(.indigo)
                        }
                    }
                }

                Section("快速上手步骤") {
                    Label("1. 点击上方「打开 AIHub 控制台」完成登录并复制 API Key", systemImage: "1.circle")
                        .font(.subheadline)
                    Button {
                        selectedTab = 1
                    } label: {
                        Label("2. 前往「密钥」页粘贴 Key 并测试模型连通性", systemImage: "2.circle")
                            .font(.subheadline)
                    }
                    Button {
                        selectedTab = 0
                    } label: {
                        Label("3. 回到「对话」页，切换模型开始原生流式聊天", systemImage: "3.circle")
                            .font(.subheadline)
                    }
                }

                Section("支持与联系") {
                    HStack {
                        Text("客服 / 反馈")
                        Spacer()
                        Text("Tg：@DEWENBOSS")
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    HStack {
                        Text("主站地址")
                        Spacer()
                        Text("https://aihub.top")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("控制台")
            .sheet(item: $activeSafariURL) { item in
                SafariView(url: item.url)
                    .ignoresSafeArea()
            }
        }
    }
}

private struct IdentifiableURL: Identifiable {
    let id = UUID()
    let url: URL
}

private struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}
