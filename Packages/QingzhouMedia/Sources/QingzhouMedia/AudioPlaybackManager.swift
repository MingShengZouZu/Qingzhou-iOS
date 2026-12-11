#if os(iOS)
import Foundation
import AVFoundation
import MediaPlayer
import UIKit
import Observation
import QingzhouCore
import QingzhouSMB

public enum AudioLoopMode: String, CaseIterable, Sendable {
    case sequential = "顺序播放"
    case repeatAll = "列表循环"
    case repeatOne = "单曲循环"
    case shuffle = "随机播放"

    public var systemImage: String {
        switch self {
        case .sequential: return "text.line.first.and.arrowtriangle.forward"
        case .repeatAll: return "repeat"
        case .repeatOne: return "repeat.1"
        case .shuffle: return "shuffle"
        }
    }

    public var next: AudioLoopMode {
        let all = Self.allCases
        let idx = all.firstIndex(of: self) ?? 0
        return all[(idx + 1) % all.count]
    }
}

/// Global background-capable SMB audio player with Lock Screen / Control Center integration,
/// embedded artwork extraction, LRC synced lyrics, playlists, and 4 loop modes.
@MainActor
@Observable
public final class AudioPlaybackManager {
    public static let shared = AudioPlaybackManager()

    public private(set) var server: SmbServer?
    public private(set) var shareName: String = ""
    public private(set) var playlist: [SmbFileItem] = []
    public private(set) var currentIndex: Int = 0
    public private(set) var isPlaying: Bool = false
    public private(set) var isLoading: Bool = false
    public private(set) var currentTime: TimeInterval = 0
    public private(set) var duration: TimeInterval = 0
    public private(set) var artwork: UIImage?
    public private(set) var lyrics: [LrcLine] = []
    public private(set) var errorMessage: String?
    public var loopMode: AudioLoopMode = .repeatAll

    public var currentItem: SmbFileItem? {
        guard playlist.indices.contains(currentIndex) else { return nil }
        return playlist[currentIndex]
    }

    public var hasActiveTrack: Bool {
        currentItem != nil
    }

    private var player: AVPlayer?
    private var resourceLoader: SmbAssetResourceLoader?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var availableLrcItems: [SmbFileItem] = []

    private init() {
        setupRemoteCommands()
    }

    public func play(
        server: SmbServer,
        shareName: String,
        track: SmbFileItem,
        playlist: [SmbFileItem],
        lyricsInFolder: [SmbFileItem] = []
    ) {
        self.server = server
        self.shareName = shareName
        self.playlist = playlist.isEmpty ? [track] : playlist
        self.availableLrcItems = lyricsInFolder
        self.currentIndex = self.playlist.firstIndex(where: { $0.path == track.path }) ?? 0
        loadCurrentTrack()
    }

