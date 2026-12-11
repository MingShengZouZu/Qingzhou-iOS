#if os(iOS)
import Foundation
import UIKit
import ImageIO
import AVFoundation
import UniformTypeIdentifiers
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

/// Lightweight `AVAssetResourceLoaderDelegate` for remote SMB video frame extraction via `readRange`.
private final class VideoThumbResourceLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    let server: SmbServer
    let shareName: String
    let item: SmbFileItem
    private let loaderQueue = DispatchQueue(label: "com.qingzhou.thumb.video.loader", qos: .utility)
    private let lock = NSLock()
    private var activeTasks: [ObjectIdentifier: Task<Void, Never>] = [:]

    init(server: SmbServer, shareName: String, item: SmbFileItem) {
        self.server = server
        self.shareName = shareName
        self.item = item
        super.init()
    }

    func makeAsset() -> AVURLAsset {
        let ext = item.fileExtension.isEmpty ? "mp4" : item.fileExtension.lowercased()
        let url = URL(string: "qzsmbthumb://video/\(UUID().uuidString).\(ext)")!
        let asset = AVURLAsset(url: url)
        asset.resourceLoader.setDelegate(self, queue: loaderQueue)
        return asset
    }

    func cancelAll() {
        lock.lock()
        let tasks = Array(activeTasks.values)
        activeTasks.removeAll()
        lock.unlock()
        tasks.forEach { $0.cancel() }
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        let totalSize = max(0, item.size)
        if let infoRequest = loadingRequest.contentInformationRequest {
            let ut = UTType(filenameExtension: item.fileExtension.lowercased())
            infoRequest.contentType = ut?.identifier ?? UTType.mpeg4Movie.identifier
            infoRequest.contentLength = totalSize
            infoRequest.isByteRangeAccessSupported = true
        }

        guard let dataRequest = loadingRequest.dataRequest else {
            loadingRequest.finishLoading()
            return true
        }

        let requestedOffset = dataRequest.currentOffset
        let requestedLength = Int64(dataRequest.requestedLength)
        guard totalSize > 0, requestedOffset < totalSize, requestedLength > 0 else {
            loadingRequest.finishLoading()
            return true
        }

        let endOffset = min(requestedOffset + requestedLength - 1, totalSize - 1)
        let reqId = ObjectIdentifier(loadingRequest)
        let srv = server
        let share = shareName
        let remotePath = item.path

        let task = Task.detached(priority: .utility) { [weak self] in
            defer { self?.removeTask(for: reqId) }
            do {
                let chunkSize: Int64 = 256 * 1024
                var cursor = requestedOffset
                while cursor <= endOffset {
                    if Task.isCancelled || loadingRequest.isCancelled { return }
                    let chunkEnd = min(cursor + chunkSize - 1, endOffset)
                    let data = try await SmbClientService.shared.readRange(
                        server: srv,
                        shareName: share,
                        remotePath: remotePath,
                        range: UInt64(cursor)...UInt64(chunkEnd)
                    )
                    if Task.isCancelled || loadingRequest.isCancelled { return }
                    if data.isEmpty { break }
                    dataRequest.respond(with: data)
                    cursor += Int64(data.count)
                }
                if !Task.isCancelled && !loadingRequest.isCancelled {
                    loadingRequest.finishLoading()
                }
            } catch {
                if !Task.isCancelled && !loadingRequest.isCancelled {
                    loadingRequest.finishLoading(with: error)
                }
            }
        }

        lock.lock()
        activeTasks[reqId] = task
        lock.unlock()
        return true
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        didCancel loadingRequest: AVAssetResourceLoadingRequest
    ) {
        let reqId = ObjectIdentifier(loadingRequest)
        lock.lock()
        let task = activeTasks.removeValue(forKey: reqId)
        lock.unlock()
        task?.cancel()
    }

    private func removeTask(for id: ObjectIdentifier) {
        lock.lock()
        activeTasks.removeValue(forKey: id)
        lock.unlock()
    }
}

