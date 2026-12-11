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

        NavigationStack {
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

                    // Live Search Results
                    if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("搜索结果（\(searchResults.count)）")
                                .font(.headline)
                                .foregroundStyle(palette.onBackground)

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
                                    .background(palette.surfaceLowest.opacity(0.86), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                                            .strokeBorder(palette.outline.opacity(0.28), lineWidth: 1)
                                    )
                                    .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        // Favorite Folders
                        if !favStore.favorites.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("常用目录收藏")
                                    .font(.headline)
                                    .foregroundStyle(palette.onBackground)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 12) {
                                        ForEach(favStore.favorites) { fav in
                                            Button {
                                                session.openLocation(serverId: fav.serverId, shareName: fav.shareName, path: fav.path)
                                            } label: {
                                                HStack(spacing: 10) {
                                                    Image(systemName: "star.fill")
                                                        .foregroundStyle(QingzhouCategoryAccent.folder)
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
                                                .background(palette.surfaceLowest.opacity(0.86), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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
                        }

                        // Photo Memories Strip
                        let memories = indexStore.photoMemories
                        if !memories.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text("影像回忆")
                                        .font(.headline)
                                        .foregroundStyle(palette.onBackground)
                                    Spacer()
                                    Button("全部图片") {
                                        session.activeHomeCategory = .image
                                    }
                                    .font(.caption.weight(.medium))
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
                                                    size: 92,
                                                    cornerRadius: 16
                                                )
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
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
                                                withAnimation(.easeInOut(duration: 0.22)) {
                                                    session.openServer(server)
                                                }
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

                        // Recent Files
                        if !indexStore.recentFiles.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("最近访问")
                                    .font(.headline)
                                    .foregroundStyle(palette.onBackground)

                                ForEach(indexStore.recentFiles.prefix(8)) { record in
                                    recordRow(record, palette: palette)
                                }
                            }
                        }

                        if !indexStore.prewarmStatus.isEmpty {
                            Text(indexStore.prewarmStatus)
                                .font(.caption)
                                .foregroundStyle(palette.tertiary)
                        }
                    }
                }
                .padding(.horizontal, sizeClass == .regular ? 32 : 18)
                .padding(.top, 16)
                .padding(.bottom, 110)
            }
            .scrollContentBackground(.hidden)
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
                    let parent = SmbPathUtils.parent(of: record.path)
                    session.openLocation(serverId: record.serverId, shareName: record.shareName, path: parent)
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
