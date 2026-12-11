import Foundation
import Observation
import QingzhouCore
#if os(iOS)
import QingzhouSMB
#endif

@MainActor
@Observable
public final class MediaIndexStore {
    public static let shared = MediaIndexStore()

    public private(set) var recentFiles: [IndexedFileRecord] = []
    public private(set) var indexedFiles: [IndexedFileRecord] = []
    public private(set) var isPrewarming: Bool = false
    public private(set) var prewarmStatus: String = ""

    private let database: MediaIndexDatabase
    private var prewarmTask: Task<Void, Never>?

    public init(databaseURL: URL? = nil) {
        let url: URL
        if let databaseURL {
            url = databaseURL
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            url = support.appendingPathComponent("Qingzhou/media_index.sqlite")
        }
        self.database = MediaIndexDatabase(databaseURL: url)
        reloadFromDisk()
    }

    public func reloadFromDisk() {
        recentFiles = database.loadRecent(limit: 30)
        indexedFiles = database.loadIndexed(limit: 5000)
    }

    public func recordRecent(server: SmbServer, shareName: String, item: SmbFileItem) {
        guard !item.isDirectory else { return }
        let record = IndexedFileRecord(
            serverId: server.id,
            serverName: server.name,
            shareName: shareName,
            path: item.path,
            name: item.name,
            size: item.size,
            lastModifiedMillis: item.lastModifiedMillis
        )
        database.upsertRecent(record)
        database.upsertIndexedBatch([record])
        reloadFromDisk()
    }

    public func indexDirectoryItems(server: SmbServer, shareName: String, items: [SmbFileItem]) {
        let records = items
            .filter { !$0.isDirectory && !$0.name.hasPrefix(".") }
            .map { item in
                IndexedFileRecord(
                    serverId: server.id,
                    serverName: server.name,
                    shareName: shareName,
                    path: item.path,
                    name: item.name,
                    size: item.size,
                    lastModifiedMillis: item.lastModifiedMillis
                )
            }
        guard !records.isEmpty else { return }
        let db = database
        Task.detached(priority: .utility) {
            db.upsertIndexedBatch(records)
            await MainActor.run {
                MediaIndexStore.shared.reloadFromDisk()
            }
        }
    }

    public func search(query: String) -> [IndexedFileRecord] {
        database.search(query: query, limit: 120)
    }

    public func items(for type: QuickMediaType) -> [IndexedFileRecord] {
        indexedFiles.filter { type.matches($0.category) }
    }

    public func count(for type: QuickMediaType) -> Int {
        indexedFiles.reduce(0) { acc, item in
            acc + (type.matches(item.category) ? 1 : 0)
        }
    }

    public var photoMemories: [IndexedFileRecord] {
        Array(items(for: .image).prefix(12))
    }

    public func clearAllIndex() {
        prewarmTask?.cancel()
        isPrewarming = false
        prewarmStatus = ""
        database.deleteAll()
        reloadFromDisk()
        DebugLogStore.shared.log(.info, tag: "Index", "已清空全部本地 FTS5 索引与最近访问记录")
    }

    public func removeServerData(serverId: String) {
        database.deleteAllForServer(serverId: serverId)
        reloadFromDisk()
    }

    #if os(iOS)
    /// Bounded background index prewarmer across all saved SMB servers (max depth 3, max 1500 files per run).
    public func prewarmAllServers(_ servers: [SmbServer]) {
        guard !servers.isEmpty, !isPrewarming else { return }
        prewarmTask?.cancel()
        isPrewarming = true
        prewarmStatus = "正在预热局域网 FTS5 索引..."
        DebugLogStore.shared.log(.info, tag: "Index", "开始后台预热索引 (\(servers.count) 台设备)")

        let db = database
        prewarmTask = Task { [weak self] in
            var totalIndexed = 0
            let maxFilesTotal = 1500

            for server in servers {
                if Task.isCancelled || totalIndexed >= maxFilesTotal { break }
                await MainActor.run {
                    self?.prewarmStatus = "正在索引 \(server.name)..."
                }
                do {
                    let shares: [String]
                    let cleanShare = server.shareName.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !cleanShare.isEmpty {
                        shares = [cleanShare]
                    } else {
                        let list = try await SmbClientService.shared.listShares(server: server)
                        shares = list.map(\.name)
                    }

                    for share in shares {
                        if Task.isCancelled || totalIndexed >= maxFilesTotal { break }
                        var queue: [(path: String, depth: Int)] = [("", 0)]
                        var visitedDirs = 0

                        while !queue.isEmpty && visitedDirs < 40 && totalIndexed < maxFilesTotal {
                            if Task.isCancelled { break }
                            let current = queue.removeFirst()
                            visitedDirs += 1

                            guard let entries = try? await SmbClientService.shared.listDirectory(
                                server: server,
                                shareName: share,
                                path: current.path
                            ) else { continue }

                            var batch: [IndexedFileRecord] = []
                            for entry in entries where !entry.name.hasPrefix(".") {
                                if entry.isDirectory {
                                    if current.depth < 2 {
                                        queue.append((entry.path, current.depth + 1))
                                    }
                                } else {
                                    batch.append(
                                        IndexedFileRecord(
                                            serverId: server.id,
                                            serverName: server.name,
                                            shareName: share,
                                            path: entry.path,
                                            name: entry.name,
                                            size: entry.size,
                                            lastModifiedMillis: entry.lastModifiedMillis
                                        )
                                    )
                                }
                            }
                            if !batch.isEmpty {
                                db.upsertIndexedBatch(batch)
                                totalIndexed += batch.count
                            }
                        }
                    }
                } catch {
                    await MainActor.run {
                        DebugLogStore.shared.log(.warn, tag: "Index", "跳过离线设备 \(server.name): \(error.localizedDescription)")
                    }
                }
            }

            await MainActor.run {
                self?.reloadFromDisk()
            }

            // Phase 2 of prewarm: pre-generate disk thumbnails for up to 60 recent images
            let enableThumbs = UserDefaults.standard.object(forKey: "qz_enable_thumbnails") as? Bool ?? true
            if enableThumbs && !Task.isCancelled {
                let serverMap = Dictionary(uniqueKeysWithValues: servers.map { ($0.id, $0) })
                let recentImages = await MainActor.run {
                    Array((self?.items(for: .image) ?? []).prefix(60))
                }
                let thumbTargets: [(server: SmbServer, shareName: String, item: SmbFileItem)] = recentImages.compactMap { rec in
                    guard let srv = serverMap[rec.serverId] else { return nil }
                    return (srv, rec.shareName, rec.asFileItem)
                }
                if !thumbTargets.isEmpty {
                    await MainActor.run {
                        self?.prewarmStatus = "正在预热图片缩略图 (0/\(thumbTargets.count))..."
                    }
                    await ThumbnailCache.shared.prewarmThumbnails(targets: thumbTargets) { done, total in
                        Task { @MainActor in
                            self?.prewarmStatus = "正在预热图片缩略图 (\(done)/\(total))..."
                        }
                    }
                }
            }

            await MainActor.run {
                self?.isPrewarming = false
                self?.prewarmStatus = totalIndexed > 0 ? "索引与缩略图预热完成（更新 \(totalIndexed) 条）" : "索引与缩略图已最新"
                self?.reloadFromDisk()
                DebugLogStore.shared.log(.info, tag: "Index", "后台预热完成（索引 \(totalIndexed) 条 + 缩略图预热）")
            }
        }
    }
    #endif
}