/// Memory + Disk thumbnail cache supporting both Images (ImageIO downsampling)
/// and Videos (in-process `AVAssetImageGenerator` over SMB byte-range streaming).
public actor ThumbnailCache {
    public static let shared = ThumbnailCache()

    private let memoryCache = NSCache<NSString, UIImage>()
    private var inFlight: [String: Task<UIImage?, Never>] = [:]
    private let diskDirectory: URL
    private let maxImageThumbnailBytes: Int64 = 15 * 1024 * 1024

    /// Video containers natively decodable by AVFoundation without downloading the whole file.
    private static let nativeVideoExtensions: Set<String> = [
        "mp4", "mov", "m4v", "3gp", "3g2", "ts", "m2ts"
    ]

    public init() {
        memoryCache.countLimit = 320
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let dir = caches.appendingPathComponent("QingzhouThumbnails", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.diskDirectory = dir
    }

    public static func supportsThumbnail(for item: SmbFileItem) -> Bool {
        guard item.size > 0 else { return false }
        switch item.category {
        case .image:
            return item.size <= 15 * 1024 * 1024
        case .video:
            return nativeVideoExtensions.contains(item.fileExtension.lowercased())
        default:
            return false
        }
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
        guard Self.supportsThumbnail(for: item) else {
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
            let generated: UIImage?
            if item.category == .video {
                generated = await Self.generateVideoThumbnail(server: server, shareName: shareName, item: item)
            } else {
                generated = await Self.generateImageThumbnail(server: server, shareName: shareName, item: item)
            }

            if let generated, let jpeg = generated.jpegData(compressionQuality: 0.78) {
                try? jpeg.write(to: diskURL, options: .atomic)
            }
            return generated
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
            Self.supportsThumbnail(for: $0.item) &&
            !hasCachedThumbnail(for: $0.server.id, shareName: $0.shareName, item: $0.item)
        }
        let total = eligible.count
        guard total > 0 else { return }

        var completed = 0
        var succeeded = 0
        let batchSize = 3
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
            DebugLogStore.shared.log(.info, tag: "Thumb", "图片/视频缩略图预热结束: 成功 \(succeeded)/\(total)")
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

    private static func generateImageThumbnail(server: SmbServer, shareName: String, item: SmbFileItem) async -> UIImage? {
        do {
            let data = try await SmbClientService.shared.readFileData(
                server: server,
                shareName: shareName,
                remotePath: item.path,
                maxBytes: UInt64(max(item.size, 1))
            )
            return downsampleImage(data: data, maxPixelSize: 240)
        } catch {
            await MainActor.run {
                DebugLogStore.shared.log(.warn, tag: "Thumb", "图片缩略图拉取失败 \(item.name): \(error.localizedDescription)")
            }
            return nil
        }
    }

    private static func generateVideoThumbnail(server: SmbServer, shareName: String, item: SmbFileItem) async -> UIImage? {
        let loader = VideoThumbResourceLoader(server: server, shareName: shareName, item: item)
        let asset = loader.makeAsset()
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 240, height: 240)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 2, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 2, preferredTimescale: 600)

        // Bounded 6-second extraction so unindexed / slow videos never stall prewarming
        let result: UIImage? = await withTaskGroup(of: UIImage?.self) { group in
            group.addTask {
                defer { loader.cancelAll() }
                let seekTimes = [
                    CMTime(seconds: 1.0, preferredTimescale: 600),
                    CMTime.zero
                ]
                for time in seekTimes {
                    if Task.isCancelled { return nil }
                    if let (cgImage, _) = try? await generator.image(at: time) {
                        return UIImage(cgImage: cgImage)
                    }
                }
                return nil
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(6))
                loader.cancelAll()
                generator.cancelAllCGImageGeneration()
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }

        loader.cancelAll()
        if result == nil {
            await MainActor.run {
                DebugLogStore.shared.log(.warn, tag: "Thumb", "视频缩略图提取超时或不支持: \(item.name)")
            }
        }
        return result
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
