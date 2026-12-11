import SwiftUI

/// Clean opaque surface backdrop with zero blue flash during page and tab transitions.
public struct AuroraBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme

    public init(reduceMotion: Bool = false) {}

    public var body: some View {
        QingzhouPalette.current(for: colorScheme).background
            .ignoresSafeArea()
    }
}
