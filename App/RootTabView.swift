import SwiftUI
import QingzhouCore
import QingzhouDesignSystem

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
                    BrowserView(server: server, shareName: share, session: session)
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
                } else {
                    switch session.activeTab {
                    case .home:
                        HomeView(
                            onOpenServer: { srv in
                                withAnimation(effectiveReduceMotion ? nil : .easeInOut(duration: 0.22)) {
                                    session.openServer(srv)
                                }
                            },
                            onOpenTransfers: {
                                session.showTransfersSheet = true
                            }
                        )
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
        .onChange(of: session.activeTab) { _, newValue in
            DebugLogStore.shared.log(.info, tag: "Nav", "切换底栏标签 -> \(newValue.rawValue)")
        }
    }
}
