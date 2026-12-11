import SwiftUI
import QingzhouCore
import QingzhouDesignSystem
import QingzhouMedia

struct AudioPlayerView: View {
    let onMinimize: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @State private var showPlaylist = false
    @State private var showInfo = false

    var body: some View {
        let manager = AudioPlaybackManager.shared
        let palette = QingzhouPalette.current(for: colorScheme)
        let activeLyricIdx = LrcParser.activeIndex(in: manager.lyrics, at: manager.currentTime)

        ZStack {
            AuroraBackdrop()

            VStack(spacing: 20) {
                // Top bar
                HStack {
                    Button(action: onMinimize) {
                        Image(systemName: "chevron.down")
                            .font(.title3.weight(.semibold))
                            .frame(width: 38, height: 38)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    VStack(spacing: 2) {
                        Text("正在播放")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.onSurfaceVariant)
                        Text(manager.server?.name ?? "轻舟 SMB")
                            .font(.caption2)
                            .foregroundStyle(palette.onSurfaceVariant.opacity(0.8))
                    }

                    Spacer()

                    Button {
                        showInfo = true
                    } label: {
                        Image(systemName: "info.circle")
                            .frame(width: 38, height: 38)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 22)
                .padding(.top, 12)

                // Cover art + Title
                VStack(spacing: 14) {
                    Group {
                        if let art = manager.artwork {
                            Image(uiImage: art)
                                .resizable()
                                .scaledToFill()
                        } else {
                            ZStack {
                                LinearGradient(
                                    colors: [QingzhouCategoryAccent.audio.opacity(0.75), palette.primary.opacity(0.8)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                                Image(systemName: "music.note")
                                    .font(.system(size: 64, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.9))
                            }
                        }
                    }
                    .frame(width: 210, height: 210)
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .shadow(color: .black.opacity(0.22), radius: 20, y: 10)

                    Text((manager.currentItem?.name as NSString?)?.deletingPathExtension ?? "未选择曲目")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(palette.onBackground)
                        .lineLimit(1)
                        .padding(.horizontal, 24)
                }

                // Synced LRC Lyrics view
                if !manager.lyrics.isEmpty {
                    ScrollViewReader { proxy in
                        ScrollView(showsIndicators: false) {
                            LazyVStack(spacing: 10) {
                                ForEach(manager.lyrics) { line in
                                    let isCurrent = line.id == activeLyricIdx
                                    Text(line.text)
                                        .font(isCurrent ? .headline : .subheadline)
                                        .foregroundStyle(isCurrent ? palette.primary : palette.onSurfaceVariant.opacity(0.75))
                                        .multilineTextAlignment(.center)
                                        .id(line.id)
                                }
                            }
                            .padding(.vertical, 12)
                            .padding(.horizontal, 24)
                        }
                        .frame(maxHeight: 160)
                        .onChange(of: activeLyricIdx) { _, nextIdx in
                            if let nextIdx {
                                withAnimation(.easeInOut(duration: 0.3)) {
                                    proxy.scrollTo(nextIdx, anchor: .center)
                                }
                            }
                        }
                    }
                } else {
                    Text("支持后台保活播放与锁屏控制 · 同目录含 .lrc 时自动滚动歌词")
                        .font(.caption)
                        .foregroundStyle(palette.onSurfaceVariant)
                        .padding(.vertical, 12)
                }

                Spacer()

                // Progress + Controls
                VStack(spacing: 16) {
                    VStack(spacing: 6) {
                        Slider(
                            value: Binding(
                                get: { manager.currentTime },
                                set: { manager.seek(to: $0) }
                            ),
                            in: 0...max(manager.duration, 1)
                        )
                        .tint(palette.primary)

                        HStack {
                            Text(formatTime(manager.currentTime))
                            Spacer()
                            Text(formatTime(manager.duration))
                        }
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(palette.onSurfaceVariant)
                    }

                    HStack(spacing: 28) {
                        Button {
                            manager.loopMode = manager.loopMode.next
                        } label: {
                            Image(systemName: manager.loopMode.systemImage)
                                .font(.title3)
                                .foregroundStyle(palette.onSurfaceVariant)
                        }
                        .buttonStyle(.plain)

                        Button { manager.previousTrack() } label: {
                            Image(systemName: "backward.fill")
                                .font(.title2)
                                .foregroundStyle(palette.onBackground)
                        }
                        .buttonStyle(.plain)

                        Button { manager.togglePlayPause() } label: {
                            Image(systemName: manager.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                .font(.system(size: 62))
                                .foregroundStyle(palette.primary)
                        }
                        .buttonStyle(.plain)

                        Button { manager.nextTrack() } label: {
                            Image(systemName: "forward.fill")
                                .font(.title2)
                                .foregroundStyle(palette.onBackground)
                        }
                        .buttonStyle(.plain)

                        Button { showPlaylist = true } label: {
                            Image(systemName: "list.bullet")
                                .font(.title3)
                                .foregroundStyle(palette.onSurfaceVariant)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 28)
            }
        }
        .sheet(isPresented: $showPlaylist) {
            NavigationStack {
                List(Array(manager.playlist.enumerated()), id: \.element.id) { idx, track in
                    Button {
                        manager.selectTrack(at: idx)
                        showPlaylist = false
                    } label: {
                        HStack {
                            Text(track.name)
                                .foregroundStyle(idx == manager.currentIndex ? palette.primary : palette.onBackground)
                                .lineLimit(1)
                            Spacer()
                            if idx == manager.currentIndex {
                                Image(systemName: "waveform")
                                    .foregroundStyle(palette.primary)
                            }
                        }
                    }
                }
                .navigationTitle("播放列表（\(manager.playlist.count)）")
                .navigationBarTitleDisplayMode(.inline)
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showInfo) {
            NavigationStack {
                List {
                    if let item = manager.currentItem {
                        LabeledContent("文件名", value: item.name)
                        LabeledContent("格式", value: item.fileExtension.uppercased())
                        LabeledContent("大小", value: SmbPathUtils.formatSize(item.size))
                        LabeledContent("循环模式", value: manager.loopMode.rawValue)
                        LabeledContent("歌词", value: manager.lyrics.isEmpty ? "无" : "\(manager.lyrics.count) 行")
                    }
                }
                .navigationTitle("音频参数信息")
                .navigationBarTitleDisplayMode(.inline)
            }
            .presentationDetents([.medium])
        }
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "00:00" }
        let total = Int(seconds)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}
