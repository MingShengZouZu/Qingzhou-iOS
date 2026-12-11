import SwiftUI
import QingzhouCore
import QingzhouDesignSystem
import QingzhouSMB
import QingzhouArchive

struct ZipViewerView: View {
    let server: SmbServer
    let shareName: String
    let item: SmbFileItem
    let onClose: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var allEntries: [ZipRemoteEntry] = []
    @State private var currentFolderPrefix: String = ""
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var extractingPath: String?
    @State private var noticeText: String?

    private struct DisplayNode: Identifiable {
        let id: String
        let name: String
        let isFolder: Bool
        let folderPrefix: String?
        let entry: ZipRemoteEntry?
    }

    private var visibleNodes: [DisplayNode] {
        var folders = Set<String>()
        var files: [ZipRemoteEntry] = []

        for entry in allEntries {
            let p = entry.path
            if !currentFolderPrefix.isEmpty {
                guard p.hasPrefix(currentFolderPrefix + "/") else { continue }
                let rest = String(p.dropFirst(currentFolderPrefix.count + 1))
                if let slashIdx = rest.firstIndex(of: "/") {
                    folders.insert(String(rest[..<slashIdx]))
                } else if entry.isDirectory {
                    folders.insert(rest)
                } else {
                    files.append(entry)
                }
            } else {
                if let slashIdx = p.firstIndex(of: "/") {
                    folders.insert(String(p[..<slashIdx]))
                } else if entry.isDirectory {
                    folders.insert(p)
                } else {
                    files.append(entry)
                }
            }
        }

        let folderNodes = folders.sorted().map { name in
            let nextPrefix = currentFolderPrefix.isEmpty ? name : "\(currentFolderPrefix)/\(name)"
            return DisplayNode(id: "dir:\(nextPrefix)", name: name, isFolder: true, folderPrefix: nextPrefix, entry: nil)
        }
        let fileNodes = files.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }.map { entry in
            DisplayNode(id: "file:\(entry.path)", name: entry.name, isFolder: false, folderPrefix: nil, entry: entry)
        }
        return folderNodes + fileNodes
    }

    var body: some View {
        let palette = QingzhouPalette.current(for: colorScheme)

        NavigationStack {
            VStack(spacing: 0) {
                if let noticeText {
                    Text(noticeText)
                        .font(.caption)
                        .foregroundStyle(palette.tertiary)
                        .padding(.vertical, 6)
                }

                if !currentFolderPrefix.isEmpty {
                    HStack {
                        Button {
                            if let lastSlash = currentFolderPrefix.lastIndex(of: "/") {
                                currentFolderPrefix = String(currentFolderPrefix[..<lastSlash])
                            } else {
                                currentFolderPrefix = ""
                            }
                        } label: {
                            Label("返回上一级 (\(currentFolderPrefix))", systemImage: "arrow.uturn.backward")
                                .font(.caption.weight(.medium))
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }

                if isLoading {
                    Spacer()
                    ProgressView("正在远程读取 ZIP 中央目录（免下载整包）...")
                    Spacer()
                } else if let errorMessage {
                    Spacer()
                    VStack(spacing: 12) {
                        Image(systemName: "archivebox.fill")
                            .font(.largeTitle)
                            .foregroundStyle(.orange)
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(palette.onSurfaceVariant)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)
                    }
                    Spacer()
                } else {
                    List(visibleNodes) { node in
                        if node.isFolder, let prefix = node.folderPrefix {
                            Button {
                                currentFolderPrefix = prefix
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "folder.fill")
                                        .foregroundStyle(QingzhouCategoryAccent.folder)
                                    Text(node.name)
                                        .foregroundStyle(palette.onBackground)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(palette.onSurfaceVariant)
                                }
                            }
                        } else if let entry = node.entry {
                            HStack(spacing: 12) {
                                Image(systemName: entry.isEncrypted ? "lock.doc.fill" : "doc.fill")
                                    .foregroundStyle(QingzhouCategoryAccent.archive)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.name)
                                        .font(.subheadline)
                                        .foregroundStyle(palette.onBackground)
                                        .lineLimit(1)
                                    Text("\(SmbPathUtils.formatSize(Int64(entry.uncompressedSize))) · \(entry.compressionLabel)")
                                        .font(.caption2)
                                        .foregroundStyle(palette.onSurfaceVariant)
                                }

                                Spacer()

                                if extractingPath == entry.path {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Button("提取") {
                                        Task { await extractSingle(entry) }
                                    }
                                    .font(.caption.weight(.semibold))
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .disabled(entry.isEncrypted || extractingPath != nil)
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("\(item.name) (\(allEntries.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭", action: onClose)
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        TransferManager.shared.enqueueDownload(server: server, shareName: shareName, item: item)
                        flash("已加入整包下载队列")
                    } label: {
                        Image(systemName: "arrow.down.circle")
                    }
                }
            }
        }
        .task {
            await loadCentralDirectory()
        }
    }

    private func loadCentralDirectory() async {
        isLoading = true
        errorMessage = nil
        do {
            let entries = try await ZipRemoteReader.listEntries(fileSize: UInt64(max(item.size, 0))) { range in
                try await SmbClientService.shared.readRange(
                    server: server,
                    shareName: shareName,
                    remotePath: item.path,
                    range: range
                )
            }
            allEntries = entries
            DebugLogStore.shared.log(.info, tag: "Zip", "远程秒开 ZIP: \(item.name) (\(entries.count) 条目)")
        } catch {
            errorMessage = error.localizedDescription
            DebugLogStore.shared.log(.error, tag: "Zip", "远程读取 ZIP 失败: \(error.localizedDescription)")
        }
        isLoading = false
    }

    private func extractSingle(_ entry: ZipRemoteEntry) async {
        extractingPath = entry.path
        do {
            let data = try await ZipRemoteReader.extractEntry(entry, fileSize: UInt64(max(item.size, 0))) { range in
                try await SmbClientService.shared.readRange(
                    server: server,
                    shareName: shareName,
                    remotePath: item.path,
                    range: range
                )
            }
            let dir = try TransferManager.downloadsDirectory(for: server.name)
            let dest = dir.appendingPathComponent(entry.name)
            try data.write(to: dest, options: .atomic)
            flash("已提取「\(entry.name)」到 我的 iPad / 轻舟 / Downloads")
            DebugLogStore.shared.log(.info, tag: "Zip", "远程单文件提取成功: \(entry.name) (\(data.count) B)")
        } catch {
            flash("提取失败：\(error.localizedDescription)")
            DebugLogStore.shared.log(.error, tag: "Zip", "单文件提取失败: \(error.localizedDescription)")
        }
        extractingPath = nil
    }

    private func flash(_ msg: String) {
        noticeText = msg
        Task {
            try? await Task.sleep(for: .seconds(3))
            if noticeText == msg { noticeText = nil }
        }
    }
}
