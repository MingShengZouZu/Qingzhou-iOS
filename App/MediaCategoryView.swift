import SwiftUI
import QingzhouCore
import QingzhouDesignSystem
import QingzhouSMB
import QingzhouIndex

struct MediaCategoryView: View {
    let type: QuickMediaType
    @Bindable var session: AppSessionState

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var filterText = ""

    private var filteredItems: [IndexedFileRecord] {
        let all = MediaIndexStore.shared.items(for: type)
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return all }
        return all.filter { $0.name.localizedCaseInsensitiveContains(q) || $0.path.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        let palette = QingzhouPalette.current(for: colorScheme)
        let items = filteredItems

        VStack(spacing: 0) {
            // Top bar
            HStack(spacing: 12) {
                Button {
                    session.activeHomeCategory = nil
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 36, height: 36)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 2) {
                    Text(type.rawValue)
                        .font(.headline)
                        .foregroundStyle(palette.onBackground)
                    Text("已索引 \(items.count) 项 · \(type.subtitle)")
                        .font(.caption2)
                        .foregroundStyle(palette.onSurfaceVariant)
                }

                Spacer()

                TransferCapsuleButton {
                    session.showTransfersSheet = true
                }
            }
            .padding(.horizontal, sizeClass == .regular ? 28 : 16)
            .padding(.vertical, 12)

            // Search bar
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(palette.onSurfaceVariant)
                TextField("在\(type.rawValue)中筛选...", text: $filterText)
                    .textFieldStyle(.plain)
                if !filterText.isEmpty {
                    Button { filterText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(palette.onSurfaceVariant)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(palette.surfaceLowest.opacity(0.84), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.horizontal, sizeClass == .regular ? 28 : 16)
            .padding(.bottom, 10)

            if items.isEmpty {
                Spacer()
                ContentUnavailableView(
                    "暂无已索引的\(type.rawValue)",
                    systemImage: type.systemImage,
                    description: Text("浏览设备目录或点击首页「预热索引」后，这里的媒体将自动聚合。")
                )
                Spacer()
            } else if type == .image {
                let cols = Array(
                    repeating: GridItem(.flexible(), spacing: 10),
                    count: sizeClass == .regular ? 5 : 3
                )
                ScrollView {
                    LazyVGrid(columns: cols, spacing: 10) {
                        ForEach(items) { record in
                            let server = ServerRepository.shared.servers.first { $0.id == record.serverId }
                            Button {
                                openMediaOrFolder(for: record)
                            } label: {
                                VStack(spacing: 6) {
                                    SmbThumbnailView(
                                        server: server,
                                        shareName: record.shareName,
                                        item: record.asFileItem,
                                        size: sizeClass == .regular ? 120 : 96,
                                        cornerRadius: 14
                                    )
                                    Text(record.name)
                                        .font(.caption2)
                                        .foregroundStyle(palette.onBackground)
                                        .lineLimit(1)
                                }
                                .padding(8)
                                .background(palette.surfaceLowest.opacity(0.82), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .contextMenu { recordMenu(record) }
                        }
                    }
                    .padding(.horizontal, sizeClass == .regular ? 28 : 16)
                    .padding(.vertical, 8)
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(items) { record in
                            let server = ServerRepository.shared.servers.first { $0.id == record.serverId }
                            Button {
                                openMediaOrFolder(for: record)
                            } label: {
                                HStack(spacing: 12) {
                                    SmbThumbnailView(
                                        server: server,
                                        shareName: record.shareName,
                                        item: record.asFileItem,
                                        size: 42,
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
                                .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .contextMenu { recordMenu(record) }
                        }
                    }
                    .padding(.horizontal, sizeClass == .regular ? 28 : 16)
                    .padding(.vertical, 8)
                }
            }
        }
    }

    @ViewBuilder
    private func recordMenu(_ record: IndexedFileRecord) -> some View {
        Button {
            openFolder(for: record)
        } label: {
            Label("定位到所在目录", systemImage: "folder")
        }
        if let server = ServerRepository.shared.servers.first(where: { $0.id == record.serverId }) {
            Button {
                MediaIndexStore.shared.recordRecent(server: server, shareName: record.shareName, item: record.asFileItem)
                TransferManager.shared.enqueueDownload(server: server, shareName: record.shareName, item: record.asFileItem)
            } label: {
                Label("下载到我的 iPad", systemImage: "arrow.down.circle")
            }
        }
    }

    private func openMediaOrFolder(for record: IndexedFileRecord) {
        guard let server = ServerRepository.shared.servers.first(where: { $0.id == record.serverId }) else {
            openFolder(for: record)
            return
        }
        let item = record.asFileItem
        MediaIndexStore.shared.recordRecent(server: server, shareName: record.shareName, item: item)
        switch item.category {
        case .image:
            let sameShareImages = filteredItems
                .filter { $0.serverId == record.serverId && $0.shareName == record.shareName }
                .map(\.asFileItem)
            let idx = sameShareImages.firstIndex(where: { $0.path == item.path }) ?? 0
            session.openGallery(server: server, shareName: record.shareName, images: sameShareImages, initialIndex: idx)
        case .video:
            session.openVideo(server: server, shareName: record.shareName, item: item)
        case .audio:
            let sameShareTracks = filteredItems
                .filter { $0.serverId == record.serverId && $0.shareName == record.shareName }
                .map(\.asFileItem)
            session.openAudio(server: server, shareName: record.shareName, track: item, playlist: sameShareTracks)
        default:
            session.openDocumentOrArchive(server: server, shareName: record.shareName, item: item)
        }
    }

    private func openFolder(for record: IndexedFileRecord) {
        let parent = SmbPathUtils.parent(of: record.path)
        session.openLocation(serverId: record.serverId, shareName: record.shareName, path: parent)
    }
}
