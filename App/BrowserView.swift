import SwiftUI
import UniformTypeIdentifiers
import QingzhouCore
import QingzhouDesignSystem
import QingzhouSMB
import QingzhouIndex

struct BrowserView: View {
    let server: SmbServer
    let shareName: String
    @Bindable var session: AppSessionState

    @AppStorage("qz_show_hidden_files") private var showHiddenFiles: Bool = false
    @AppStorage("qz_browser_view_mode") private var viewModeRaw: String = BrowserViewMode.list.rawValue
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var sizeClass

    @State private var currentPath: String
    @State private var rawItems: [SmbFileItem] = []

    init(server: SmbServer, shareName: String, initialPath: String = "", session: AppSessionState) {
        self.server = server
        self.shareName = shareName
        self.session = session
        _currentPath = State(initialValue: SmbPathUtils.normalize(initialPath))
    }
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var searchQuery = ""
    @State private var sortConfig = SortConfig()

    @State private var showNewFolderAlert = false
    @State private var newFolderName = ""
    @State private var renamingItem: SmbFileItem?
    @State private var renameDraft = ""
    @State private var deletingItem: SmbFileItem?
    @State private var showFileImporter = false
    @State private var actionNotice: String?

    private var viewMode: BrowserViewMode {
        BrowserViewMode(rawValue: viewModeRaw) ?? .list
    }

    private var displayedItems: [SmbFileItem] {
        FileListSorter.filterAndSort(
            items: rawItems,
            query: searchQuery,
            sort: sortConfig,
            showHidden: showHiddenFiles
        )
    }

