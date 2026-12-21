# AIHub iOS 3.0 · 真·客户端（路由级精确绑定）

> v2.x 的问题：网页套壳 + 用「中文文案匹配 + 点击 DOM」跳转。文案一变、菜单收起、simple mode 生效，按钮就点空或跳到错页。
>
> v3 的做法：**不再猜**。每个入口绑定的是 aihub.dog 自己 vue-router 路由表里的**同一行**，路径逐字复制；跳转后 App 还会用 `location.pathname` 反查一次，不一致就当场报警。核心页面直接读站点的 JSON API，用原生 SwiftUI 渲染。

## 一、这版做了什么

### 1. 路由绑定从「猜」变成「对照表」

`AIHub/Models/ConsoleMenu.swift` 里的 `ConsoleSection.path / .routeName` 全部取自线上 bundle
`/assets/index-*.js` 的路由表（`{path:"/keys",name:"Keys"}` 这类字面量），不是人工猜的 URL：

| 原生入口 | 站点路径 | route name | 深链 |
|---|---|---|---|
| 仪表盘 | `/dashboard` | `Dashboard` | 200 |
| 供应商大厅 | `/providers` | `ProviderHall` | 200 |
| API 密钥 | `/keys` | `Keys` | 200 |
| 使用记录 | `/usage` | `Usage` | 200 |
| 额度使用 | `/key-usage` | `KeyUsage` | 200 |
| 可用渠道 | `/available-channels` | `UserAvailableChannels` | 200 |
| 渠道状态 | `/monitor` | `ChannelStatus` | 200 |
| 批量生图 | `/batch-image` | `BatchImageGuide` | 200 |
| 我的订阅 | `/subscriptions` | `Subscriptions` | 200 |
| 充值 / 订阅 | `/purchase` | `PurchaseSubscription` | 200 |
| 我的订单 | `/orders` | `OrderList` | 200 |
| 自助发票 | `/invoices` | `Invoices` | 200 |
| 兑换额度 | `/redeem` | `Redeem` | 200 |
| 支持工单 | `/tickets` | `Tickets` | 200 |
| 邀请返利 | `/affiliate` | `Affiliate` | 200 |
| 个人资料 | `/profile` | `Profile` | 200 |

站点是全 SPA，任何深链都会回落到 `index.html`（实测 16/16 返回 200 且带 `id="app"`），
所以「直接加载 `/keys`」和「在站内点侧边栏 /keys」是**同一个路由、同一个组件**，
不存在套壳常见的"首页 + JS 点击模拟"误差。

### 2. 每跳一次自动校验（运行时兜底）

`ConsoleWebManager.navigate(to:)` 先记下 `expectedPath`，`didFinish` 后用
`evaluateJavaScript("window.location.pathname")` 回读真实路径：

- 相等 → 静默通过
- 被站点重定向到 `/login`、`/home`、`/` → 视为正常的鉴权重定向
- 其它不一致 → 顶部出现橙色横幅「期望路由 /x，实际落在 /y」+ 一键重试

「我的 → 路由自检」页把这张对照表和实时路径并排显示，随时可核对。

### 3. CI 级回归：`tools/verify-routes.mjs`

```bash
node tools/verify-routes.mjs        # 对线上站点做全量校验
node tools/verify-routes.mjs --offline
```

它做三件事：

1. 从 `ConsoleMenu.swift` 抽出 App 侧路由表（所以文档和代码不会漂移）
2. 拉取 `https://aihub.dog` 现网 bundle，抽出站点侧 `path → name` 路由表
3. 逐条比对 **路径存在性 + route name 一致性 + 深链 200 + 返回 SPA 外壳**

任一不符 → 退出码 1，GitHub Actions 会在打包前直接失败。实测输出：

```
 OK   dashboard            /dashboard             Dashboard              http=200
 OK   providers            /providers             ProviderHall           http=200
 ...（16/16 全部通过）
全部 16 个入口与网站原始路由一一对应（路由名 + 深链 200 + SPA 外壳）。
```

## 二、原生渲染范围（真 app 的部分）

原生页面直接调用站点自己的 JSON API（`https://aihub.dog/api/v1`，`Authorization: Bearer <auth_token>`，
响应信封 `{code,message,data}`），不经过 WebView：

