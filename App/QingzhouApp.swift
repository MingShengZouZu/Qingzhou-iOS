import SwiftUI
import QingzhouCore
import QingzhouIndex

@main
struct QingzhouApp: App {
    @AppStorage("qz_theme_mode") private var themeModeRaw: String = ThemeMode.system.rawValue
    @AppStorage("qz_reduce_motion") private var reduceMotion: Bool = false

    private static let currentCacheSchemaVersion = 5

    private var preferredColorScheme: ColorScheme? {
        switch ThemeMode(rawValue: themeModeRaw) ?? .system {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    init() {
        let savedSchema = UserDefaults.standard.integer(forKey: "qz_cache_schema_version")
        if savedSchema < Self.currentCacheSchemaVersion {
            UserDefaults.standard.set(Self.currentCacheSchemaVersion, forKey: "qz_cache_schema_version")
            Task {
                await ThumbnailCache.shared.clearAll()
            }
            DebugLogStore.shared.log(.info, tag: "Migration", "检测到覆盖升级 (schema \(savedSchema) -> \(Self.currentCacheSchemaVersion))，已自动清理旧缩略图缓存")
        }
        DebugLogStore.shared.log(.info, tag: "App", "轻舟 iOS v0.5.0 启动成功")
    }

    var body: some Scene {
        WindowGroup {
            RootTabView(reduceMotion: reduceMotion)
                .preferredColorScheme(preferredColorScheme)
        }
    }
}
