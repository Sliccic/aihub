# AIHub iOS 控制台应用（Apple Liquid Glass）

采用 **Apple 液态玻璃（Liquid Glass）** 悬浮设计与 `https://aihub.dog` 原站柔和炫彩视觉语言，将买家控制台 11 项功能分类整理为**底部 4 大类悬浮 Dock + 顶部悬浮分段器 / 二级分组菜单**，并通过 **GitHub Actions** 自动编译生成 `.ipa`。

## 菜单分类结构

- **工作台**：顶部液态玻璃分段胶囊切换「仪表盘」｜「供应商」
- **接口**：顶部液态玻璃分段胶囊切换「API 密钥」｜「使用记录」
- **资产**：分组二级菜单页（「订阅与充值」：我的订阅、充值/订阅；「订单与权益」：我的订单、自助发票、兑换额度）
- **我的**：分组二级菜单页（「服务与推广」：支持工单、邀请返利；「显示与会话」：深色模式开关、回到首页、在 Safari 打开、清除缓存）

## 构建与发布

- **日常构建**：推送到 `main` 分支后，可在 GitHub **Actions → Build Unsigned iOS IPA** 下载 `AIHub-unsigned-ipa`。
- **正式发布 Release**：推送以 `v` 开头的标签（如 `git tag v2.0.0 && git push origin v2.0.0`）时，会自动在仓库 **Releases** 创建对应版本、生成提交日志并上传 `AIHub-v2.0.0-unsigned.ipa`。

## 安装方式

编译产物为未签名 `.ipa`，请使用 **Sideloadly**、**AltStore / SideStore**（自签）或 **TrollStore**（巨魔）安装到 iPhone。
