# AIHub iOS 控制台应用

专注于 `https://aihub.dog` 控制台的轻量 iOS 应用，使用网站原图标并通过 **GitHub Actions** 自动编译生成 `.ipa`。

## 包含功能

- 启动直接进入 `https://aihub.dog` 控制台，完整呈现 **仪表盘、供应商大厅、API 密钥、支持工单、使用记录、我的订阅、充值/订阅、我的订单、自助发票、兑换、邀请返利、深色模式** 全部功能
- 保留持久登录状态（Cookie / LocalStorage），支持下拉刷新、右滑返回、顶部加载进度条与原生菜单（回到首页、Safari 打开、清除缓存）

## 构建与安装

推送到 `main` 分支后，在 GitHub **Actions → Build Unsigned iOS IPA** 下载 `AIHub-unsigned-ipa`，使用 **Sideloadly**、**AltStore / SideStore** 或 **TrollStore** 安装到 iPhone。
