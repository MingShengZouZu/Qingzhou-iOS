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
    /// Fast parallel background index + image/video thumbnail prewarmer across ALL saved SMB servers.
    /// Every server gets its own fair quota so no single large NAS can starve other added devices.
    public func prewarmAllServers(_ servers: [SmbServer]) {
        guard !servers.isEmpty, !isPrewarming else { return }
        prewarmTask?.cancel()
        isPrewarming = true
        prewarmStatus = "正在并行预热 \(servers.count) 台设备的索引..."
        DebugLogStore.shared.log(.info, tag: "Index", "开始多设备并行预热索引 (\(servers.count) 台设备)")

        let db = database
        prewarmTask = Task { [weak self] in
            let maxFilesPerServer = 800
            let maxDirsPerServer = 40
            var totalIndexed = 0
            var completedServers = 0
            var succeededServers = 0

            // Phase 1: Parallel indexing across all saved servers with per-server fair quota
            await withTaskGroup(of: (serverName: String, count: Int, ok: Bool).self) { group in
                for server in servers {
                    group.addTask {
                        if Task.isCancelled { return (server.name, 0, false) }
                        var serverIndexed = 0
                        do {
                            let shares: [String]
                            let cleanShare = server.shareName.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !cleanShare.isEmpty {
                                shares = [cleanShare]
                            } else {
                                let list = try await SmbClientService.shared.listShares(server: server)
                                shares = list.map(\.name)
                            }

                            var visitedDirs = 0
                            for share in shares {
                                if Task.isCancelled || serverIndexed >= maxFilesPerServer || visitedDirs >= maxDirsPerServer { break }
                                var queue: [(path: String, depth: Int)] = [("", 0)]

                                while !queue.isEmpty && visitedDirs < maxDirsPerServer && serverIndexed < maxFilesPerServer {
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
                                        serverIndexed += batch.count
                                    }
                                }
                            }
                            await MainActor.run {
                                DebugLogStore.shared.log(.info, tag: "Index", "设备 \(server.name) 索引完成: \(serverIndexed) 项")
                            }
                            return (server.name, serverIndexed, true)
                        } catch {
                            await MainActor.run {
                                DebugLogStore.shared.log(.warn, tag: "Index", "跳过离线设备 \(server.name): \(error.localizedDescription)")
                            }
                            return (server.name, serverIndexed, false)
                        }
                    }
                }

                for await res in group {
                    completedServers += 1
                    totalIndexed += res.count
                    if res.ok { succeededServers += 1 }
                    await MainActor.run {
                        self?.reloadFromDisk()
                        self?.prewarmStatus = "正在并行预热设备索引 (\(completedServers)/\(servers.count) 台 · 已扫 \(totalIndexed) 项)..."
                    }
                }
            }

            await MainActor.run {
                self?.reloadFromDisk()
            }

            // Phase 2: Fair multi-device thumbnail prewarm for BOTH images and videos
            let enableThumbs = UserDefaults.standard.object(forKey: "qz_enable_thumbnails") as? Bool ?? true
            if enableThumbs && !Task.isCancelled {
                let allImages = await MainActor.run { self?.items(for: .image) ?? [] }
                let allVideos = await MainActor.run { self?.items(for: .video) ?? [] }

                // Collect per-server quotas and round-robin interleave so every device gets fast thumbnails
                var buckets: [[(server: SmbServer, shareName: String, item: SmbFileItem)]] = []
                for server in servers {
                    let srvImages = allImages
                        .filter { $0.serverId == server.id }
                        .prefix(35)
                        .map { (server, $0.shareName, $0.asFileItem) }
                    let srvVideos = allVideos
                        .filter { $0.serverId == server.id }
                        .prefix(20)
                        .map { (server, $0.shareName, $0.asFileItem) }
                    let combined = Array(srvImages) + Array(srvVideos)
                    if !combined.isEmpty {
                        buckets.append(combined)
                    }
                }

                var thumbTargets: [(server: SmbServer, shareName: String, item: SmbFileItem)] = []
                let maxBucketLen = buckets.map(\.count).max() ?? 0
                for idx in 0..<maxBucketLen {
                    for bucket in buckets where idx < bucket.count {
                        thumbTargets.append(bucket[idx])
                    }
                }

                if !thumbTargets.isEmpty {
                    await MainActor.run {
                        self?.prewarmStatus = "正在预热图片与视频缩略图 (0/\(thumbTargets.count))..."
                    }
                    await ThumbnailCache.shared.prewarmThumbnails(targets: thumbTargets) { done, total in
                        Task { @MainActor in
                            self?.prewarmStatus = "正在预热图片与视频缩略图 (\(done)/\(total))..."
                        }
                    }
                }
            }

            await MainActor.run {
                self?.isPrewarming = false
                if totalIndexed > 0 {
                    self?.prewarmStatus = "全设备预热完成（\(succeededServers)/\(servers.count) 台在线 · 更新 \(totalIndexed) 项）"
                } else {
                    self?.prewarmStatus = "全设备索引与缩略图已最新（\(succeededServers)/\(servers.count) 台在线）"
                }
                self?.reloadFromDisk()
                DebugLogStore.shared.log(.info, tag: "Index", "多设备并行预热完成: \(succeededServers)/\(servers.count) 台在线, \(totalIndexed) 项")
            }
        }
    }
    #endif
}