    var body: some View {
        let palette = QingzhouPalette.current(for: colorScheme)
        let breadcrumbs = SmbPathUtils.breadcrumbs(for: currentPath, rootLabel: shareName)

        VStack(spacing: 0) {
            // Top bar
            HStack(spacing: 10) {
                Button {
                    if currentPath.isEmpty {
                        session.navigateBackFromBrowser()
                    } else {
                        currentPath = SmbPathUtils.parent(of: currentPath)
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 36, height: 36)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 2) {
                    Text(currentPath.isEmpty ? shareName : (breadcrumbs.last?.label ?? shareName))
                        .font(.headline)
                        .foregroundStyle(palette.onBackground)
                        .lineLimit(1)
                    Text("\(server.name) · \(displayedItems.count) 项")
                        .font(.caption2)
                        .foregroundStyle(palette.onSurfaceVariant)
                }

                Spacer()

                // Favorite current directory toggle
                let isFav = FavoritesRepository.shared.isFavorite(
                    serverId: server.id,
                    shareName: shareName,
                    path: currentPath
                )
                Button {
                    FavoritesRepository.shared.toggle(server: server, shareName: shareName, path: currentPath)
                } label: {
                    Image(systemName: isFav ? "star.fill" : "star")
                        .foregroundStyle(isFav ? QingzhouCategoryAccent.folder : palette.onBackground)
                        .frame(width: 34, height: 34)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(.plain)

                TransferCapsuleButton {
                    session.showTransfersSheet = true
                }

                // View mode toggle
                Button {
                    viewModeRaw = (viewMode == .list ? BrowserViewMode.grid : BrowserViewMode.list).rawValue
                } label: {
                    Image(systemName: viewMode == .list ? "square.grid.2x2" : "list.bullet")
                        .frame(width: 34, height: 34)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(.plain)

                // Sort menu
                Menu {
                    ForEach(SortField.allCases, id: \.self) { field in
                        Button {
                            if sortConfig.field == field {
                                sortConfig.direction = sortConfig.direction == .ascending ? .descending : .ascending
                            } else {
                                sortConfig.field = field
                                sortConfig.direction = .ascending
                            }
                        } label: {
                            HStack {
                                Text(field.rawValue)
                                if sortConfig.field == field {
                                    Image(systemName: sortConfig.direction == .ascending ? "arrow.up" : "arrow.down")
                                }
                            }
                        }
                    }
                    Divider()
                    Toggle("文件夹优先", isOn: $sortConfig.foldersFirst)
                } label: {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                        .frame(width: 34, height: 34)
                        .background(.ultraThinMaterial, in: Circle())
                }

                // More actions
                Menu {
                    Button {
                        newFolderName = ""
                        showNewFolderAlert = true
                    } label: {
                        Label("新建文件夹", systemImage: "folder.badge.plus")
                    }
                    Button {
                        showFileImporter = true
                    } label: {
                        Label("上传本地文件", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        Task { await loadDirectory() }
                    } label: {
                        Label("刷新当前目录", systemImage: "arrow.clockwise")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .frame(width: 34, height: 34)
                        .background(.ultraThinMaterial, in: Circle())
                }
            }
            .padding(.horizontal, sizeClass == .regular ? 28 : 16)
            .padding(.vertical, 10)

            // Breadcrumbs
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(breadcrumbs.enumerated()), id: \.element.id) { index, crumb in
                        if index > 0 {
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(palette.onSurfaceVariant)
                        }
                        Button {
                            currentPath = crumb.path
                        } label: {
                            Text(crumb.label)
                                .font(.caption.weight(index == breadcrumbs.count - 1 ? .semibold : .regular))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    index == breadcrumbs.count - 1
                                        ? palette.primaryContainer.opacity(0.8)
                                        : palette.surfaceLowest.opacity(0.65),
                                    in: Capsule()
                                )
                                .foregroundStyle(index == breadcrumbs.count - 1 ? palette.primary : palette.onSurfaceVariant)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, sizeClass == .regular ? 28 : 16)
                .padding(.bottom, 8)
            }

            // Search bar
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(palette.onSurfaceVariant)
                TextField("在当前目录筛选...", text: $searchQuery)
                    .textFieldStyle(.plain)
                if !searchQuery.isEmpty {
                    Button { searchQuery = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(palette.onSurfaceVariant)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(palette.surfaceLowest.opacity(0.82), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.horizontal, sizeClass == .regular ? 28 : 16)
            .padding(.bottom, 8)

            // Clipboard banner (for Copy/Move)
            if let clip = session.clipboard, clip.server.id == server.id, clip.shareName == shareName {
                HStack(spacing: 10) {
                    Image(systemName: clip.mode == .copy ? "doc.on.doc.fill" : "arrow.right.doc.on.clipboard")
                        .foregroundStyle(palette.primary)
                    Text("待\(clip.mode.rawValue)：\(clip.items.first?.name ?? "")\(clip.items.count > 1 ? " 等 \(clip.items.count) 项" : "")")
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                    Spacer()
                    Button("粘贴到此处") {
                        Task { await pasteClipboard(clip) }
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    Button("取消") {
                        session.clipboard = nil
                    }
                    .font(.caption)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(palette.primaryContainer.opacity(0.55), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.horizontal, sizeClass == .regular ? 28 : 16)
                .padding(.bottom, 8)
            }

            if let actionNotice {
                Text(actionNotice)
                    .font(.caption)
                    .foregroundStyle(palette.tertiary)
                    .padding(.bottom, 6)
            }

            // Content list / grid
            if isLoading {
                Spacer()
                ProgressView("正在读取目录...")
                Spacer()
            } else if let errorMessage {
                Spacer()
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.largeTitle)
                        .foregroundStyle(.orange)
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(palette.onSurfaceVariant)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                    Button("重试") {
                        Task { await loadDirectory() }
                    }
                    .buttonStyle(.borderedProminent)
                }
                Spacer()
            } else if displayedItems.isEmpty {
                Spacer()
                ContentUnavailableView(
                    searchQuery.isEmpty ? "空目录" : "无匹配项",
                    systemImage: "folder",
                    description: Text(searchQuery.isEmpty ? "你可以点击右上角新建文件夹或上传文件。" : "尝试更换搜索关键词。")
                )
                Spacer()
            } else {
                ScrollView {
                    if viewMode == .list {
                        LazyVStack(spacing: 8) {
                            ForEach(displayedItems) { item in
                                fileRow(item, palette: palette)
                            }
                        }
                        .padding(.horizontal, sizeClass == .regular ? 28 : 16)
                        .padding(.vertical, 6)
                    } else {
                        let gridCols = Array(
                            repeating: GridItem(.flexible(), spacing: 12),
                            count: sizeClass == .regular ? 5 : 3
                        )
                        LazyVGrid(columns: gridCols, spacing: 12) {
                            ForEach(displayedItems) { item in
                                fileGridCell(item, palette: palette)
                            }
                        }
                        .padding(.horizontal, sizeClass == .regular ? 28 : 16)
                        .padding(.vertical, 6)
                    }
                }
                .refreshable {
                    await loadDirectory()
                }
            }
        }
        .task(id: currentPath) {
            await loadDirectory()
        }
        .alert("新建文件夹", isPresented: $showNewFolderAlert) {
            TextField("文件夹名称", text: $newFolderName)
            Button("取消", role: .cancel) {}
            Button("创建") {
                Task { await createFolder() }
            }
        }
        .alert("重命名", isPresented: Binding(
            get: { renamingItem != nil },
            set: { if !$0 { renamingItem = nil } }
        )) {
            TextField("新名称", text: $renameDraft)
            Button("取消", role: .cancel) { renamingItem = nil }
            Button("确定") {
                if let target = renamingItem {
                    Task { await rename(item: target, to: renameDraft) }
                }
            }
        }
        .confirmationDialog(
            "确认删除「\(deletingItem?.name ?? "")」？",
            isPresented: Binding(
                get: { deletingItem != nil },
                set: { if !$0 { deletingItem = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("永久删除", role: .destructive) {
                if let target = deletingItem {
                    Task { await delete(item: target) }
                }
            }
            Button("取消", role: .cancel) { deletingItem = nil }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: true
        ) { result in
            if case let .success(urls) = result {
                for url in urls {
                    TransferManager.shared.enqueueUpload(
                        server: server,
                        shareName: shareName,
                        remoteDir: currentPath,
                        localURL: url
                    )
                }
                flashNotice("已加入上传队列（\(urls.count) 个文件）")
            }
        }
    }

    @ViewBuilder
    private func fileRow(_ item: SmbFileItem, palette: QingzhouPalette) -> some View {
        let accent = QingzhouCategoryAccent.color(for: item.category)
        Button {
            handleTap(item)
        } label: {
            HStack(spacing: 12) {
                SmbThumbnailView(
                    server: server,
                    shareName: shareName,
                    item: item,
                    size: 40,
                    cornerRadius: 10
                )

                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(palette.onBackground)
                        .lineLimit(1)
                    Text(item.isDirectory ? "文件夹" : SmbPathUtils.formatSize(item.size))
                        .font(.caption2)
                        .foregroundStyle(palette.onSurfaceVariant)
                }
                Spacer()
                if item.isDirectory {
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(palette.onSurfaceVariant)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(palette.surfaceLowest.opacity(0.84), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .contextMenu { itemContextMenu(item) }
    }

    @ViewBuilder
    private func fileGridCell(_ item: SmbFileItem, palette: QingzhouPalette) -> some View {
        let accent = QingzhouCategoryAccent.color(for: item.category)
        Button {
            handleTap(item)
        } label: {
            VStack(spacing: 8) {
                SmbThumbnailView(
                    server: server,
                    shareName: shareName,
                    item: item,
                    size: 56,
                    cornerRadius: 14
                )

                Text(item.name)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(palette.onBackground)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)

                Text(item.isDirectory ? "文件夹" : SmbPathUtils.formatSize(item.size))
                    .font(.caption2)
                    .foregroundStyle(palette.onSurfaceVariant)
            }
            .frame(maxWidth: .infinity, minHeight: 120)
            .padding(10)
            .background(palette.surfaceLowest.opacity(0.84), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .contextMenu { itemContextMenu(item) }
    }

    @ViewBuilder
    private func itemContextMenu(_ item: SmbFileItem) -> some View {
        if !item.isDirectory {
            Button {
                session.officeViewer = FileViewerPayload(server: server, shareName: shareName, item: item)
            } label: {
                Label("用其他应用打开 / 预览", systemImage: "square.and.arrow.up")
            }
            Button {
                TransferManager.shared.enqueueDownload(server: server, shareName: shareName, item: item)
                flashNotice("开始下载：\(item.name)")
            } label: {
                Label("下载到我的 iPad", systemImage: "arrow.down.circle")
            }
        }
        Button {
            session.clipboard = FileClipboard(mode: .copy, server: server, shareName: shareName, items: [item])
        } label: {
            Label("复制", systemImage: "doc.on.doc")
        }
        Button {
            session.clipboard = FileClipboard(mode: .move, server: server, shareName: shareName, items: [item])
        } label: {
            Label("移动", systemImage: "arrow.right.doc.on.clipboard")
        }
        Button {
            renameDraft = item.name
            renamingItem = item
        } label: {
            Label("重命名", systemImage: "pencil")
        }
        Divider()
        Button(role: .destructive) {
            deletingItem = item
        } label: {
            Label("删除", systemImage: "trash")
        }
    }

    private func handleTap(_ item: SmbFileItem) {
        if item.isDirectory {
            currentPath = item.path
            searchQuery = ""
            return
        }
        MediaIndexStore.shared.recordRecent(server: server, shareName: shareName, item: item)

        switch item.category {
        case .image:
            let images = displayedItems.filter { $0.category == .image }
            let idx = images.firstIndex(where: { $0.path == item.path }) ?? 0
            session.openGallery(server: server, shareName: shareName, images: images, initialIndex: idx)
        case .video:
            let subtitles = rawItems.filter(\.isSubtitle)
            session.openVideo(server: server, shareName: shareName, item: item, subtitles: subtitles)
        case .audio:
            let playlist = displayedItems.filter { $0.category == .audio }
            let lyrics = rawItems.filter(\.isLyrics)
            session.openAudio(server: server, shareName: shareName, track: item, playlist: playlist, lyrics: lyrics)
        default:
            session.openDocumentOrArchive(server: server, shareName: shareName, item: item)
        }
    }

    private func iconName(for item: SmbFileItem) -> String {
        switch item.category {
        case .folder: return "folder.fill"
        case .image: return "photo.fill"
        case .video: return "film.fill"
        case .audio: return "music.note"
        case .document: return "doc.text.fill"
        case .archive: return "archivebox.fill"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .apk: return "shippingbox.fill"
        case .other: return "doc.fill"
        }
    }

    private func loadDirectory() async {
        isLoading = true
        errorMessage = nil
        do {
            rawItems = try await SmbClientService.shared.listDirectory(
                server: server,
                shareName: shareName,
                path: currentPath
            )
            MediaIndexStore.shared.indexDirectoryItems(
                server: server,
                shareName: shareName,
                items: rawItems
            )
        } catch {
            errorMessage = error.localizedDescription
            DebugLogStore.shared.log(.error, tag: "Browser", "列举目录失败: \(error.localizedDescription)")
        }
        isLoading = false
    }

    private func createFolder() async {
        if let invalid = SmbPathUtils.validateEntryName(newFolderName) {
            flashNotice(invalid)
            return
        }
        let target = SmbPathUtils.join(currentPath, newFolderName)
        do {
            try await SmbClientService.shared.createDirectory(server: server, shareName: shareName, path: target)
            await loadDirectory()
        } catch {
            flashNotice("创建失败：\(error.localizedDescription)")
        }
    }

    private func rename(item: SmbFileItem, to newName: String) async {
        if let invalid = SmbPathUtils.validateEntryName(newName) {
            flashNotice(invalid)
            return
        }
        let parent = SmbPathUtils.parent(of: item.path)
        let dest = SmbPathUtils.join(parent, newName)
        do {
            try await SmbClientService.shared.moveItem(server: server, shareName: shareName, fromPath: item.path, toPath: dest)
            renamingItem = nil
            await loadDirectory()
        } catch {
            flashNotice("重命名失败：\(error.localizedDescription)")
        }
    }

    private func delete(item: SmbFileItem) async {
        do {
            try await SmbClientService.shared.removeItem(server: server, shareName: shareName, path: item.path, isDirectory: item.isDirectory)
            deletingItem = nil
            await loadDirectory()
        } catch {
            flashNotice("删除失败：\(error.localizedDescription)")
        }
    }

    private func pasteClipboard(_ clip: FileClipboard) async {
        for item in clip.items {
            let dest = SmbPathUtils.join(currentPath, item.name)
            do {
                if clip.mode == .copy {
                    try await SmbClientService.shared.copyItem(
                        server: server,
                        shareName: shareName,
                        fromPath: item.path,
                        toPath: dest,
                        recursive: item.isDirectory
                    )
                } else {
                    try await SmbClientService.shared.moveItem(
                        server: server,
                        shareName: shareName,
                        fromPath: item.path,
                        toPath: dest
                    )
                }
            } catch {
                flashNotice("\(clip.mode.rawValue)失败：\(error.localizedDescription)")
                return
            }
        }
        session.clipboard = nil
        flashNotice("\(clip.mode.rawValue)完成")
        await loadDirectory()
    }

    private func flashNotice(_ text: String) {
        actionNotice = text
        Task {
            try? await Task.sleep(for: .seconds(3))
            if actionNotice == text { actionNotice = nil }
        }
    }
}
