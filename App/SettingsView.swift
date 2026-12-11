import SwiftUI
import UIKit
import QingzhouCore
import QingzhouDesignSystem
import QingzhouIndex

struct SettingsView: View {
    @AppStorage("qz_theme_mode") private var themeModeRaw: String = ThemeMode.system.rawValue
    @AppStorage("qz_reduce_motion") private var reduceMotion: Bool = false
    @AppStorage("qz_show_hidden_files") private var showHiddenFiles: Bool = false
    @AppStorage("qz_enable_thumbnails") private var enableThumbnails: Bool = true
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var showDebugConsole = false
    @State private var cacheClearedToast = false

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

        NavigationStack {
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

                        Button(cacheClearedToast ? "缩略图缓存已清空" : "清空本地缩略图缓存") {
                            Task {
                                await ThumbnailCache.shared.clearAll()
                                cacheClearedToast = true
                                try? await Task.sleep(for: .seconds(2))
                                cacheClearedToast = false
                            }
                        }
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(palette.primary)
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
        }
    }
}
