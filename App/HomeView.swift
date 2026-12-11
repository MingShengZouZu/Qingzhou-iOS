import SwiftUI
import QingzhouCore
import QingzhouDesignSystem
import QingzhouSMB

struct HomeView: View {
    let onOpenServer: (SmbServer) -> Void
    let onOpenTransfers: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var searchText = ""

    private struct MediaHubCardItem: Identifiable {
        let id = UUID()
        let title: String
        let subtitle: String
        let icon: String
        let accent: Color
    }

    private let mediaHubs: [MediaHubCardItem] = [
        .init(title: "图片", subtitle: "画廊 · EXIF", icon: "photo.on.rectangle.angled", accent: QingzhouCategoryAccent.image),
        .init(title: "视频", subtitle: "流式直连 · 字幕", icon: "play.rectangle.fill", accent: QingzhouCategoryAccent.video),
        .init(title: "文档", subtitle: "PDF · Office · 代码", icon: "doc.text.fill", accent: QingzhouCategoryAccent.document),
        .init(title: "音频", subtitle: "LRC · 后台保活", icon: "music.note.list", accent: QingzhouCategoryAccent.audio),
    ]

    var body: some View {
        let palette = QingzhouPalette.current(for: colorScheme)
        let savedServers = ServerRepository.shared.servers
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: 14),
            count: sizeClass == .regular ? 4 : 2
        )

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("轻舟")
                                .font(.system(size: 32, weight: .bold, design: .rounded))
                                .foregroundStyle(palette.onBackground)
                            Text("局域网 SMB2 / SMB3 影音与文档空间")
                                .font(.subheadline)
                                .foregroundStyle(palette.onSurfaceVariant)
                        }
                        Spacer()
                        TransferCapsuleButton(onTap: onOpenTransfers)
                    }

                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(palette.onSurfaceVariant)
                        TextField("搜索局域网文件（Phase 2 接入 FTS5 索引）", text: $searchText)
                            .textFieldStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(palette.surfaceLowest.opacity(0.85), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(palette.outline.opacity(0.35), lineWidth: 1)
                    )

                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(mediaHubs) { item in
                            VStack(alignment: .leading, spacing: 10) {
                                Image(systemName: item.icon)
                                    .font(.system(size: 22, weight: .semibold))
                                    .foregroundStyle(item.accent)
                                    .frame(width: 42, height: 42)
                                    .background(item.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                                Text(item.title)
                                    .font(.headline)
                                    .foregroundStyle(palette.onBackground)

                                Text(item.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(palette.onSurfaceVariant)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .background(palette.surfaceLowest.opacity(0.86), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .strokeBorder(palette.outline.opacity(0.28), lineWidth: 1)
                            )
                        }
                    }

                    // Quick access to saved SMB devices
                    if !savedServers.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("快捷连接")
                                .font(.headline)
                                .foregroundStyle(palette.onBackground)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    ForEach(savedServers) { server in
                                        Button {
                                            onOpenServer(server)
                                        } label: {
                                            HStack(spacing: 10) {
                                                Image(systemName: "server.rack")
                                                    .foregroundStyle(palette.primary)
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text(server.name)
                                                        .font(.subheadline.weight(.semibold))
                                                        .foregroundStyle(palette.onBackground)
                                                    Text(server.hostDisplay)
                                                        .font(.caption2)
                                                        .foregroundStyle(palette.onSurfaceVariant)
                                                }
                                            }
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 10)
                                            .background(palette.surfaceLowest.opacity(0.86), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Label("Phase 1：SMB2/3 连接与传输引擎已上线", systemImage: "bolt.horizontal.circle.fill")
                            .font(.headline)
                            .foregroundStyle(palette.tertiary)
                        Text("切换到下方「设备」标签，可一键扫描局域网 Windows / macOS / NAS，自动枚举共享目录并支持多任务下载到「文件」App（我的 iPad → 轻舟）与上传。")
                            .font(.footnote)
                            .foregroundStyle(palette.onSurfaceVariant)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(palette.surfaceLowest.opacity(0.80), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                .padding(.horizontal, sizeClass == .regular ? 32 : 18)
                .padding(.top, 16)
                .padding(.bottom, 110)
            }
            .scrollContentBackground(.hidden)
        }
    }
}
