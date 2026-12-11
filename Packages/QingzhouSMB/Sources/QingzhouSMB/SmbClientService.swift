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

/// Async SMB2 / SMB3 client backed by `AMSMB2` (`libsmb2`).
public final class SmbClientService: Sendable {
    public static let shared = SmbClientService()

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
        guard !shareName.isEmpty else { throw SmbClientError.emptyShareName }
        let manager = try makeManager(for: server)
        try await manager.connectShare(name: shareName)
        let amsmbPath = Self.toAMSMB2Path(path)
        let entries = try await manager.contentsOfDirectory(atPath: amsmbPath, recursive: false)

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
        let manager = try makeManager(for: server)
        try await manager.connectShare(name: shareName)
        try await manager.createDirectory(atPath: Self.toAMSMB2Path(path))
        await MainActor.run {
            DebugLogStore.shared.log(.info, tag: "SMB", "新建目录: /\(shareName)/\(Self.toAMSMB2Path(path))")
        }
    }

    public func moveItem(server: SmbServer, shareName: String, fromPath: String, toPath: String) async throws {
        let manager = try makeManager(for: server)
        try await manager.connectShare(name: shareName)
        try await manager.moveItem(atPath: Self.toAMSMB2Path(fromPath), toPath: Self.toAMSMB2Path(toPath))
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
        let manager = try makeManager(for: server)
        try await manager.connectShare(name: shareName)
        try await manager.copyItem(
            atPath: Self.toAMSMB2Path(fromPath),
            toPath: Self.toAMSMB2Path(toPath),
            recursive: recursive,
            progress: nil
        )
        await MainActor.run {
            DebugLogStore.shared.log(.info, tag: "SMB", "复制: \(fromPath) -> \(toPath)")
        }
    }

    public func removeItem(server: SmbServer, shareName: String, path: String, isDirectory: Bool) async throws {
        let manager = try makeManager(for: server)
        try await manager.connectShare(name: shareName)
        let target = Self.toAMSMB2Path(path)
        if isDirectory {
            try await manager.removeDirectory(atPath: target, recursive: true)
        } else {
            try await manager.removeItem(atPath: target)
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

    /// Reads an exact inclusive byte range from an SMB file without downloading the whole file.
    public func readRange(
        server: SmbServer,
        shareName: String,
        remotePath: String,
        range: ClosedRange<UInt64>
    ) async throws -> Data {
        let manager = try makeManager(for: server)
        try await manager.connectShare(name: shareName)
        return try await manager.contents(atPath: Self.toAMSMB2Path(remotePath), range: range)
    }

    /// Reads a complete small file (e.g., subtitle, LRC lyrics, or image) up to `maxBytes`.
    public func readFileData(
        server: SmbServer,
        shareName: String,
        remotePath: String,
        maxBytes: UInt64 = 25 * 1024 * 1024
    ) async throws -> Data {
        let manager = try makeManager(for: server)
        try await manager.connectShare(name: shareName)
        let end = maxBytes > 0 ? maxBytes - 1 : 0
        return try await manager.contents(atPath: Self.toAMSMB2Path(remotePath), range: UInt64(0)...end)
    }
}
