# AIHub 原生 iOS 客户端（SwiftUI）

面向 `https://aihub.dog`（AIHub API Gateway）打造的**纯原生 SwiftUI iOS 应用**，并通过 **GitHub Actions（免费云端 macOS Runner）** 自动编译生成 `.ipa`。

## 核心原生功能

- **原生流式对话（Chat）**：
  - 基于 SwiftUI 原生气泡界面、SSE 流式实时输出与思考过程折叠展示
  - 多会话管理与本地持久化存储、系统提示词（System Prompt）与 Temperature / 上下文长度调节
  - 从 `/v1/models` 动态拉取站点模型列表并支持搜索与自定义模型 ID
  - 支持消息复制、中断生成、重新生成
- **密钥与端点管理（Keys）**：
  - 使用 iOS **Keychain** 安全存储多组 API Key，支持一键粘贴与切换
  - 预置 `https://aihub.dog`（优化端点）与 `https://aihub.top`（主站端点），支持自定义端点与一键连通性测试
- **控制台入口（Console）**：
  - 内置 `SFSafariViewController` 一键直达 `https://aihub.dog` 控制台与 `https://aihub.top/tutorial` 文档，方便完成登录、充值、创建令牌并回到原生对话页使用

## 构建 `.ipa`

每次推送到 `main` 分支（或在 GitHub 仓库的 **Actions** 页手动点击 **Run workflow**），工作流会自动执行 `xcodegen generate` 与 `xcodebuild` 打包生成 `AIHub-unsigned.ipa`，在运行详情页底部的 **Artifacts** 中下载 `AIHub-unsigned-ipa` 即可。

## 安装方式

编译产物为未签名 `.ipa`：
- **普通未越狱设备**：使用 **Sideloadly** 或 **AltStore / SideStore** 签名安装
- **支持 TrollStore（巨魔）的设备**：直接导入安装即可
