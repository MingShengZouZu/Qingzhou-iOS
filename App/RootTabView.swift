import SwiftUI
import QingzhouCore
import QingzhouDesignSystem
import QingzhouMedia

struct RootTabView: View {
    let reduceMotion: Bool
    @State private var session = AppSessionState()
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    private var effectiveReduceMotion: Bool {
        reduceMotion || systemReduceMotion
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            AuroraBackdrop(reduceMotion: effectiveReduceMotion)

            Group {
                if let server = session.selectedServer, let share = session.activeShareName {
                    BrowserView(
                        server: server,
                        shareName: share,
                        initialPath: session.activeInitialPath,
                        session: session
                    )
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                } else if let server = session.selectedServer {
                    SharesView(
                        server: server,
                        onSelectShare: { share in
                            withAnimation(effectiveReduceMotion ? nil : .easeInOut(duration: 0.22)) {
                                session.openShare(share)
                            }
                        },
                        onBack: {
                            withAnimation(effectiveReduceMotion ? nil : .easeInOut(duration: 0.22)) {
                                session.closeServer()
                            }
                        },
                        onOpenTransfers: {
                            session.showTransfersSheet = true
                        }
                    )
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                } else if let category = session.activeHomeCategory {
                    MediaCategoryView(type: category, session: session)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                } else {
                    switch session.activeTab {
                    case .home:
                        HomeView(session: session)
                    case .devices:
                        DevicesView(
                            onOpenServer: { srv in
                                withAnimation(effectiveReduceMotion ? nil : .easeInOut(duration: 0.22)) {
                                    session.openServer(srv)
                                }
                            },
                            onOpenTransfers: {
                                session.showTransfersSheet = true
                            }
                        )
                    case .settings:
                        SettingsView()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Edge-docking floating audio capsule when music is active and minimized
            if AudioPlaybackManager.shared.hasActiveTrack && !session.showAudioPlayerFullScreen {
                FloatingAudioCapsule {
                    session.showAudioPlayerFullScreen = true
                }
            }

            // Floating Glass Dock (auto-hides on secondary pages)
            if !session.isInSecondaryPage {
                QingzhouFloatingDock(
                    activeTab: $session.activeTab,
                    reduceMotion: effectiveReduceMotion
                )
                .padding(.bottom, 16)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .sheet(isPresented: $session.showTransfersSheet) {
            TransfersSheetView()
        }
        .fullScreenCover(item: $session.videoViewer) { payload in
            VideoPlayerView(
                server: payload.server,
                shareName: payload.shareName,
                item: payload.item,
                subtitlesInFolder: payload.subtitles
            ) {
                session.videoViewer = nil
            }
        }
        .fullScreenCover(item: $session.galleryViewer) { payload in
            ImageGalleryView(
                server: payload.server,
                shareName: payload.shareName,
                images: payload.images,
                initialIndex: payload.initialIndex
            ) {
                session.galleryViewer = nil
            }
        }
        .fullScreenCover(isPresented: $session.showAudioPlayerFullScreen) {
            AudioPlayerView {
                session.showAudioPlayerFullScreen = false
            }
        }
        .onChange(of: session.activeTab) { _, newValue in
            DebugLogStore.shared.log(.info, tag: "Nav", "切换底栏标签 -> \(newValue.rawValue)")
        }
    }
}
