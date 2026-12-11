import SwiftUI
import Observation
import QingzhouCore
import QingzhouDesignSystem
import QingzhouSMB

@MainActor
@Observable
final class AppSessionState {
    var activeTab: QingzhouTab = .home
    var activeHomeCategory: QuickMediaType?
    var selectedServer: SmbServer?
    var activeShareName: String?
    var activeInitialPath: String = ""
    var clipboard: FileClipboard?
    var showTransfersSheet: Bool = false

    var isInSecondaryPage: Bool {
        selectedServer != nil || activeHomeCategory != nil
    }

    func openServer(_ server: SmbServer) {
        activeHomeCategory = nil
        selectedServer = server
        activeInitialPath = ""
        let cleanShare = server.shareName.trimmingCharacters(in: .whitespacesAndNewlines)
        activeShareName = cleanShare.isEmpty ? nil : cleanShare
    }

    func openShare(_ shareName: String, initialPath: String = "") {
        activeInitialPath = SmbPathUtils.normalize(initialPath)
        activeShareName = shareName
    }

    func openLocation(serverId: String, shareName: String, path: String) {
        guard let server = ServerRepository.shared.servers.first(where: { $0.id == serverId }) else { return }
        activeHomeCategory = nil
        selectedServer = server
        activeInitialPath = SmbPathUtils.normalize(path)
        activeShareName = shareName
    }

    func navigateBackFromBrowser() {
        activeInitialPath = ""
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
        activeInitialPath = ""
    }
}
