# AIHub iOS 控制台应用

模仿 `https://aihub.dog` 浅色/薄荷绿原生风格，将原本堆叠在长侧边栏的 11 项买家功能分类整理为**底部 4 大类 + 二级菜单**，并通过 **GitHub Actions** 自动编译生成 `.ipa`。

## 菜单分类结构

- **工作台**：顶部二级胶囊切换「仪表盘」｜「供应商大厅」
- **接口**：顶部二级胶囊切换「API 密钥」｜「使用记录」
- **资产**：分组二级菜单页（「订阅与充值」：我的订阅、充值/订阅；「订单、发票与兑换」：我的订单、自助发票、兑换）
- **我的**：分组二级菜单页（「服务与推广」：支持工单、邀请返利；「偏好设置」：深色模式开关、回到首页、清除缓存）

## 构建与安装

推送到 `main` 分支后，在 GitHub **Actions → Build Unsigned iOS IPA** 下载 `AIHub-unsigned-ipa`，使用 **Sideloadly**、**AltStore / SideStore** 或 **TrollStore** 安装到 iPhone。
