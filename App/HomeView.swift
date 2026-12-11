import SwiftUI
import QingzhouCore
import QingzhouDesignSystem
import QingzhouSMB
import QingzhouIndex

struct HomeView: View {
    @Bindable var session: AppSessionState

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var searchText = ""
    @State private var searchResults: [IndexedFileRecord] = []

    var body: some View {
        let palette = QingzhouPalette.current(for: colorScheme)
        let savedServers = ServerRepository.shared.servers
        let indexStore = MediaIndexStore.shared
        let favStore = FavoritesRepository.shared
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: 14),
            count: sizeClass == .regular ? 4 : 2
        )

        ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Header
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("轻舟")
                                .font(.system(size: 32, weight: .bold, design: .rounded))
                                .foregroundStyle(palette.onBackground)
                            Text("局域网 SMB2 / SMB3 影音与文档空间")
                                .font(.subheadline)
                                .foregroundStyle(palette.onSurfaceVariant)
                        }
                        Spacer()

                        if !savedServers.isEmpty {
                            Button {
                                indexStore.prewarmAllServers(savedServers)
                            } label: {
                                HStack(spacing: 6) {
                                    if indexStore.isPrewarming {
                                        ProgressView().controlSize(.mini)
                                    } else {
                                        Image(systemName: "sparkles")
                                    }
                                    Text(indexStore.isPrewarming ? "索引中" : "预热索引")
                                        .font(.caption.weight(.semibold))
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(palette.primaryContainer.opacity(0.8), in: Capsule())
                                .foregroundStyle(palette.primary)
                            }
                            .buttonStyle(.plain)
                            .disabled(indexStore.isPrewarming)
                        }

                        TransferCapsuleButton {
                            session.showTransfersSheet = true
                        }
                    }

                    // Global FTS5 Search Bar
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(palette.onSurfaceVariant)
                        TextField("FTS5 全局极速检索（已索引 \(indexStore.indexedFiles.count) 个文件）", text: $searchText)
                            .textFieldStyle(.plain)
                        if !searchText.isEmpty {
                            Button {
                                searchText = ""
                                searchResults = []
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(palette.onSurfaceVariant)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(palette.surfaceLowest.opacity(0.86), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(palette.outline.opacity(0.35), lineWidth: 1)
                    )
                    .onChange(of: searchText) { _, newValue in
                        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                        searchResults = trimmed.isEmpty ? [] : indexStore.search(query: trimmed)
                    }

                    // Live Prewarm Progress Banner (visible right below search bar)
                    if indexStore.isPrewarming || !indexStore.prewarmStatus.isEmpty {
                        HStack(spacing: 8) {
                            if indexStore.isPrewarming {
                                ProgressView()
                                    .controlSize(.mini)
                            } else {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(palette.tertiary)
                                    .font(.caption)
                            }
                            Text(indexStore.prewarmStatus)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(palette.onSurfaceVariant)
                                .lineLimit(1)
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(palette.surfaceLowest.opacity(0.75), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    // Live Search Results
                    if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            sectionHeader(
                                title: "搜索结果",
                                icon: "magnifyingglass",
                                accent: palette.primary,
                                badge: "\(searchResults.count)",
                                palette: palette
                            )

                            if searchResults.isEmpty {
                                Text("未找到匹配文件；若目标目录尚未访问过，可先点击右上角「预热索引」。")
                                    .font(.caption)
                                    .foregroundStyle(palette.onSurfaceVariant)
                                    .padding(14)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(palette.surfaceLowest.opacity(0.8), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            } else {
                                ForEach(searchResults.prefix(30)) { record in
                                    recordRow(record, palette: palette)
                                }
                            }
                        }
                    } else {
                        // 4 Media Aggregation Cards
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(QuickMediaType.allCases) { type in
                                let accent = categoryAccent(for: type)
                                let count = indexStore.count(for: type)
                                Button {
                                    withAnimation(.easeInOut(duration: 0.22)) {
                                        session.activeHomeCategory = type
                                    }
                                } label: {
                                    VStack(alignment: .leading, spacing: 10) {
                                        HStack {
                                            Image(systemName: type.systemImage)
                                                .font(.system(size: 22, weight: .semibold))
                                                .foregroundStyle(accent)
                                                .frame(width: 42, height: 42)
                                                .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                            Spacer()
                                            Text("\(count)")
                                                .font(.title3.weight(.bold).monospacedDigit())
                                                .foregroundStyle(palette.onBackground)
                                        }

                                        Text(type.rawValue)
                                            .font(.headline)
                                            .foregroundStyle(palette.onBackground)

                                        Text(type.subtitle)
                                            .font(.caption)
                                            .foregroundStyle(palette.onSurfaceVariant)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(16)
                                    .background(palette.surfaceLowest.opacity(0.92), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                                            .strokeBorder(palette.outline.opacity(0.28), lineWidth: 1)
                                    )
                                    .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        // 1. 快捷连接 (swapped above 常用目录收藏 & 影像回忆)
                        if !savedServers.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                sectionHeader(
                                    title: "快捷连接",
                                    icon: "server.rack",
                                    accent: palette.primary,
                                    badge: "\(savedServers.count) 台设备",
                                    palette: palette
                                )

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 12) {
                                        ForEach(savedServers) { server in
                                            Button {
                                                withAnimation(.easeInOut(duration: 0.22)) {
                                                    session.openServer(server)
                                                }
                                            } label: {
                                                HStack(spacing: 10) {
                                                    Image(systemName: "server.rack")
                                                        .font(.system(size: 16, weight: .semibold))
                                                        .foregroundStyle(palette.primary)
                                                        .frame(width: 34, height: 34)
                                                        .background(palette.primary.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                                    VStack(alignment: .leading, spacing: 2) {
                                                        Text(server.name)
                                                            .font(.subheadline.weight(.semibold))
                                                            .foregroundStyle(palette.onBackground)
                                                            .lineLimit(1)
                                                        Text(server.hostDisplay)
                                                            .font(.caption2)
                                                            .foregroundStyle(palette.onSurfaceVariant)
                                                            .lineLimit(1)
                                                    }
                                                }
                                                .padding(.horizontal, 14)
                                                .padding(.vertical, 10)
                                                .background(palette.surfaceLowest.opacity(0.94), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                                        .strokeBorder(palette.outline.opacity(0.22), lineWidth: 1)
                                                )
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                            .padding(14)
                            .background(palette.surfaceLow.opacity(0.9), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .strokeBorder(palette.outline.opacity(0.18), lineWidth: 1)
                            )
                        }

                        // 2. 常用目录收藏 (above 影像回忆)
                        if !favStore.favorites.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                sectionHeader(
                                    title: "常用目录收藏",
                                    icon: "star.fill",
                                    accent: QingzhouCategoryAccent.folder,
                                    badge: "\(favStore.favorites.count)",
                                    palette: palette
                                )

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 12) {
                                        ForEach(favStore.favorites) { fav in
                                            Button {
                                                session.openLocation(serverId: fav.serverId, shareName: fav.shareName, path: fav.path)
                                            } label: {
                                                HStack(spacing: 10) {
                                                    Image(systemName: "star.fill")
                                                        .font(.system(size: 15, weight: .semibold))
                                                        .foregroundStyle(QingzhouCategoryAccent.folder)
                                                        .frame(width: 32, height: 32)
                                                        .background(QingzhouCategoryAccent.folder.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                                    VStack(alignment: .leading, spacing: 2) {
                                                        Text(fav.label)
                                                            .font(.subheadline.weight(.semibold))
                                                            .foregroundStyle(palette.onBackground)
                                                            .lineLimit(1)
                                                        Text(fav.displaySubpath)
                                                            .font(.caption2)
                                                            .foregroundStyle(palette.onSurfaceVariant)
                                                            .lineLimit(1)
                                                    }
                                                }
                                                .padding(.horizontal, 14)
                                                .padding(.vertical, 10)
                                                .background(palette.surfaceLowest.opacity(0.94), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                                        .strokeBorder(palette.outline.opacity(0.22), lineWidth: 1)
                                                )
                                            }
                                            .buttonStyle(.plain)
                                            .contextMenu {
                                                Button(role: .destructive) {
                                                    favStore.remove(id: fav.id)
                                                } label: {
                                                    Label("取消收藏", systemImage: "star.slash")
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            .padding(14)
                            .background(palette.surfaceLow.opacity(0.9), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .strokeBorder(palette.outline.opacity(0.18), lineWidth: 1)
                            )
                        }

                        // 3. 最近访问 (above 影像回忆)
                        if !indexStore.recentFiles.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                sectionHeader(
                                    title: "最近访问",
                                    icon: "clock.arrow.circlepath",
                                    accent: palette.tertiary,
                                    badge: "\(min(indexStore.recentFiles.count, 8))",
                                    palette: palette
                                )

                                VStack(spacing: 8) {
                                    ForEach(indexStore.recentFiles.prefix(8)) { record in
                                        recordRow(record, palette: palette)
                                    }
                                }
                            }
                            .padding(14)
                            .background(palette.surfaceLow.opacity(0.9), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .strokeBorder(palette.outline.opacity(0.18), lineWidth: 1)
                            )
                        }

                        // 4. 影像回忆 (below 快捷连接 / 常用目录收藏 / 最近访问)
                        let memories = indexStore.photoMemories
                        if !memories.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack(spacing: 8) {
                                    sectionHeader(
                                        title: "影像回忆",
                                        icon: "photo.on.rectangle.angled",
                                        accent: QingzhouCategoryAccent.image,
                                        badge: nil,
                                        palette: palette
                                    )
                                    Spacer()
                                    Button {
                                        session.activeHomeCategory = .image
                                    } label: {
                                        HStack(spacing: 3) {
                                            Text("全部图片")
                                            Image(systemName: "chevron.right")
                                                .font(.caption2.weight(.semibold))
                                        }
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(palette.primary)
                                    }
                                    .buttonStyle(.plain)
                                }

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 12) {
                                        ForEach(memories) { record in
                                            let server = savedServers.first { $0.id == record.serverId }
                                            Button {
                                                if let server {
                                                    let imgs = memories.filter { $0.serverId == record.serverId && $0.shareName == record.shareName }.map(\.asFileItem)
                                                    let idx = imgs.firstIndex(where: { $0.path == record.path }) ?? 0
                                                    session.openGallery(server: server, shareName: record.shareName, images: imgs, initialIndex: idx)
                                                } else {
                                                    let parent = SmbPathUtils.parent(of: record.path)
                                                    session.openLocation(serverId: record.serverId, shareName: record.shareName, path: parent)
                                                }
                                            } label: {
                                                SmbThumbnailView(
                                                    server: server,
                                                    shareName: record.shareName,
                                                    item: record.asFileItem,
                                                    size: 96,
                                                    cornerRadius: 16
                                                )
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                            .padding(14)
                            .background(palette.surfaceLow.opacity(0.9), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .strokeBorder(palette.outline.opacity(0.18), lineWidth: 1)
                            )
                        }
                    }
                }
                .padding(.horizontal, sizeClass == .regular ? 32 : 18)
                .padding(.top, 16)
            .padding(.bottom, 110)
        }
        .scrollContentBackground(.hidden)
    }

    @ViewBuilder
    private func sectionHeader(
        title: String,
        icon: String,
        accent: Color,
        badge: String?,
        palette: QingzhouPalette
    ) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(accent)
                .frame(width: 24, height: 24)
                .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

            Text(title)
                .font(.headline.weight(.bold))
                .foregroundStyle(palette.onBackground)

            if let badge {
                Text(badge)
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(palette.onSurfaceVariant)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(palette.surface.opacity(0.9), in: Capsule())
            }
        }
    }

    @ViewBuilder
    private func recordRow(_ record: IndexedFileRecord, palette: QingzhouPalette) -> some View {
        let server = ServerRepository.shared.servers.first { $0.id == record.serverId }
        Button {
            if let server {
                let item = record.asFileItem
                MediaIndexStore.shared.recordRecent(server: server, shareName: record.shareName, item: item)
                switch item.category {
                case .image:
                    session.openGallery(server: server, shareName: record.shareName, images: [item], initialIndex: 0)
                case .video:
                    session.openVideo(server: server, shareName: record.shareName, item: item)
                case .audio:
                    session.openAudio(server: server, shareName: record.shareName, track: item, playlist: [item])
                default:
                    session.openDocumentOrArchive(server: server, shareName: record.shareName, item: item)
                }
            } else {
                let parent = SmbPathUtils.parent(of: record.path)
                session.openLocation(serverId: record.serverId, shareName: record.shareName, path: parent)
            }
        } label: {
            HStack(spacing: 12) {
                SmbThumbnailView(
                    server: server,
                    shareName: record.shareName,
                    item: record.asFileItem,
                    size: 40,
                    cornerRadius: 10
                )
                VStack(alignment: .leading, spacing: 3) {
                    Text(record.name)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(palette.onBackground)
                        .lineLimit(1)
                    Text("\(record.displayLocation) · \(SmbPathUtils.formatSize(record.size))")
                        .font(.caption2)
                        .foregroundStyle(palette.onSurfaceVariant)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(palette.onSurfaceVariant)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(palette.surfaceLowest.opacity(0.84), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func categoryAccent(for type: QuickMediaType) -> Color {
        switch type {
        case .image: return QingzhouCategoryAccent.image
        case .video: return QingzhouCategoryAccent.video
        case .document: return QingzhouCategoryAccent.document
        case .audio: return QingzhouCategoryAccent.audio
        }
    }
}
