import SwiftUI
import QingzhouDesignSystem
import QingzhouMedia

/// Edge-docking draggable floating audio capsule that stays accessible when minimizing AudioPlayerView.
struct FloatingAudioCapsule: View {
    let onExpand: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var dockedRight = true
    @State private var verticalOffset: CGFloat = -96
    @GestureState private var dragTranslation: CGSize = .zero

    var body: some View {
        let manager = AudioPlaybackManager.shared
        let palette = QingzhouPalette.current(for: colorScheme)

        if let track = manager.currentItem {
            GeometryReader { geo in
                HStack(spacing: 10) {
                    Button(action: onExpand) {
                        HStack(spacing: 8) {
                            Group {
                                if let art = manager.artwork {
                                    Image(uiImage: art)
                                        .resizable()
                                        .scaledToFill()
                                } else {
                                    Image(systemName: "music.note")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.white)
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                        .background(QingzhouCategoryAccent.audio)
                                }
                            }
                            .frame(width: 32, height: 32)
                            .clipShape(Circle())

                            Text((track.name as NSString).deletingPathExtension)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(palette.onBackground)
                                .lineLimit(1)
                                .frame(maxWidth: 110, alignment: .leading)
                        }
                    }
                    .buttonStyle(.plain)

                    Button {
                        manager.togglePlayPause()
                    } label: {
                        Image(systemName: manager.isPlaying ? "pause.fill" : "play.fill")
                            .font(.subheadline)
                            .foregroundStyle(palette.primary)
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain)

                    Button {
                        manager.stop()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(palette.onSurfaceVariant)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(palette.primary.opacity(0.38), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: dockedRight ? .bottomTrailing : .bottomLeading)
                .padding(.horizontal, 16)
                .offset(x: dragTranslation.width, y: verticalOffset + dragTranslation.height)
                .gesture(
                    DragGesture()
                        .updating($dragTranslation) { value, state, _ in
                            state = value.translation
                        }
                        .onEnded { value in
                            let nextY = verticalOffset + value.translation.height
                            let minY = -(geo.size.height - 160)
                            withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                                verticalOffset = min(max(nextY, minY), -84)
                                if dockedRight && value.translation.width < -90 {
                                    dockedRight = false
                                } else if !dockedRight && value.translation.width > 90 {
                                    dockedRight = true
                                }
                            }
                        }
                )
            }
        }
    }
}
