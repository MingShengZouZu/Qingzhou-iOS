import SwiftUI
import QingzhouCore

@main
struct QingzhouApp: App {
    @AppStorage("qz_theme_mode") private var themeModeRaw: String = ThemeMode.system.rawValue
    @AppStorage("qz_reduce_motion") private var reduceMotion: Bool = false

    private var preferredColorScheme: ColorScheme? {
        switch ThemeMode(rawValue: themeModeRaw) ?? .system {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    init() {
        DebugLogStore.shared.log(.info, tag: "App", "轻舟 iOS Phase 0 启动成功 (iOS/iPadOS 17.0+)")
    }

    var body: some Scene {
        WindowGroup {
            RootTabView(reduceMotion: reduceMotion)
                .preferredColorScheme(preferredColorScheme)
        }
    }
}
