import SwiftUI
import Observation
import QingzhouCore
import QingzhouDesignSystem
import QingzhouSMB
import QingzhouMedia

struct VideoViewerPayload: Identifiable {
    let id = UUID()
    let server: SmbServer
    let shareName: String
    let item: SmbFileItem
    let subtitles: [SmbFileItem]
}

struct GalleryViewerPayload: Identifiable {
    let id = UUID()
    let server: SmbServer
    let shareName: String
    let images: [SmbFileItem]
    let initialIndex: Int
}

struct FileViewerPayload: Identifiable {
    let id = UUID()
    let server: SmbServer
    let shareName: String
    let item: SmbFileItem
}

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

    // Phase 3 immersive media viewers
    var videoViewer: VideoViewerPayload?
    var galleryViewer: GalleryViewerPayload?
    var showAudioPlayerFullScreen: Bool = false

    // Phase 4 document & archive viewers
    var pdfViewer: FileViewerPayload?
    var textViewer: FileViewerPayload?
    var officeViewer: FileViewerPayload?
    var zipViewer: FileViewerPayload?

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

    func openVideo(server: SmbServer, shareName: String, item: SmbFileItem, subtitles: [SmbFileItem] = []) {
        videoViewer = VideoViewerPayload(server: server, shareName: shareName, item: item, subtitles: subtitles)
    }

    func openGallery(server: SmbServer, shareName: String, images: [SmbFileItem], initialIndex: Int) {
        galleryViewer = GalleryViewerPayload(server: server, shareName: shareName, images: images, initialIndex: initialIndex)
    }

    func openAudio(
        server: SmbServer,
        shareName: String,
        track: SmbFileItem,
        playlist: [SmbFileItem],
        lyrics: [SmbFileItem] = []
    ) {
        AudioPlaybackManager.shared.play(
            server: server,
            shareName: shareName,
            track: track,
            playlist: playlist,
            lyricsInFolder: lyrics
        )
        showAudioPlayerFullScreen = true
    }

    func openDocumentOrArchive(server: SmbServer, shareName: String, item: SmbFileItem) {
        let payload = FileViewerPayload(server: server, shareName: shareName, item: item)
        if item.isPdf {
            pdfViewer = payload
        } else if item.isZip {
            zipViewer = payload
        } else if item.category == .code || ["txt", "md", "markdown", "log", "ini", "cfg", "conf", "toml", "env", "sql", "srt", "vtt", "ass", "ssa", "lrc"].contains(item.fileExtension) {
            textViewer = payload
        } else {
            officeViewer = payload
        }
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
