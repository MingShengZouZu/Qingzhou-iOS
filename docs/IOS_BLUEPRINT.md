# 轻舟（Qingzhou）iOS / iPadOS 1:1 适配设计蓝图

> 基准版本：Android `com.smbbrowser.app` `v2.0.0`（`../SMBapk`）  
> 目标平台：iOS / iPadOS 17.0+（优先适配 iPadOS 27 真机与 iPhone 响应式布局）  
> 技术栈：Swift 5.10 / Swift 6 + SwiftUI + Swift Package Manager (SPM) + XcodeGen

---

## 1. 架构对齐：Android 多模块 → iOS SPM 多模块

| Android 模块 | iOS 对应模块 | 职责说明 |
| :--- | :--- | :--- |
| `:app`（UI / Navigation / Shell） | `QingzhouApp`（主工程） | 应用入口、三标签悬浮玻璃 Dock（首页 / 设备 / 设置）、极光柔雾背景、羽化毛玻璃顶栏、灵动传输胶囊、悬浮音频胶囊、iPad 宽屏响应式适配 |
| `:app`（`data/model`、`data/storage`、`data/crypto`） | `Packages/QingzhouCore` | 1:1 对齐数据模型（`SmbServer`、`SmbFileItem`、`TransferTask`、`FavoriteFolder`、`SortConfig`、`AppSettings`）、Keychain 硬件加密凭据库、路径规范化工具、应用内 Debug 日志总线 |
| `:app`（`ui/theme`、`ui/common`） | `Packages/QingzhouDesignSystem` | 极光柔雾色板（Crisp Sapphire & Cool Cloud / Luminous Sky & Deep Slate）、9 类文件语义色、`AuroraBackdrop`、`FrostedTopBar`、`QingzhouFloatingDock`、减弱动效开关 |
| `:app`（`data/smb`、`data/transfer`） | `Packages/QingzhouSMB` | 基于 `AMSMB2` / `libsmb2` 的 SMB2/3 客户端、Bonjour (`_smb._tcp`) + 445 并发扫描、共享枚举、随机读流 `SMBRandomAccessReader`、多任务断点续传队列 |
| `:app`（`data/storage/MediaIndexDatabase`） | `Packages/QingzhouIndex` | 基于 `GRDB.swift` 的 SQLite + FTS5（`unicode61`）全文检索（表结构 1:1 对齐 `recent_files` / `media_index` / `media_index_fts`）、后台预热与磁盘 LRU 缩略图缓存 |
| `:app`（`data/media`、`ui/media`） | `Packages/QingzhouMedia` | 视频流式播放器（`KSPlayer` + 自定义手势亮度/音量/进度/长按 2x 锁 + `.srt/.vtt/.ass` 外挂字幕）、音乐引擎（`AVAudioSession` 后台保活 + 锁屏控播 + LRC 滚动）、高清缩放画廊 + EXIF |
| `:plugin-sdk` + `:plugin-office` | `Packages/QingzhouOffice` | **合规静态模块化**：PDF (`PDFKit`)、纯文本/代码编辑、Office 预览（`QLPreviewController` 零体积高还原 + 轻量原生 DOCX/XLSX/PPTX XML 解析器支持 Excel 表内搜索与 PPT 大纲） |
| `:plugin-sdk` + `:plugin-archive` | `Packages/QingzhouArchive` | **合规静态模块化**：自研 `.zip` 远程随机读秒开（基于 `SMBRandomAccessReader`）+ `libarchive` / `7z` / `UnrarKit` 支持 7Z（远程随机读）/ TAR / TGZ / TBZ2 / TXZ / RAR |

---

## 2. 视觉与交互 1:1 规范

### 2.1 色板与语义色（直接复刻 `Color.kt`）
- **浅色模式（Crisp Sapphire & Cool Cloud）**：
  - `Primary`: `#2855C7` · `PrimaryContainer`: `#DCE5FF` · `Tertiary`: `#006B5E`
  - `Background / Surface`: `#ECEFF5` · `SurfaceContainerLowest`: `#FFFFFF` · `SurfaceContainerLow`: `#F4F6FA`
  - `OnBackground`: `#151A24` · `OnSurfaceVariant`: `#535D71` · `Outline`: `#C4CDDF`
- **深色模式（Luminous Sky & Deep Slate）**：
  - `Primary`: `#93B8FF` · `PrimaryContainer`: `#183D8E` · `Tertiary`: `#6DD8C8`
  - `Background / Surface`: `#0B0E14` · `SurfaceContainerLowest`: `#161C28` · `SurfaceContainerLow`: `#111622`
  - `OnBackground`: `#E8EDF6` · `OnSurfaceVariant`: `#9BA6BC` · `Outline`: `#424E66`
- **9 类文件语义强调色**：
  - 文件夹 `#E59B1A` · 图片 `#1E9E68` · 视频 `#E04F5F` · 音频 `#8B5CF6` · 文档 `#2F80ED`
  - 压缩包 `#EA7C24` · 代码 `#0EA5A4` · 安装包 `#56A82E` · 其他 `#64748B`

