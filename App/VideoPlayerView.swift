import SwiftUI
import AVFoundation
import UIKit
import QingzhouCore
import QingzhouSMB
import QingzhouMedia

private struct AVPlayerSurfaceView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerContainerView {
        let view = PlayerContainerView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        view.backgroundColor = .black
        return view
    }

    func updateUIView(_ uiView: PlayerContainerView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }

    final class PlayerContainerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

struct VideoPlayerView: View {
    let server: SmbServer
    let shareName: String
    let item: SmbFileItem
    let subtitlesInFolder: [SmbFileItem]
    let onClose: () -> Void

    @State private var player = AVPlayer()
    @State private var resourceLoader: SmbAssetResourceLoader?
    @State private var isPlaying = false
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var currentTime: TimeInterval = 0
    @State private var duration: TimeInterval = 0
    @State private var showControls = true
    @State private var playbackRate: Float = 1.0
    @State private var isSpeedLocked = false
    @State private var isTempDoubleSpeed = false

    @State private var subtitleCues: [SubtitleCue] = []
    @State private var activeSubtitleName: String?
    @State private var showSubtitlePicker = false
    @State private var showInfoSheet = false
    @State private var videoResolution: String = "读取中..."

    // Gesture HUD state
    @State private var hudText: String?
    @State private var dragStartTime: TimeInterval = 0
    @State private var dragStartBrightness: CGFloat = 0.5
    @State private var dragStartVolume: Float = 1.0
    @State private var gestureMode: GestureMode = .none

    @State private var timeObserver: Any?

    private enum GestureMode {
        case none, seek, brightness, volume
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            AVPlayerSurfaceView(player: player)
                .ignoresSafeArea()

