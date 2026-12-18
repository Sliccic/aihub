# AIHub iOS 全功能客户端（SwiftUI + 内置控制台）

面向 `https://aihub.dog` 打造的 iOS 16+ 原生与控制台融合应用，并通过 **GitHub Actions** 自动编译生成 `.ipa`。

## 五大核心模块

1. **对话（纯原生 SwiftUI）**：SSE 流式输出、思考过程折叠、多会话本地持久化、角色预设库、参数调节与 Markdown 导出。
2. **模型广场（纯原生 SwiftUI）**：同步 `/v1/models` 全量模型、按 OpenAI / Claude / Gemini / DeepSeek / Qwen 分组筛选、收藏星标、单模型真实延迟测速与一键开聊。
3. **控制台（完整网页能力 + 原生增强）**：内置持久化 `WKWebView` 承载 `https://aihub.dog` 完整业务（仪表盘、供应商大厅、API 密钥、支持工单、使用记录、我的订阅、充值/订阅、我的订单、自助发票、兑换、邀请返利），顶部集成前进/后退/刷新与「一键导入剪贴板 Key」。
4. **统计与日志（纯原生 SwiftUI）**：本地调用次数、成功率、平均耗时、估算 Token 统计卡片、模型分布柱状图及明细日志。
5. **密钥与设置（纯原生 SwiftUI）**：iOS **Keychain** 多密钥存储与切换、多端点管理、外观深色模式切换（跟随系统 / 浅色 / 深色）、教程与客服入口。

## 获取与安装 `.ipa`

每次推送到 `main` 分支后，前往仓库 **Actions → Build Unsigned iOS IPA** 下载 `AIHub-unsigned-ipa` 产物，使用 **Sideloadly**、**AltStore / SideStore** 或 **TrollStore** 安装到 iPhone。
