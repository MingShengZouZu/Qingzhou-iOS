import SwiftUI
import QingzhouCore
import QingzhouDesignSystem

struct RootTabView: View {
    let reduceMotion: Bool
    @State private var activeTab: QingzhouTab = .home
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    private var effectiveReduceMotion: Bool {
        reduceMotion || systemReduceMotion
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            AuroraBackdrop(reduceMotion: effectiveReduceMotion)

            Group {
                switch activeTab {
                case .home:
                    HomeView()
                case .devices:
                    DevicesView()
                case .settings:
                    SettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            QingzhouFloatingDock(
                activeTab: $activeTab,
                reduceMotion: effectiveReduceMotion
            )
            .padding(.bottom, 16)
        }
        .onChange(of: activeTab) { _, newValue in
            DebugLogStore.shared.log(.info, tag: "Nav", "切换底栏标签 -> \(newValue.rawValue)")
        }
    }
}