            // Interactive gesture surface
            GeometryReader { geo in
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showControls.toggle()
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 12)
                            .onChanged { value in
                                guard !isTempDoubleSpeed else { return }

                                // If locked at 2.0x, dragging upward on right half cancels lock cleanly
                                if isSpeedLocked && value.startLocation.x >= geo.size.width * 0.5 && value.translation.height < -45 && abs(value.translation.height) > abs(value.translation.width) {
                                    isSpeedLocked = false
                                    playbackRate = 1.0
                                    player.rate = isPlaying ? 1.0 : 0
                                    hudText = "已取消 2.0x 锁定"
                                    return
                                }

                                if gestureMode == .none {
                                    if abs(value.translation.width) > abs(value.translation.height) {
                                        gestureMode = .seek
                                        dragStartTime = currentTime
                                    } else if value.startLocation.x < geo.size.width * 0.5 {
                                        gestureMode = .brightness
                                        dragStartBrightness = UIScreen.main.brightness
                                    } else {
                                        gestureMode = .volume
                                        dragStartVolume = player.volume
                                    }
                                }

                                switch gestureMode {
                                case .seek:
                                    let delta = Double(value.translation.width / max(geo.size.width, 1)) * 180.0
                                    let target = max(0, min(dragStartTime + delta, max(duration, 0)))
                                    hudText = "\(formatTime(target)) / \(formatTime(duration))"
                                case .brightness:
                                    let delta = -value.translation.height / 260.0
                                    let next = min(max(dragStartBrightness + delta, 0.05), 1.0)
                                    UIScreen.main.brightness = next
                                    hudText = "亮度 \(Int(next * 100))%"
                                case .volume:
                                    let delta = Float(-value.translation.height / 260.0)
                                    let next = min(max(dragStartVolume + delta, 0.0), 1.0)
                                    player.volume = next
                                    hudText = "音量 \(Int(next * 100))%"
                                case .none:
                                    break
                                }
                            }
                            .onEnded { value in
                                guard !isTempDoubleSpeed else { return }
                                if gestureMode == .seek {
                                    let delta = Double(value.translation.width / max(geo.size.width, 1)) * 180.0
                                    let target = max(0, min(dragStartTime + delta, max(duration, 0)))
                                    seek(to: target)
                                }
                                gestureMode = .none
                                hudText = nil
                            }
                    )
                    .simultaneousGesture(
                        LongPressGesture(minimumDuration: 0.35)
                            .sequenced(before: DragGesture(minimumDistance: 0))
                            .onChanged { value in
                                switch value {
                                case .first(true):
                                    break
                                case .second(true, nil):
                                    guard isPlaying else { return }
                                    isTempDoubleSpeed = true
                                    player.rate = 2.0
                                    hudText = isSpeedLocked ? "2.0x 已锁定 · 上滑取消" : "2.0x 倍速中 · 下滑锁定"
                                case .second(true, let drag?):
                                    if !isTempDoubleSpeed, isPlaying {
                                        isTempDoubleSpeed = true
                                        player.rate = 2.0
                                    }
                                    if drag.translation.height > 45 && !isSpeedLocked {
                                        isSpeedLocked = true
                                        playbackRate = 2.0
                                        player.rate = 2.0
                                        hudText = "已锁定 2.0x 倍速 · 上滑取消"
                                    } else if drag.translation.height < -45 && isSpeedLocked {
                                        isSpeedLocked = false
                                        playbackRate = 1.0
                                        player.rate = isPlaying ? 1.0 : 0
                                        hudText = "已取消 2.0x 锁定"
                                    }
                                default:
                                    break
                                }
                            }
                            .onEnded { _ in
                                if isTempDoubleSpeed {
                                    isTempDoubleSpeed = false
                                    if !isSpeedLocked {
                                        player.rate = isPlaying ? playbackRate : 0
                                    }
                                    hudText = nil
                                }
                            }
                    )
                    .onTapGesture(count: 2) {
                        togglePlayPause()
                    }
            }

            // Subtitle overlay
            if let cue = SubtitleParser.activeCue(in: subtitleCues, at: currentTime) {
                VStack {
                    Spacer()
                    Text(cue.text)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(Color.black.opacity(0.58), in: RoundedRectangle(cornerRadius: 8))
                        .padding(.bottom, showControls ? 92 : 28)
                        .padding(.horizontal, 24)
                }
                .allowsHitTesting(false)
            }

            // Center gesture HUD / loading / error
            if isLoading {
                ProgressView("正在缓冲 SMB 视频流...")
                    .tint(.white)
                    .foregroundStyle(.white)
                    .padding(18)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
            } else if let errorMessage {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.largeTitle)
                        .foregroundStyle(.orange)
                    Text("无法流式播放此视频")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.8))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                    HStack(spacing: 12) {
                        Button("下载到本地") {
                            TransferManager.shared.enqueueDownload(server: server, shareName: shareName, item: item)
                            onClose()
                        }
                        .buttonStyle(.borderedProminent)
                        Button("返回") { onClose() }
                            .buttonStyle(.bordered)
                            .tint(.white)
                    }
                }
                .padding(24)
                .background(Color.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 20))
            } else if let hudText {
                Text(hudText)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color.black.opacity(0.68), in: Capsule())
            }

            // Controls overlay
            if showControls {
                VStack {
                    // Top bar
                    HStack(spacing: 12) {
                        Button {
                            cleanup()
                            onClose()
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 38, height: 38)
                                .background(Color.black.opacity(0.45), in: Circle())
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text("\(server.name) · \(SmbPathUtils.formatSize(item.size))")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.75))
                        }

                        Spacer()

                        if isSpeedLocked {
                            Button {
                                isSpeedLocked = false
                                isTempDoubleSpeed = false
                                playbackRate = 1.0
                                player.rate = isPlaying ? 1.0 : 0
                                hudText = nil
                            } label: {
                                Label("解除 2x", systemImage: "xmark.circle.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                    .background(.orange, in: Capsule())
                                    .foregroundStyle(.white)
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            showSubtitlePicker = true
                        } label: {
                            Image(systemName: activeSubtitleName == nil ? "captions.bubble" : "captions.bubble.fill")
                                .foregroundStyle(.white)
                                .frame(width: 36, height: 36)
                                .background(Color.black.opacity(0.45), in: Circle())
                        }

                        Button {
                            showInfoSheet = true
                        } label: {
                            Image(systemName: "info.circle")
                                .foregroundStyle(.white)
                                .frame(width: 36, height: 36)
                                .background(Color.black.opacity(0.45), in: Circle())
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 14)

                    Spacer()

                    // Bottom bar
                    VStack(spacing: 10) {
                        HStack(spacing: 10) {
                            Text(formatTime(currentTime))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.white)
                            Slider(
                                value: Binding(
                                    get: { currentTime },
                                    set: { seek(to: $0) }
                                ),
                                in: 0...max(duration, 1)
                            )
                            .tint(.white)
                            Text(formatTime(duration))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.white)
                        }

                        HStack(spacing: 22) {
                            Button { seek(to: max(0, currentTime - 10)) } label: {
                                Image(systemName: "gobackward.10")
                                    .font(.title3)
                                    .foregroundStyle(.white)
                            }
                            Button { togglePlayPause() } label: {
                                Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                    .font(.system(size: 38))
                                    .foregroundStyle(.white)
                            }
                            Button { seek(to: min(duration, currentTime + 10)) } label: {
                                Image(systemName: "goforward.10")
                                    .font(.title3)
                                    .foregroundStyle(.white)
                            }

                            Spacer()

                            Menu {
                                ForEach([Float(0.5), 0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { rate in
                                    Button("\(String(format: "%.2g", rate))x") {
                                        playbackRate = rate
                                        isSpeedLocked = false
                                        if isPlaying { player.rate = rate }
                                    }
                                }
                            } label: {
                                Text("\(String(format: "%.2g", playbackRate))x")
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Color.white.opacity(0.18), in: Capsule())
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 18)
                    .padding(.top, 12)
                    .background(
                        LinearGradient(
                            colors: [.clear, .black.opacity(0.75)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
            }
        }
        .statusBarHidden(!showControls)
        .task {
            await startStreaming()
        }
        .onDisappear {
            cleanup()
        }
        .sheet(isPresented: $showSubtitlePicker) {
            NavigationStack {
                List {
                    Button {
                        subtitleCues = []
                        activeSubtitleName = nil
                        showSubtitlePicker = false
                    } label: {
                        HStack {
                            Text("关闭字幕")
                            Spacer()
                            if activeSubtitleName == nil { Image(systemName: "checkmark") }
                        }
                    }

                    ForEach(subtitlesInFolder) { sub in
                        Button {
                            Task { await loadSubtitle(sub) }
                            showSubtitlePicker = false
                        } label: {
                            HStack {
                                Text(sub.name)
                                Spacer()
                                if activeSubtitleName == sub.name { Image(systemName: "checkmark") }
                            }
                        }
                    }
                }
                .navigationTitle("外挂字幕 (.srt / .vtt / .ass)")
                .navigationBarTitleDisplayMode(.inline)
            }
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $showInfoSheet) {
            NavigationStack {
                List {
                    LabeledContent("文件名", value: item.name)
                    LabeledContent("分辨率", value: videoResolution)
                    LabeledContent("时长", value: formatTime(duration))
                    LabeledContent("大小", value: SmbPathUtils.formatSize(item.size))
                    LabeledContent("路径", value: "/\(shareName)/\(item.path.replacingOccurrences(of: "\\", with: "/"))")
                }
                .navigationTitle("视频参数信息")
                .navigationBarTitleDisplayMode(.inline)
            }
            .presentationDetents([.medium])
        }
    }

    private func startStreaming() async {
        // Pause background music if playing
        if AudioPlaybackManager.shared.isPlaying {
            AudioPlaybackManager.shared.togglePlayPause()
        }
        isLoading = true
        errorMessage = nil

        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)

        let target = StreamTarget(server: server, shareName: shareName, item: item)
        let loader = SmbAssetResourceLoader(target: target)
        resourceLoader = loader
        let asset = loader.makeAsset()
        let playerItem = AVPlayerItem(asset: asset)
        player.replaceCurrentItem(with: playerItem)

        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main
        ) { time in
            let secs = time.seconds
            if secs.isFinite { currentTime = secs }
            if let d = player.currentItem?.duration.seconds, d.isFinite, d > 0 {
                duration = d
                if isLoading { isLoading = false }
            }
            if player.currentItem?.status == .failed {
                isLoading = false
                let ext = item.fileExtension.uppercased()
                errorMessage = player.currentItem?.error?.localizedDescription ?? "iOS 原生解码器暂不支持 .\(ext) 容器，请点击下方下载或用外部播放器打开。"
            }
        }

        player.play()
        player.rate = playbackRate
        isPlaying = true
        DebugLogStore.shared.log(.info, tag: "Video", "开始原生流式播放: \(item.name)")

        // Auto-load matching subtitle if present in folder
        let videoBase = (item.name as NSString).deletingPathExtension.lowercased()
        if let autoSub = subtitlesInFolder.first(where: {
            ($0.name as NSString).deletingPathExtension.lowercased().hasPrefix(videoBase)
        }) {
            await loadSubtitle(autoSub)
        }

        // Read video natural size
        if let tracks = try? await asset.loadTracks(withMediaType: .video), let first = tracks.first,
           let size = try? await first.load(.naturalSize) {
            videoResolution = "\(Int(abs(size.width))) × \(Int(abs(size.height)))"
        }
        isLoading = false
    }

    private func loadSubtitle(_ sub: SmbFileItem) async {
        do {
            let data = try await SmbClientService.shared.readFileData(
                server: server,
                shareName: shareName,
                remotePath: sub.path,
                maxBytes: 4 * 1024 * 1024
            )
            subtitleCues = SubtitleParser.parse(data: data, fileExtension: sub.fileExtension)
            activeSubtitleName = sub.name
            DebugLogStore.shared.log(.info, tag: "Video", "加载字幕: \(sub.name) (\(subtitleCues.count) 条)")
        } catch {
            DebugLogStore.shared.log(.error, tag: "Video", "字幕加载失败: \(error.localizedDescription)")
        }
    }

    private func togglePlayPause() {
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            player.play()
            player.rate = playbackRate
            isPlaying = true
        }
    }

    private func seek(to time: TimeInterval) {
        currentTime = time
        player.seek(to: CMTime(seconds: time, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func cleanup() {
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        resourceLoader?.cancelAll()
        resourceLoader = nil
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "00:00" }
        let total = Int(seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }
}
