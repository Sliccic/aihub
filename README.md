# AIHub iOS 3.0（真·客户端）

`https://aihub.dog` 买家控制台的 iOS 客户端。**v3 不再是"套壳点文案"**：每个按钮绑定的都是站点 vue-router 路由表里的同一行路径，跳转后运行时二次校验；以下九个页面直接调站点 JSON API 用原生 SwiftUI 渲染，数据与网页版同源：

| 原生页 | 站点路径 | 接口 |
|---|---|---|
| 仪表盘 | `/dashboard` | `/user/profile`、`/usage/dashboard/stats`、`/subscriptions/active` |
| API 密钥 | `/keys` | `/keys` CRUD |
| 使用记录 | `/usage` | `/usage`、`/usage/stats` |
| 我的订阅 | `/subscriptions` | `/subscriptions`、`/subscriptions/progress` |
| 我的订单 | `/orders` | `/payment/orders/my`、`/payment/orders/:id/cancel` |
| 渠道状态 | `/monitor` | `/channel-monitors` |
| 邀请返利 | `/affiliate` | `/user/aff`、`/user/aff/transfer` |
| 发票 | `/invoices` | `/invoices/eligible-orders`、`/invoices/my`、`/invoices` |
| 支持工单 | `/tickets` | `/tickets`、`/tickets/categories`、`/tickets/:id/messages`、multipart 提交/回复 |
| 兑换额度 | `/redeem` | `/redeem`、`/redeem/history` |
| 个人资料 | `/profile` | `/user/profile`、`/user/aff`、`/auth/logout` |

- 详细设计、路由对照表与实测证据 → [ROUTING.md](ROUTING.md)
- 路由全量回归：`node tools/verify-routes.mjs`（CI 会在打包前强制执行，16/16 通过才允许出包）

## 菜单结构

- **工作台**：分段胶囊「仪表盘（原生）」｜「供应商大厅（网页 `/providers`）」
- **接口**：分段胶囊「API 密钥（原生）」｜「使用记录（原生）」｜「密钥用量 `/key-usage`」「可用渠道 `/available-channels`」（网页）
- **资产**：订阅与充值（原生我的订阅 / 网页购买）、订单与权益（原生我的订单 / 原生兑换 / 网页发票）、扩展（网页 `/key-usage`、`/available-channels`、`/batch-image`，原生 `/monitor`）
- **我的**：原生个人资料、原生邀请返利、支持工单 `/tickets`（网页）、路由自检、深色模式、退出登录、清除缓存

## 登录

登录走站点自己的 `/login`（验证码 / OAuth / 2FA / 支付回调原样可用），但跑在**独立 WebView** 里，与控制台页面共用 `WKWebsiteDataStore`。登录成功后自动关浮层，并按控制台当前所在路由重新导航一次，让 SPA 在原来的页面以登录态启动 —— 不会停在登录页，也不会被 `/dashboard` 顶掉。

## 构建与发布

- **日常构建**：推 `main` 后在 GitHub **Actions → Build Unsigned iOS IPA** 下载 `AIHub-unsigned-ipa`。
- **正式发布**：`git tag v3.0.0 && git push origin v3.0.0` 自动创建 Release 并上传 `AIHub-v3.0.0-unsigned.ipa`。

## 安装

产物为未签名 `.ipa`：Sideloadly / AltStore / SideStore 自签，或 TrollStore（巨魔）直接安装。