#if os(iOS)
import Foundation
import UIKit
import ImageIO
import CryptoKit
import Observation
import QingzhouCore
import QingzhouSMB

@MainActor
@Observable
public final class ThumbnailCacheNotifier {
    public static let shared = ThumbnailCacheNotifier()
    public private(set) var revision: Int = 0

    public func bump() {
        revision += 1
    }
}

/// Memory + Disk thumbnail cache backed by pooled `SmbClientService.readFileData` and ImageIO downsampling.
public actor ThumbnailCache {
    public static let shared = ThumbnailCache()

    private let memoryCache = NSCache<NSString, UIImage>()
    private var inFlight: [String: Task<UIImage?, Never>] = [:]
    private let diskDirectory: URL
    private let maxThumbnailFileBytes: Int64 = 15 * 1024 * 1024

    public init() {
        memoryCache.countLimit = 250
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let dir = caches.appendingPathComponent("QingzhouThumbnails", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.diskDirectory = dir
    }

    public func cachedThumbnailOnly(for serverId: String, shareName: String, item: SmbFileItem) -> UIImage? {
        let key = cacheKey(serverId: serverId, shareName: shareName, path: item.path, modified: item.lastModifiedMillis)
        if let cached = memoryCache.object(forKey: key as NSString) {
            return cached
        }
        let diskURL = diskDirectory.appendingPathComponent("\(key).jpg")
        if let diskData = try? Data(contentsOf: diskURL), let img = UIImage(data: diskData) {
            memoryCache.setObject(img, forKey: key as NSString)
            return img
        }
        return nil
    }

    public func hasCachedThumbnail(for serverId: String, shareName: String, item: SmbFileItem) -> Bool {
        let key = cacheKey(serverId: serverId, shareName: shareName, path: item.path, modified: item.lastModifiedMillis)
        if memoryCache.object(forKey: key as NSString) != nil { return true }
        let diskURL = diskDirectory.appendingPathComponent("\(key).jpg")
        return FileManager.default.fileExists(atPath: diskURL.path)
    }

    public func thumbnail(for server: SmbServer, shareName: String, item: SmbFileItem) async -> UIImage? {
        guard item.category == .image, item.size > 0, item.size <= maxThumbnailFileBytes else {
            return nil
        }

        let key = cacheKey(serverId: server.id, shareName: shareName, path: item.path, modified: item.lastModifiedMillis)
        if let cached = memoryCache.object(forKey: key as NSString) {
            return cached
        }

        let diskURL = diskDirectory.appendingPathComponent("\(key).jpg")
        if let diskData = try? Data(contentsOf: diskURL), let img = UIImage(data: diskData) {
            memoryCache.setObject(img, forKey: key as NSString)
            return img
        }

        if let existing = inFlight[key] {
            return await existing.value
        }

        let task = Task<UIImage?, Never>(priority: .utility) {
            do {
                let data = try await SmbClientService.shared.readFileData(
                    server: server,
                    shareName: shareName,
                    remotePath: item.path,
                    maxBytes: UInt64(max(item.size, 1))
                )
                guard let downsampled = Self.downsampleImage(data: data, maxPixelSize: 240) else {
                    return nil
                }
                if let jpeg = downsampled.jpegData(compressionQuality: 0.78) {
                    try? jpeg.write(to: diskURL, options: .atomic)
                }
                return downsampled
            } catch {
                await MainActor.run {
                    DebugLogStore.shared.log(.warn, tag: "Thumb", "缩略图拉取失败 \(item.name): \(error.localizedDescription)")
                }
                return nil
            }
        }

        inFlight[key] = task
        let result = await task.value
        inFlight.removeValue(forKey: key)
        if let result {
            memoryCache.setObject(result, forKey: key as NSString)
        }
        return result
    }

    public func prewarmThumbnails(
        targets: [(server: SmbServer, shareName: String, item: SmbFileItem)],
        onProgress: @escaping @Sendable (_ completed: Int, _ total: Int) -> Void
    ) async {
        let eligible = targets.filter {
            $0.item.category == .image &&
            $0.item.size > 0 &&
            $0.item.size <= maxThumbnailFileBytes &&
            !hasCachedThumbnail(for: $0.server.id, shareName: $0.shareName, item: $0.item)
        }
        let total = eligible.count
        guard total > 0 else { return }

        var completed = 0
        var succeeded = 0
        // Gentle concurrency of 2 over pooled SMB sessions so NAS/Windows stays fast & responsive
        let batchSize = 2
        for start in stride(from: 0, to: total, by: batchSize) {
            if Task.isCancelled { break }
            let end = min(start + batchSize, total)
            let batch = eligible[start..<end]
            await withTaskGroup(of: Bool.self) { group in
                for target in batch {
                    group.addTask {
                        let img = await self.thumbnail(for: target.server, shareName: target.shareName, item: target.item)
                        return img != nil
                    }
                }
                for await ok in group {
                    completed += 1
                    if ok { succeeded += 1 }
                    onProgress(completed, total)
                }
            }
            await MainActor.run {
                ThumbnailCacheNotifier.shared.bump()
            }
        }
        await MainActor.run {
            DebugLogStore.shared.log(.info, tag: "Thumb", "缩略图预热结束: 成功 \(succeeded)/\(total)")
        }
    }

    public func clearAll() {
        memoryCache.removeAllObjects()
        try? FileManager.default.removeItem(at: diskDirectory)
        try? FileManager.default.createDirectory(at: diskDirectory, withIntermediateDirectories: true)
        Task { @MainActor in
            ThumbnailCacheNotifier.shared.bump()
        }
    }

    private func cacheKey(serverId: String, shareName: String, path: String, modified: Int64) -> String {
        let raw = "\(serverId)|\(shareName)|\(path)|\(modified)"
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func downsampleImage(data: Data, maxPixelSize: CGFloat) -> UIImage? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return nil
        }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }
}
#endif
