# AIHub iOS 3.0（真·客户端）

`https://aihub.dog` 买家控制台的 iOS 客户端。**v3 不再是"套壳点文案"**：每个按钮绑定的都是站点 vue-router 路由表里的同一行路径，跳转后运行时二次校验；仪表盘 / 密钥 / 兑换 / 资料四类页面直接调站点 JSON API 用原生 SwiftUI 渲染。

- 详细设计、路由对照表与实测证据 → [ROUTING.md](ROUTING.md)
- 路由全量回归：`node tools/verify-routes.mjs`（CI 会在打包前强制执行，16/16 通过才允许出包）

## 菜单结构

- **工作台**：分段胶囊「仪表盘（原生）」｜「供应商大厅（网页 `/providers`）」
- **接口**：分段胶囊「API 密钥（原生）」｜「使用记录（网页 `/usage`）」
- **资产**：订阅与充值（`/subscriptions`、`/purchase`）、订单与权益（`/orders`、`/invoices`、原生兑换 `/redeem`）、扩展（`/key-usage`、`/available-channels`、`/monitor`、`/batch-image`）
- **我的**：原生个人资料、支持工单 `/tickets`、邀请返利 `/affiliate`、路由自检、深色模式、退出登录、清除缓存

## 登录

登录走站点自己的 `/login`（验证码 / OAuth / 2FA / 支付回调原样可用），但跑在**独立 WebView** 里，与控制台页面共用 `WKWebsiteDataStore`。登录成功后自动关浮层，并按控制台当前所在路由重新导航一次，让 SPA 在原来的页面以登录态启动 —— 不会停在登录页，也不会被 `/dashboard` 顶掉。

## 构建与发布

- **日常构建**：推 `main` 后在 GitHub **Actions → Build Unsigned iOS IPA** 下载 `AIHub-unsigned-ipa`。
- **正式发布**：`git tag v3.0.0 && git push origin v3.0.0` 自动创建 Release 并上传 `AIHub-v3.0.0-unsigned.ipa`。

## 安装

产物为未签名 `.ipa`：Sideloadly / AltStore / SideStore 自签，或 TrollStore（巨魔）直接安装。