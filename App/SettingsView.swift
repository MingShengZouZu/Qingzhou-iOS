import SwiftUI
import UIKit
import QingzhouCore
import QingzhouDesignSystem
import QingzhouIndex
import QingzhouSMB

struct SettingsView: View {
    @AppStorage("qz_theme_mode") private var themeModeRaw: String = ThemeMode.system.rawValue
    @AppStorage("qz_reduce_motion") private var reduceMotion: Bool = false
    @AppStorage("qz_show_hidden_files") private var showHiddenFiles: Bool = false
    @AppStorage("qz_enable_thumbnails") private var enableThumbnails: Bool = true
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var showDebugConsole = false
    @State private var cacheClearedToast = false
    @State private var showFullResetAlert = false
    @State private var fullResetDoneToast = false

    private var themeModeBinding: Binding<ThemeMode> {
        Binding(
            get: { ThemeMode(rawValue: themeModeRaw) ?? .system },
            set: {
                themeModeRaw = $0.rawValue
                DebugLogStore.shared.log(.info, tag: "Settings", "切换主题模式 -> \($0.rawValue)")
            }
        )
    }

    var body: some View {
        let palette = QingzhouPalette.current(for: colorScheme)

        ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("设置")
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.onBackground)

                    // Appearance card
                    VStack(alignment: .leading, spacing: 14) {
                        Text("外观与动效")
                            .font(.headline)
                            .foregroundStyle(palette.onBackground)

                        Picker("主题模式", selection: themeModeBinding) {
                            ForEach(ThemeMode.allCases, id: \.self) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)

                        Toggle("减弱动态效果", isOn: $reduceMotion)
                            .tint(palette.primary)
                    }
                    .padding(16)
                    .background(palette.surfaceLowest.opacity(0.86), in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                    // Browser & Index preferences
                    VStack(alignment: .leading, spacing: 14) {
                        Text("文件浏览与索引")
                            .font(.headline)
                            .foregroundStyle(palette.onBackground)

                        Toggle("显示隐藏文件（以 . 开头）", isOn: $showHiddenFiles)
                            .tint(palette.primary)

                        Toggle("启用图片缩略图缓存", isOn: $enableThumbnails)
                            .tint(palette.primary)

                        HStack {
                            Text("本地 FTS5 已索引文件")
                                .foregroundStyle(palette.onSurfaceVariant)
                            Spacer()
                            Text("\(MediaIndexStore.shared.indexedFiles.count) 条")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(palette.onBackground)
                        }

                        HStack {
                            Text("默认下载目录")
                                .foregroundStyle(palette.onSurfaceVariant)
                            Spacer()
                            Text("我的 iPad / 轻舟 / Downloads")
                                .font(.caption)
                                .foregroundStyle(palette.onBackground)
                        }

                        Button(cacheClearedToast ? "索引与缩略图缓存已清空（设备已保留）" : "一键清空索引与缩略图缓存（保留设备）") {
                            Task {
                                MediaIndexStore.shared.clearAllIndex()
                                await ThumbnailCache.shared.clearAll()
                                SmbClientService.shared.invalidatePool()
                                cacheClearedToast = true
                                try? await Task.sleep(for: .seconds(2.5))
                                cacheClearedToast = false
                            }
                        }
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(palette.primary)

                        Divider()

                        Button(role: .destructive) {
                            showFullResetAlert = true
                        } label: {
                            Text(fullResetDoneToast ? "已彻底重置全部本地数据" : "彻底重置全部本地数据（含设备与 Keychain 凭据）")
                                .font(.footnote.weight(.medium))
                        }
                    }
                    .padding(16)
                    .background(palette.surfaceLowest.opacity(0.86), in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                    // Diagnostics card
                    VStack(alignment: .leading, spacing: 12) {
                        Text("开发与真机诊断")
                            .font(.headline)
                            .foregroundStyle(palette.onBackground)

                        HStack {
                            Text("当前设备")
                                .foregroundStyle(palette.onSurfaceVariant)
                            Spacer()
                            Text("\(UIDevice.current.model) · \(UIDevice.current.systemName) \(UIDevice.current.systemVersion)")
                                .font(.footnote.monospaced())
                                .foregroundStyle(palette.onBackground)
                        }

                        Button {
                            showDebugConsole = true
                        } label: {
                            HStack {
                                Label("打开内置调试日志控制台", systemImage: "terminal.fill")
                                Spacer()
                                Text("\(DebugLogStore.shared.entries.count) 条")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(palette.onSurfaceVariant)
                                Image(systemName: "chevron.right")
                                    .foregroundStyle(palette.onSurfaceVariant)
                            }
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(16)
                    .background(palette.surfaceLowest.opacity(0.86), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                .padding(.horizontal, sizeClass == .regular ? 32 : 18)
                .padding(.top, 16)
                .padding(.bottom, 110)
            }
            .scrollContentBackground(.hidden)
            .sheet(isPresented: $showDebugConsole) {
                DebugConsoleView()
            }
            .alert("彻底重置全部本地数据？", isPresented: $showFullResetAlert) {
                Button("取消", role: .cancel) {}
                Button("确认清空", role: .destructive) {
                    Task {
                        MediaIndexStore.shared.clearAllIndex()
                        await ThumbnailCache.shared.clearAll()
                        ServerRepository.shared.deleteAll()
                        for fav in FavoritesRepository.shared.favorites {
                            FavoritesRepository.shared.remove(id: fav.id)
                        }
                        fullResetDoneToast = true
                        try? await Task.sleep(for: .seconds(2.5))
                        fullResetDoneToast = false
                    }
                }
            } message: {
                Text("将清空已保存的 SMB 设备、Keychain 密码、收藏目录、FTS5 索引与缩略图缓存，等效于全新干净安装。")
            }
    }
}
