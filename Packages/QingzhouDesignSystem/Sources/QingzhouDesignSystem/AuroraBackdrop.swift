import SwiftUI

/// Dual-tone atmospheric aurora background wash matching Android's `Modifier.auroraBackdrop`.
public struct AuroraBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme
    private let reduceMotion: Bool

    public init(reduceMotion: Bool = false) {
        self.reduceMotion = reduceMotion
    }

    public var body: some View {
        let palette = QingzhouPalette.current(for: colorScheme)
        GeometryReader { proxy in
            ZStack {
                palette.background

                if !reduceMotion {
                    RadialGradient(
                        colors: [
                            palette.primaryGlow,
                            palette.primaryGlow.opacity(0.35),
                            .clear,
                        ],
                        center: UnitPoint(x: 0.18, y: 0.04),
                        startRadius: 0,
                        endRadius: max(proxy.size.width, proxy.size.height) * 0.9
                    )

                    RadialGradient(
                        colors: [
                            palette.secondaryGlow,
                            .clear,
                        ],
                        center: UnitPoint(x: 0.88, y: 0.12),
                        startRadius: 0,
                        endRadius: max(proxy.size.width, proxy.size.height) * 0.75
                    )
                }
            }
        }
        .ignoresSafeArea()
    }
}