| 原生页 | 站点路径 | 用到的接口（与网页完全一致） |
|---|---|---|
| 仪表盘 | `/dashboard` | `GET /user/profile`、`GET /usage/dashboard/stats`、`GET /subscriptions/active` |
| 供应商大厅 | `/providers` | `GET /api/v2/public/providers?view=catalogue`（目录压缩格式，`ProviderHallParser` 还原 `catalogue_refs`）；分组详情：`/public/providers/:id/multiplier-history`、`/public/providers/series?range=24h`、`/public/providers/:id/images`、`/public/providers/groups/:id/reviews`、`GET|PUT /provider-hall/groups/:id/review` |
| API 密钥 | `/keys` | `GET /keys`、`POST /keys`、`PUT /keys/:id`、`DELETE /keys/:id` |
| 使用记录 | `/usage` | `GET /usage`（分页）、`GET /usage/stats` |
| 我的订阅 | `/subscriptions` | `GET /subscriptions`、`GET /subscriptions/progress` |
| 我的订单 | `/orders` | `GET /payment/orders/my`、`POST /payment/orders/:id/cancel` |
| 渠道状态 | `/monitor` | `GET /channel-monitors` |
| 邀请返利 | `/affiliate` | `GET /user/aff`、`POST /user/aff/transfer` |
| 发票 | `/invoices` | `GET /invoices/eligible-orders`、`GET /invoices/my`、`POST /invoices` |
| 支持工单 | `/tickets` | `GET /tickets`、`GET /tickets/categories`、`POST /tickets`、`GET /tickets/:id`、`GET /tickets/:id/messages`、`POST /tickets/:id/replies`、`POST /tickets/:id/close` |
| 兑换额度 | `/redeem` | `POST /redeem`、`GET /redeem/history` |
| 个人资料 | `/profile` | `GET /user/profile`、`GET /user/aff`、`POST /auth/logout` |
| 充值 | `/purchase` | `GET /payment/config`、`GET /payment/limits`、`POST /payment/orders`、`POST /payment/orders/verify`、`GET /payment/orders/:id`、`POST /payment/orders/:id/cancel`；收银台链接用 `SFSafariViewController` 打开（3DS/支付宝唤起仍由站点页面完成） |
| 额度使用 | `/key-usage` | `GET /keys`、`GET /user/api-keys/:id/usage/daily?days=30` |
| 可用渠道 | `/available-channels` | `GET /channels/available`（当前部署返回空数组） |
| 批量生图 | `/batch-image` | `GET/POST https://aihub.dog/v1/images/batches`（Bearer 用用户的 `sk-` 密钥，不是会话 JWT）、`GET /v1/images/batches/:id/items`、`POST /v1/images/batches/:id/cancel` |

`SectionDestination` 是「原生 / 网页」的唯一判定点：`ConsoleSection.hasNativeScreen` 为真走原生视图，
否则回落到同名网页页，所以同一个入口在底部 Dock、资产列表、我的列表、仪表盘快捷入口里表现永远一致。

仍然留在 WebView 的页面：无。订阅购买（`/subscriptions/purchase`）等深层链接仍走网页页，因为它不是侧栏/资产列表的入口。

供应商大厅已经全量原生：目录/筛选/分组（v1）、倍率历史曲线 + 24h 延迟曲线 + 检测图片墙（v2）、
评价列表 + 我的评价读写（v3，`PUT /provider-hall/groups/:id/review`）。

### 关于 `/invoices` 与 `/tickets` 的字段来源

本地后端源码（`Wei-Shaw/sub2api` 快照）里没有发票/工单的 handler，线上部署版本更新。
因此这两个页面的字段是从**线上前端 bundle** 反推的：

- `InvoicesView-*.js`：提交体 `{payment_order_ids, company_title, tax_number, email, user_note}`；
- `invoice-*.js`：申请单展示字段 `createdAt/completedAt/status/amount/companyTitle/taxNumber/email/userNote/orderCount/payment_order_ids`；
- `ticketUnread-*.js`：`GET /tickets`、`/tickets/categories`、`/tickets/:id`、`/tickets/:id/messages`、`POST /tickets`（**multipart**：`category_id`/`title`/`body`）、`POST /tickets/:id/replies`（**multipart** + `version` + `Idempotency-Key`）、`POST /tickets/:id/close`。

因为线上 DTO 存在 `snake_case` 与 `camelCase` 混用，`Models/DecodingHelpers.swift` 用别名查找解码，
`AnyCodable` 风格的宽容解析保证字段改名时页面变空而不是解码崩溃。

网页页里 App 会隐藏站点自带的一套导航外壳，避免和原生 Dock 重复：

| 被隐藏的站点元素 | 来源 | 原因 |
|---|---|---|
| `.navigation-progress-bar` | 站点顶部进度条 | 与原生加载态重复 |
| `aside.sidebar`（`<1024px`） | 站点左侧抽屉导航 | App 已有底部 Dock |
| `header button.btn-icon.lg:hidden`（`<1024px`） | 抽屉的汉堡按钮 | 点了也没东西可开 |
| `div.fixed.bg-black/50`（`<1024px`） | 抽屉的遮罩层 | 同上 |

选择器来自线上 bundle `AppLayout.vue_...js`：抽屉是 `<aside class="sidebar">`，
汉堡按钮是 `class="btn-ghost btn-icon shrink-0 lg:hidden"`（`aria-label="common.toggleMenu"`），
所以只按类名特征隐藏，不改站点 DOM 结构，也就不会影响页面本身的布局和交互。

### 登录 / 会话是怎么接管的

