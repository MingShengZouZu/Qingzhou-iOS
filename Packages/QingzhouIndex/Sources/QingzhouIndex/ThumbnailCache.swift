#if os(iOS)
import Foundation
import UIKit
import ImageIO
import CryptoKit
import QingzhouCore
import QingzhouSMB

/// Memory + Disk thumbnail cache that lazily fetches image files over SMB and downsamples via ImageIO.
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
            let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("thumb_\(UUID().uuidString).tmp")
            defer { try? FileManager.default.removeItem(at: tempURL) }

            do {
                try await SmbClientService.shared.downloadItem(
                    server: server,
                    shareName: shareName,
                    remotePath: item.path,
                    to: tempURL
                ) { _, _ in true }

                guard let downsampled = Self.downsampleImage(at: tempURL, maxPixelSize: 240) else {
                    return nil
                }
                if let jpeg = downsampled.jpegData(compressionQuality: 0.78) {
                    try? jpeg.write(to: diskURL, options: .atomic)
                }
                return downsampled
            } catch {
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

    public func hasCachedThumbnail(for serverId: String, shareName: String, item: SmbFileItem) -> Bool {
        let key = cacheKey(serverId: serverId, shareName: shareName, path: item.path, modified: item.lastModifiedMillis)
        if memoryCache.object(forKey: key as NSString) != nil { return true }
        let diskURL = diskDirectory.appendingPathComponent("\(key).jpg")
        return FileManager.default.fileExists(atPath: diskURL.path)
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
        let batchSize = 3
        for start in stride(from: 0, to: total, by: batchSize) {
            if Task.isCancelled { break }
            let end = min(start + batchSize, total)
            let batch = eligible[start..<end]
            await withTaskGroup(of: Void.self) { group in
                for target in batch {
                    group.addTask {
                        _ = await self.thumbnail(for: target.server, shareName: target.shareName, item: target.item)
                    }
                }
                for await _ in group {
                    completed += 1
                    onProgress(completed, total)
                }
            }
        }
    }

    public func clearAll() {
        memoryCache.removeAllObjects()
        try? FileManager.default.removeItem(at: diskDirectory)
        try? FileManager.default.createDirectory(at: diskDirectory, withIntermediateDirectories: true)
    }

    private func cacheKey(serverId: String, shareName: String, path: String, modified: Int64) -> String {
        let raw = "\(serverId)|\(shareName)|\(path)|\(modified)"
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func downsampleImage(at url: URL, maxPixelSize: CGFloat) -> UIImage? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else {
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
