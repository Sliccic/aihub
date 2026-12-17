# AIHub iOS 打包工程（`https://aihub.dog`）

这是一个用于将 `https://aihub.dog` 封装为 iOS 原生 `WKWebView` 应用并通过 **GitHub Actions（免费云端 macOS Runner）** 自动编译生成 `.ipa` 的最小工程。

## 功能特性

- 启动全屏加载 `https://aihub.dog`
- 支持右滑返回、左滑前进手势
- 支持下拉刷新与顶部加载进度条
- 支持 `target="_blank"` / 弹窗链接、JavaScript 弹窗（alert / confirm / prompt）
- 内置网络加载失败重试页面
- 已生成 1024×1024 应用图标（可随时替换 `AIHub/Assets.xcassets/AppIcon.appiconset/AppIcon.png`）

## 使用步骤（生成 `.ipa`）

1. 在 GitHub 上新建一个仓库（公开或私有均可，GitHub 免费账户每月均包含一定额度的 Actions 时长）。
2. 将本文件夹内的所有文件（注意包含隐藏目录 `.github/`）提交并推送到 GitHub 仓库的 `main` 或 `master` 分支：
   ```bash
   git init
   git add .
   git commit -m "init AIHub iOS wrapper"
   git branch -M main
   git remote add origin <你的仓库地址>
   git push -u origin main
   ```
3. 打开 GitHub 仓库页面的 **Actions** 标签页，等待 `Build Unsigned iOS IPA` 工作流运行完成（也可点击 **Run workflow** 手动触发）。
4. 运行成功后，在工作流详情页底部的 **Artifacts** 中下载 `AIHub-unsigned-ipa`，解压即可得到 `AIHub-unsigned.ipa`。

## 如何安装到 iPhone

编译产物为**未签名 `.ipa`**：
- **普通未越狱设备**：使用电脑端 **Sideloadly** 或 **AltStore / SideStore**（用自己的 Apple ID 自签后安装，免费 Apple ID 每 7 天需续签一次）。
- **支持 TrollStore（巨魔）的设备**：直接用 TrollStore 导入 `AIHub-unsigned.ipa` 安装，永久有效。
