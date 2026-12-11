# 轻舟（Qingzhou）for iOS / iPadOS

面向 iOS / iPadOS 的现代化局域网 SMB2 / SMB3 文件、影音与文档空间，与 Android 版「轻舟」保持双端一致的视觉语言与核心体验。

- 详细适配与架构设计请查阅：[docs/IOS_BLUEPRINT.md](docs/IOS_BLUEPRINT.md)

## Windows + iPad 无 Mac 快速验证流程（Phase 0）

1. **推送代码到 GitHub**
   ```powershell
   git init
   git add .
   git commit -m "feat: initialize Qingzhou iOS Phase 0 skeleton"
   git branch -M main
   git remote add origin <你的 GitHub 仓库地址>
   git push -u origin main
   ```
2. **获取云端编译的 `.ipa`**
   - 打开 GitHub 仓库 → **Actions** → `Build Qingzhou iOS IPA` → 等待编译完成（约 3~5 分钟）。
   - 在最底部 **Artifacts** 下载 `Qingzhou-iOS-unsigned-ipa`，解压得到 `Qingzhou-unsigned.ipa`。
3. **安装到 iPadOS 真机**
   - 在 iPad 打开：**设置 → 隐私与安全性 → 开发者模式**（开启后按提示重启）。
   - Windows 上打开 **Sideloadly**（或 **AltServer / SideStore**），用数据线连接 iPad，拖入 `Qingzhou-unsigned.ipa` 并输入免费 Apple ID 签名安装。
   - 首次安装后在 iPad 打开：**设置 → 通用 → VPN 与设备管理**，信任你的开发者证书即可启动「轻舟」。
4. **真机日志排查**
   - **应用内**：打开轻舟 → **设置 → 打开内置调试日志控制台**，可直接查看并一键复制日志。
   - **Windows 终端实时日志**（可选）：安装 `pip install pymobiledevice3`，USB 连接 iPad 后即可拉取实时系统日志与崩溃堆栈。