### 2.2 标志性组件与动效
1. **极光柔雾背景（`AuroraBackdrop`）**：底层不透明底色（零闪白转场）+ 双径向渐变光晕（左上 `0.18, 0.04` 主色柔光 + 右上 `0.88, 0.12` 第三色柔光）。
2. **无缝羽化穿透毛玻璃顶栏**：内容滚动穿透顶栏，滚动后渐显 `.ultraThinMaterial` 与底部羽化遮罩。
3. **悬浮玻璃 Dock（`QingzhouFloatingDock`）**：
   - 三大顶层 Tab：`首页 (HOME)`、`设备 (DEVICES)`、`设置 (SETTINGS)`。
   - 连续弹簧滑动的选中胶囊指示器（`matchedGeometryEffect` + `spring(response: 0.34, dampingFraction: 0.78)`）。
   - 进入二级页面（共享目录/文件浏览器/播放器）时自动平滑收起；在 iPad 横屏大屏下保持居中悬浮宽适比例。
4. **减弱动态效果（`reduceMotion`）**：联动 iOS 系统 `accessibilityReduceMotion` 与应用内独立开关，开启时关闭背景实时模糊与弹性动画。

---

## 3. 核心平台差异与合规改造策略

1. **动态插件（`.dex.jar`）→ 编译期 SPM 模块**：
   - Apple App Store 审核指南 2.5.2 严禁运行时下载执行动态代码。
   - 保持代码层的解耦协议（`OfficeViewerService` / `ArchiveViewerService`），在构建期静态链接到主包，依然保持极轻体积与零跳转页内体验。
2. **应用内更新（GitHub Releases APK）→ 双轨制**：
   - App Store 分发版：走 App Store 更新（可保留版本检查跳转 App Store）。
   - 个人侧载/自用版（Sideloadly / SideStore）：支持 GitHub Releases 版本检查 + 输出 AltStore/SideStore Source JSON，实现 iPad 端无线续签与一键更新。
3. **局域网与后台权限（`Info.plist` + `PrivacyInfo.xcprivacy`）**：
   - `NSLocalNetworkUsageDescription`：说明用于发现并连接局域网 SMB/NAS 设备。
   - `NSBonjourServices`：声明 `_smb._tcp`。
   - `UIBackgroundModes`：声明 `audio`（音乐后台保活与锁屏控播）。
   - `PrivacyInfo.xcprivacy`：声明 `UserDefaults`（`CA92.1`）与文件时间戳（`C617.1`）访问原因。

---

## 4. Windows + iPad 无 Mac 开发与调试闭环

1. **工程维护**：使用 `XcodeGen`（`project.yml`），在 Windows 上新增/修改 `.swift` 文件无需打开 Xcode，CI 自动生成最新 `.xcodeproj`。
2. **云端编译**：GitHub Actions（`macos-latest`）自动执行 `swift test`（核心模块单测）→ `xcodegen generate` → `xcodebuild archive` → 导出未签名 `Qingzhou-unsigned.ipa`。
3. **iPad 真机安装**：Windows 下载 Action 产出的 `.ipa`，通过 **Sideloadly** 或 **SideStore**（免费 Apple ID，iPad 开启开发者模式）USB 安装到 iPadOS 27 真机。
4. **真机排查与日志**：
   - 内置 **轻舟 Debug 诊断抽屉**（设置页入口），实时记录 SMB 握手/错误码、传输速率、索引状态、设备环境信息并支持一键复制。
   - 配合 Windows 端 `pymobiledevice3` 可 USB 直连拉取 iPad 实时 `syslog` 与 `.ips` 崩溃堆栈。

---

## 5. 五阶段里程碑路线图

- **Phase 0（当前立即落地）**：多模块工程骨架 + 极光视觉壳（三 Tab 悬浮玻璃 Dock + 响应式 iPad/iPhone 布局 + Debug 诊断面板）+ GitHub Actions 自动产出可安装 `.ipa`。
- **Phase 1**：接入 `AMSMB2` + Keychain + Bonjour/445 扫描 + 文件浏览（面包屑/列表网格/排序/CRUD）+ 多任务断点续传与右上角灵动传输胶囊。
- **Phase 2**：接入 `GRDB.swift`（SQLite FTS5）+ 首页四大媒体聚合 + 收藏目录 + 最近访问 + 缩略图缓存。
- **Phase 3**：视频流式播放器（`KSPlayer` + 全套手势 + 外挂字幕）+ 音乐播放器（后台保活 + LRC + 悬浮贴边胶囊）+ 高清缩放画廊（EXIF）。
- **Phase 4**：`.zip` / `.7z` 远程随机读秒开 + TAR/RAR + Office/PDF/代码页内预览 + 外部应用打开 + 隐私清单与发布打磨。
