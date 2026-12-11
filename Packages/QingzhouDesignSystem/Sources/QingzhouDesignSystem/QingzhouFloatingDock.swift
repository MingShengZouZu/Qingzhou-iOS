import SwiftUI

public enum QingzhouTab: String, CaseIterable, Identifiable, Sendable {
    case home = "首页"
    case devices = "设备"
    case settings = "设置"

    public var id: String { rawValue }

    public var systemImage: String {
        switch self {
        case .home: return "house.fill"
        case .devices: return "externaldrive.connected.to.line.below.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

/// Fluid floating glass Dock matching Android's `QingzhouFloatingDock` with a spring-gliding pill indicator.
public struct QingzhouFloatingDock: View {
    @Binding private var activeTab: QingzhouTab
    private let reduceMotion: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var pillNamespace

    public init(activeTab: Binding<QingzhouTab>, reduceMotion: Bool = false) {
        self._activeTab = activeTab
        self.reduceMotion = reduceMotion
    }

    public var body: some View {
        let palette = QingzhouPalette.current(for: colorScheme)
        HStack(spacing: 6) {
            ForEach(QingzhouTab.allCases) { tab in
                let isSelected = activeTab == tab
                Button {
                    if reduceMotion {
                        activeTab = tab
                    } else {
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                            activeTab = tab
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 16, weight: .semibold))
                        Text(tab.rawValue)
                            .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    }
                    .foregroundStyle(isSelected ? palette.primary : palette.onSurfaceVariant)
                    .frame(minWidth: 88, minHeight: 46)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(palette.primaryContainer.opacity(colorScheme == .dark ? 0.65 : 0.85))
                                .matchedGeometryEffect(id: "dock_pill", in: pillNamespace)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(palette.outline.opacity(0.35), lineWidth: 1)
        )
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.12), radius: 18, y: 8)
    }
}
