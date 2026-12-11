import SwiftUI
import QingzhouCore
import QingzhouDesignSystem
import QingzhouMedia

struct RootTabView: View {
    let reduceMotion: Bool
    @State private var session = AppSessionState()
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    private var effectiveReduceMotion: Bool {
        reduceMotion || systemReduceMotion
    }

    var body: some View {
        let palette = QingzhouPalette.current(for: colorScheme)

        ZStack(alignment: .bottom) {
            palette.background.ignoresSafeArea()

            // Keep all 3 root tabs mounted so tab switching is instantaneous with zero flicker
            ZStack {
                HomeView(session: session)
                    .opacity(session.activeTab == .home ? 1 : 0)
                    .allowsHitTesting(session.activeTab == .home && !session.isInSecondaryPage)

                DevicesView(
                    onOpenServer: { srv in
                        withAnimation(effectiveReduceMotion ? nil : .easeInOut(duration: 0.2)) {
                            session.openServer(srv)
                        }
                    },
                    onOpenTransfers: {
                        session.showTransfersSheet = true
                    }
                )
                .opacity(session.activeTab == .devices ? 1 : 0)
                .allowsHitTesting(session.activeTab == .devices && !session.isInSecondaryPage)

                SettingsView()
                    .opacity(session.activeTab == .settings ? 1 : 0)
                    .allowsHitTesting(session.activeTab == .settings && !session.isInSecondaryPage)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Secondary pages sit cleanly on top with an opaque background (zero transition flicker)
            if let category = session.activeHomeCategory {
                MediaCategoryView(type: category, session: session)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(palette.background.ignoresSafeArea())
                    .transition(.move(edge: .trailing))
            }

            if let server = session.selectedServer, session.activeShareName == nil {
                SharesView(
                    server: server,
                    onSelectShare: { share in
                        withAnimation(effectiveReduceMotion ? nil : .easeInOut(duration: 0.2)) {
                            session.openShare(share)
                        }
                    },
                    onBack: {
                        withAnimation(effectiveReduceMotion ? nil : .easeInOut(duration: 0.2)) {
                            session.closeServer()
                        }
                    },
                    onOpenTransfers: {
                        session.showTransfersSheet = true
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.background.ignoresSafeArea())
                .transition(.move(edge: .trailing))
            }

            if let server = session.selectedServer, let share = session.activeShareName {
                BrowserView(
                    server: server,
                    shareName: share,
                    initialPath: session.activeInitialPath,
                    session: session
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.background.ignoresSafeArea())
                .transition(.move(edge: .trailing))
            }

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
        .fullScreenCover(item: $session.pdfViewer) { payload in
            PdfViewerView(server: payload.server, shareName: payload.shareName, item: payload.item) {
                session.pdfViewer = nil
            }
        }
        .fullScreenCover(item: $session.textViewer) { payload in
            TextViewerView(server: payload.server, shareName: payload.shareName, item: payload.item) {
                session.textViewer = nil
            }
        }
        .fullScreenCover(item: $session.officeViewer) { payload in
            OfficeViewerView(server: payload.server, shareName: payload.shareName, item: payload.item) {
                session.officeViewer = nil
            }
        }
        .fullScreenCover(item: $session.zipViewer) { payload in
            ZipViewerView(server: payload.server, shareName: payload.shareName, item: payload.item) {
                session.zipViewer = nil
            }
        }
        .onChange(of: session.activeTab) { _, newValue in
            DebugLogStore.shared.log(.info, tag: "Nav", "切换底栏标签 -> \(newValue.rawValue)")
        }
    }
}