1. 未登录时点任意原生页 →「前往登录」→ 打开站点自己的 `/login`（验证码、OAuth、2FA、支付回调全部照原样工作）
   - 登录浮层使用**独立的 WKWebView**（`Views/LoginBrowser.swift`），不复用控制台那个实例。
     两者共用 `WKWebsiteDataStore.default()`，所以站点写进 `localStorage` 的 token 天然共享；
     但控制台页面不会被登录后的 `/dashboard` 重定向顶掉。
2. 登录成功后，注入脚本把网页 `localStorage` 里的
   `auth_token / refresh_token / token_expires_at / auth_user` 通过 `sessionSnapshot` 通道回传原生层
3. 浮层关闭时调用 `ConsoleWebManager.refreshAfterLogin()`：按控制台**当前所在路径**重新导航一次，
   让 SPA 以登录态在原来的页面启动（而不是停在登录页或 `/dashboard`）
4. Token 存在 Keychain（`SecItemAdd`，`kSecAttrAccessibleAfterFirstUnlock`）
5. `APIClient` 用同一个 `User-Agent` 发请求 —— 这点很重要：后端对会话做了 IP + UA 指纹绑定，
   WebView 和 URLSession 必须用同一个 UA 字符串（`APIClient.userAgent`），否则会被判 `SESSION_BINDING_MISMATCH`
6. 401 时自动走 `POST /auth/refresh`（同一把互斥锁，避免并发刷新把 token 家族踢掉），失败才回登录页
7. 「清除缓存并退出登录」只跳 `navigate(to: .dashboard)`：会话没了以后由站点自己重定向到 `/login`，
   控制台 WebView 不再被手动塞登录页

## 三、目录结构

```
AIHub/
├── AIHubApp.swift                  # 注入 SessionStore / ConsoleWebManager
├── Models/
│   ├── ConsoleMenu.swift           # 路由对照表（唯一事实来源）+ 主题
│   ├── APIModels.swift             # 站点 DTO（字段名 = 后端 json tag）
│   └── FormatHelpers.swift         # 宽松时间/金额格式化
├── Services/
│   ├── APIClient.swift             # Bearer / 信封 / 401 刷新
│   ├── TokenStore.swift            # Keychain
│   ├── SessionStore.swift          # 登录态 + localStorage 桥接
│   └── ConsoleWebManager.swift     # 精确路由加载 + 路由自校验 + JS 桥
└── Views/
    ├── MainTabView.swift           # 4 大 Dock + 分段胶囊 + 原生入口
    ├── ConsoleWebSlot.swift        # 共享 WebView 挂载
    ├── LoginBrowser.swift          # 登录浮层专用 WebView（共享 data store）
    ├── WebRouteView.swift          # 精确路由页 + 路由自检页
    ├── SharedUI.swift              # 液态玻璃 / 卡片 / 登录罩层
    └── Native/
        ├── DashboardView.swift
        ├── KeysView.swift
        ├── RedeemView.swift
        └── ProfileView.swift
```

## 四、构建

推 `main` → Actions「Build Unsigned iOS IPA」会自动先跑 `verify-routes`，再 `xcodegen` + `xcodebuild`
产出 `AIHub-unsigned.ipa`；打 `v*` 标签则自动发 Release。

安装：Sideloadly / AltStore / SideStore 自签，或 TrollStore 直接装。

## 五、已知边界

- **支付流程**（Stripe / Airwallex / 二维码）不重写，走原网页路由 —— 这类流程涉及 3DS、回调域名与站点风控，重写只会更脆弱。
- **会话绑定**：如果站点开启了 IP+UA 会话绑定，运营商切换 IP 后仍可能被踢下线（网页版同样如此），App 只能引导重新登录。
- **接口契约**：原生页依赖的 8 个接口字段已对照后端源码（`sub2api` 的 `dto` 定义）确认；站点若改动字段，原生页会显示错误卡片并保留网页版入口兜底。
## 登录持久化（为什么以前会掉、现在怎么续）

| 掉线原因 | 旧行为 | 现在 |
|---|---|---|
| `auth_token` 24 小时到期 | 等下一次请求 401 才换票，换失败直接清票 | 前台每分钟检查，剩余 < 10 分钟就 refresh（实测 `POST /auth/refresh` 返回新 `access_token` + `refresh_token`，`expires_in` 86400） |
| 会话绑 IP + UA，换网后 refresh 被拒 | 直接登出 | 网页登录时挂钩 `fetch`/`XHR` 抓 `/auth/login` 的账号密码，存 Keychain；refresh 失败时 `POST /auth/login` 静默重登 |
| WebView 的 localStorage 被系统回收 | 空快照被当成登出，连 Keychain 一起清掉 | 空快照一律忽略；页面 `documentStart` 前把 Keychain token 写回 localStorage；被踢到 `/login` 时补种后回到原路由 |
| token 换新后网页还在用旧票 | 无处理 | 换票成功发通知，`ConsoleWebManager` 把 localStorage 同步成同一份 |

开关在「个人资料 → 登录状态」，默认开启；关闭会立刻删除已保存的密码，`退出登录` 与 `清除缓存` 都会清掉凭据。
