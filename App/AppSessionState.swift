import SwiftUI
import Observation
import QingzhouCore
import QingzhouDesignSystem

@MainActor
@Observable
final class AppSessionState {
    var activeTab: QingzhouTab = .home
    var selectedServer: SmbServer?
    var activeShareName: String?
    var clipboard: FileClipboard?
    var showTransfersSheet: Bool = false

    var isInSecondaryPage: Bool {
        selectedServer != nil
    }

    func openServer(_ server: SmbServer) {
        selectedServer = server
        let cleanShare = server.shareName.trimmingCharacters(in: .whitespacesAndNewlines)
        activeShareName = cleanShare.isEmpty ? nil : cleanShare
    }

    func openShare(_ shareName: String) {
        activeShareName = shareName
    }

    func navigateBackFromBrowser() {
        if let server = selectedServer, server.shareName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            activeShareName = nil
        } else {
            selectedServer = nil
            activeShareName = nil
        }
    }

    func closeServer() {
        selectedServer = nil
        activeShareName = nil
    }
}
