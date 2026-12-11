import Foundation
import AMSMB2
import QingzhouCore

public enum SmbClientError: LocalizedError, Sendable {
    case invalidServerURL(String)
    case managerInitFailed
    case emptyShareName
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .invalidServerURL(let host):
            return "无效的服务器地址：\(host)"
        case .managerInitFailed:
            return "无法初始化 SMB2 客户端连接"
        case .emptyShareName:
            return "请先选择共享目录"
        case .cancelled:
            return "操作已取消"
        }
    }
}

/// Thread-safe SMB2 / SMB3 client backed by `AMSMB2` (`libsmb2`) with per-(server, share) session pooling
/// so concurrent thumbnail fetches and HTTP range streaming do not exhaust Windows/NAS SMB session limits.
public final class SmbClientService: @unchecked Sendable {
    public static let shared = SmbClientService()

    private let poolLock = NSLock()
    private var sharePool: [String: SMB2Manager] = [:]

    public init() {}

    public func makeManager(for server: SmbServer) throws -> SMB2Manager {
        let trimmedHost = server.host.trimmingCharacters(in: .whitespacesAndNewlines)
        var components = URLComponents()
        components.scheme = "smb"
        components.host = trimmedHost
        if server.port != 445 {
            components.port = server.port
        }
        guard let url = components.url else {
            throw SmbClientError.invalidServerURL(trimmedHost)
        }
        let credential: URLCredential?
        if server.isGuest || server.username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            credential = URLCredential(user: "guest", password: "", persistence: .forSession)
        } else {
            credential = URLCredential(
                user: server.username,
                password: server.password,
                persistence: .forSession
            )
        }
        guard let manager = SMB2Manager(url: url, domain: server.domain, credential: credential) else {
            throw SmbClientError.managerInitFailed
        }
        return manager
    }

    private func pooledManager(for server: SmbServer, shareName: String) async throws -> SMB2Manager {
        guard !shareName.isEmpty else { throw SmbClientError.emptyShareName }
        let key = "\(server.id)|\(server.host)|\(server.port)|\(server.username)|\(shareName)"

        poolLock.lock()
        if let existing = sharePool[key] {
            poolLock.unlock()
            return existing
        }
        poolLock.unlock()

        let manager = try makeManager(for: server)
        try await manager.connectShare(name: shareName)

        poolLock.lock()
        sharePool[key] = manager
        poolLock.unlock()
        return manager
    }

    public func invalidatePool(for serverId: String? = nil) {
        poolLock.lock()
        if let serverId {
            for key in sharePool.keys where key.hasPrefix("\(serverId)|") {
                sharePool.removeValue(forKey: key)
            }
        } else {
            sharePool.removeAll()
        }
        poolLock.unlock()
    }

    private func withPooledManager<T>(
        server: SmbServer,
        shareName: String,
        operation: (SMB2Manager) async throws -> T
    ) async throws -> T {
        let manager = try await pooledManager(for: server, shareName: shareName)
        do {
            return try await operation(manager)
        } catch {
            // Evict potentially stale SMB session and retry once on a fresh connection
            invalidatePool(for: server.id)
            let fresh = try await pooledManager(for: server, shareName: shareName)
            return try await operation(fresh)
        }
    }

    public static func toAMSMB2Path(_ path: String) -> String {
        SmbPathUtils.normalize(path).replacingOccurrences(of: "\\", with: "/")
    }

    public func listShares(server: SmbServer, includeHidden: Bool = false) async throws -> [SmbShareInfo] {
        let manager = try makeManager(for: server)
        await MainActor.run {
            DebugLogStore.shared.log(.info, tag: "SMB", "枚举共享目录: \(server.hostDisplay)")
        }
        let rawShares = try await manager.listShares(enumerateHidden: includeHidden)
        let shares = rawShares
            .filter { includeHidden || !$0.name.hasSuffix("$") }
            .map { SmbShareInfo(name: $0.name, comment: $0.comment) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        await MainActor.run {
            DebugLogStore.shared.log(.info, tag: "SMB", "共享目录枚举成功: \(shares.count) 个")
        }
        return shares
    }

    public func listDirectory(server: SmbServer, shareName: String, path: String) async throws -> [SmbFileItem] {
        let amsmbPath = Self.toAMSMB2Path(path)
        let entries = try await withPooledManager(server: server, shareName: shareName) { manager in
            try await manager.contentsOfDirectory(atPath: amsmbPath, recursive: false)
        }

        var items: [SmbFileItem] = []
        items.reserveCapacity(entries.count)
        for entry in entries {
            guard let name = entry[.nameKey] as? String,
                  name != ".", name != ".." else {
                continue
            }
            let resourceType = entry[.fileResourceTypeKey] as? URLFileResourceType
            let isDir = (resourceType == .directory)
            let size = (entry[.fileSizeKey] as? NSNumber)?.int64Value ?? 0
            let modDate = entry[.contentModificationDateKey] as? Date
            let modMillis = Int64((modDate?.timeIntervalSince1970 ?? 0) * 1000)
            let fullPath = SmbPathUtils.join(path, name)

            items.append(
                SmbFileItem(
                    name: name,
                    path: fullPath,
                    isDirectory: isDir,
                    size: size,
                    lastModifiedMillis: modMillis
                )
            )
        }
        return items
    }

    public func createDirectory(server: SmbServer, shareName: String, path: String) async throws {
        try await withPooledManager(server: server, shareName: shareName) { manager in
            try await manager.createDirectory(atPath: Self.toAMSMB2Path(path))
        }
        await MainActor.run {
            DebugLogStore.shared.log(.info, tag: "SMB", "新建目录: /\(shareName)/\(Self.toAMSMB2Path(path))")
        }
    }

    public func moveItem(server: SmbServer, shareName: String, fromPath: String, toPath: String) async throws {
        try await withPooledManager(server: server, shareName: shareName) { manager in
            try await manager.moveItem(atPath: Self.toAMSMB2Path(fromPath), toPath: Self.toAMSMB2Path(toPath))
        }
        await MainActor.run {
            DebugLogStore.shared.log(.info, tag: "SMB", "移动/重命名: \(fromPath) -> \(toPath)")
        }
    }

    public func copyItem(
        server: SmbServer,
        shareName: String,
        fromPath: String,
        toPath: String,
        recursive: Bool
    ) async throws {
        try await withPooledManager(server: server, shareName: shareName) { manager in
            try await manager.copyItem(
                atPath: Self.toAMSMB2Path(fromPath),
                toPath: Self.toAMSMB2Path(toPath),
                recursive: recursive,
                progress: nil
            )
        }
        await MainActor.run {
            DebugLogStore.shared.log(.info, tag: "SMB", "复制: \(fromPath) -> \(toPath)")
        }
    }

    public func removeItem(server: SmbServer, shareName: String, path: String, isDirectory: Bool) async throws {
        let target = Self.toAMSMB2Path(path)
        try await withPooledManager(server: server, shareName: shareName) { manager in
            if isDirectory {
                try await manager.removeDirectory(atPath: target, recursive: true)
            } else {
                try await manager.removeItem(atPath: target)
            }
        }
        await MainActor.run {
            DebugLogStore.shared.log(.info, tag: "SMB", "删除: /\(shareName)/\(target)")
        }
    }

    public func downloadItem(
        server: SmbServer,
        shareName: String,
        remotePath: String,
        to localURL: URL,
        onProgress: @escaping @Sendable (_ bytes: Int64, _ total: Int64) -> Bool
    ) async throws {
        // Dedicated manager for long-running user downloads so cancellation doesn't disturb pooled reads
        let manager = try makeManager(for: server)
        try await manager.connectShare(name: shareName)
        try await manager.downloadItem(
            atPath: Self.toAMSMB2Path(remotePath),
            to: localURL,
            progress: onProgress
        )
    }

    public func uploadItem(
        server: SmbServer,
        shareName: String,
        localURL: URL,
        toRemotePath remotePath: String,
        onProgress: @escaping @Sendable (_ bytes: Int64) -> Bool
    ) async throws {
        let manager = try makeManager(for: server)
        try await manager.connectShare(name: shareName)
        try await manager.uploadItem(
            at: localURL,
            toPath: Self.toAMSMB2Path(remotePath),
            progress: onProgress
        )
    }

    /// Safely overwrites an existing (or new) remote file on SMB.
    /// AMSMB2's `uploadItem`/`write` can fail with EEXIST on existing files, so we write to a sibling
    /// temp file and swap it into place (falling back to remove + write if dot-files/rename are restricted).
    public func overwriteFileData(
        server: SmbServer,
        shareName: String,
        remotePath: String,
        data: Data
    ) async throws {
        let target = Self.toAMSMB2Path(remotePath)
        let parent = SmbPathUtils.parent(of: remotePath)
        let filename = SmbPathUtils.name(of: remotePath)
        let tempName = ".qz_tmp_\(UUID().uuidString.prefix(8))_\(filename)"
        let tempTarget = Self.toAMSMB2Path(SmbPathUtils.join(parent, tempName))

        let manager = try makeManager(for: server)
        try await manager.connectShare(name: shareName)

        do {
            try await manager.write(data: data, toPath: tempTarget, progress: nil)
            try? await manager.removeItem(atPath: target)
            try await manager.moveItem(atPath: tempTarget, toPath: target)
        } catch {
            // Clean up any leftover temp file before fallback
            try? await manager.removeItem(atPath: tempTarget)
            // Fallback: direct remove + write (handles shares that forbid dot-files or rename)
            try? await manager.removeItem(atPath: target)
            try await manager.write(data: data, toPath: target, progress: nil)
        }

        await MainActor.run {
            DebugLogStore.shared.log(.info, tag: "SMB", "覆写保存成功: /\(shareName)/\(target) (\(data.count) B)")
        }
    }

    /// Reads an exact inclusive byte range from an SMB file without downloading the whole file.
    public func readRange(
        server: SmbServer,
        shareName: String,
        remotePath: String,
        range: ClosedRange<UInt64>
    ) async throws -> Data {
        try await withPooledManager(server: server, shareName: shareName) { manager in
            try await manager.contents(atPath: Self.toAMSMB2Path(remotePath), range: range)
        }
    }

    /// Reads a complete small file (e.g., subtitle, LRC lyrics, or image) up to `maxBytes`.
    public func readFileData(
        server: SmbServer,
        shareName: String,
        remotePath: String,
        maxBytes: UInt64 = 25 * 1024 * 1024
    ) async throws -> Data {
        return try await withPooledManager(server: server, shareName: shareName) { manager in
            let data = try await manager.contents(atPath: Self.toAMSMB2Path(remotePath))
            if data.count > Int(maxBytes) {
                return data.prefix(Int(maxBytes))
            }
            return data
        }
    }
}