    public func togglePlayPause() {
        guard let player else { return }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            player.play()
            isPlaying = true
        }
        updateNowPlayingInfo()
    }

    public func seek(to time: TimeInterval) {
        guard let player else { return }
        let clamped = max(0, min(time, max(duration, 0)))
        currentTime = clamped
        player.seek(to: CMTime(seconds: clamped, preferredTimescale: 600))
        updateNowPlayingInfo()
    }

    public func nextTrack() {
        guard !playlist.isEmpty else { return }
        switch loopMode {
        case .repeatOne:
            seek(to: 0)
            player?.play()
            isPlaying = true
            return
        case .shuffle:
            if playlist.count > 1 {
                var nextIdx = Int.random(in: 0..<playlist.count)
                if nextIdx == currentIndex { nextIdx = (nextIdx + 1) % playlist.count }
                currentIndex = nextIdx
            }
        case .repeatAll:
            currentIndex = (currentIndex + 1) % playlist.count
        case .sequential:
            if currentIndex + 1 < playlist.count {
                currentIndex += 1
            } else {
                isPlaying = false
                player?.pause()
                return
            }
        }
        loadCurrentTrack()
    }

    public func previousTrack() {
        guard !playlist.isEmpty else { return }
        if currentTime > 3 {
            seek(to: 0)
            return
        }
        currentIndex = (currentIndex - 1 + playlist.count) % playlist.count
        loadCurrentTrack()
    }

    public func selectTrack(at index: Int) {
        guard playlist.indices.contains(index) else { return }
        currentIndex = index
        loadCurrentTrack()
    }

    public func stop() {
        cleanupPlayer()
        playlist = []
        currentIndex = 0
        isPlaying = false
        currentTime = 0
        duration = 0
        artwork = nil
        lyrics = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func loadCurrentTrack() {
        guard let server, let track = currentItem else { return }
        cleanupPlayer()
        isLoading = true
        errorMessage = nil
        artwork = nil
        lyrics = []
        currentTime = 0
        duration = 0

        configureAudioSession()

        Task { [weak self] in
            guard let self else { return }
            let target = StreamTarget(server: server, shareName: shareName, item: track)
            let loader = SmbAssetResourceLoader(target: target)
            self.resourceLoader = loader
            let asset = loader.makeAsset()
            let playerItem = AVPlayerItem(asset: asset)
            let newPlayer = AVPlayer(playerItem: playerItem)
            self.player = newPlayer

            self.timeObserver = newPlayer.addPeriodicTimeObserver(
                forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
                queue: .main
            ) { [weak self] time in
                Task { @MainActor in
                    guard let self else { return }
                    let secs = time.seconds
                    if secs.isFinite { self.currentTime = secs }
                    if let d = newPlayer.currentItem?.duration.seconds, d.isFinite, d > 0 {
                        self.duration = d
                    }
                    if newPlayer.currentItem?.status == .failed {
                        self.isLoading = false
                        self.errorMessage = newPlayer.currentItem?.error?.localizedDescription ?? "音频解码失败"
                        DebugLogStore.shared.log(.error, tag: "Audio", "音频播放失败: \(self.errorMessage ?? "")")
                    }
                }
            }

            self.endObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: playerItem,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.nextTrack()
                }
            }

            newPlayer.play()
            self.isPlaying = true
            self.isLoading = false
            self.updateNowPlayingInfo()
            DebugLogStore.shared.log(.info, tag: "Audio", "开始原生流式播放: \(track.name)")

            // Load embedded artwork & matching LRC asynchronously
            Task { [weak self] in
                await self?.extractArtwork(from: asset)
                await self?.loadMatchingLyrics(for: track, server: server, shareName: self?.shareName ?? "")
            }
        }
    }

    private func extractArtwork(from asset: AVURLAsset) async {
        guard let metadata = try? await asset.load(.commonMetadata) else { return }
        for item in metadata where item.commonKey == .commonKeyArtwork {
            if let data = try? await item.load(.dataValue), let img = UIImage(data: data) {
                self.artwork = img
                self.updateNowPlayingInfo()
                break
            }
        }
    }

    private func loadMatchingLyrics(for track: SmbFileItem, server: SmbServer, shareName: String) async {
        let baseName = (track.name as NSString).deletingPathExtension.lowercased()
        guard let matchedLrc = availableLrcItems.first(where: {
            ($0.name as NSString).deletingPathExtension.lowercased() == baseName
        }) else { return }

        if let data = try? await SmbClientService.shared.readFileData(
            server: server,
            shareName: shareName,
            remotePath: matchedLrc.path,
            maxBytes: 2 * 1024 * 1024
        ) {
            self.lyrics = LrcParser.parse(data: data)
            DebugLogStore.shared.log(.info, tag: "Audio", "已加载 LRC 歌词: \(matchedLrc.name) (\(self.lyrics.count) 行)")
        }
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        try? session.setActive(true)
    }

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                if self?.isPlaying == false { self?.togglePlayPause() }
            }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                if self?.isPlaying == true { self?.togglePlayPause() }
            }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.nextTrack() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previousTrack() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            if let posEvent = event as? MPChangePlaybackPositionCommandEvent {
                Task { @MainActor in self?.seek(to: posEvent.positionTime) }
                return .success
            }
            return .commandFailed
        }
    }

    private func updateNowPlayingInfo() {
        guard let track = currentItem else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: (track.name as NSString).deletingPathExtension,
            MPMediaItemPropertyArtist: server?.name ?? "轻舟 SMB",
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        if let artwork {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: artwork.size) { _ in artwork }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func cleanupPlayer() {
        if let timeObserver, let player {
            player.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
        player?.pause()
        player = nil
        resourceLoader?.cancelAll()
        resourceLoader = nil
    }
}
#endif
