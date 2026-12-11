#if os(iOS)
import Foundation
import AVFoundation
import UniformTypeIdentifiers
import QingzhouCore
import QingzhouSMB

public struct StreamTarget: Sendable {
    public let server: SmbServer
    public let shareName: String
    public let item: SmbFileItem

    public init(server: SmbServer, shareName: String, item: SmbFileItem) {
        self.server = server
        self.shareName = shareName
        self.item = item
    }
}

/// Native in-process `AVAssetResourceLoaderDelegate` backed by `AMSMB2` random-access `readRange`.
/// Completely avoids localhost sockets, `mediaserverd` sandbox blocks, and ATS issues on iOS / iPadOS.
public final class SmbAssetResourceLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    public let target: StreamTarget
    private let loaderQueue = DispatchQueue(label: "com.qingzhou.smb.resourceloader", qos: .userInitiated)
    private let lock = NSLock()
    private var activeTasks: [ObjectIdentifier: Task<Void, Never>] = [:]

    public init(target: StreamTarget) {
        self.target = target
        super.init()
    }

    public func makeAsset() -> AVURLAsset {
        let ext = target.item.fileExtension.isEmpty ? "mp4" : target.item.fileExtension
        let url = URL(string: "qzsmb://stream/\(UUID().uuidString).\(ext)")!
        let asset = AVURLAsset(url: url)
        asset.resourceLoader.setDelegate(self, queue: loaderQueue)
        return asset
    }

    public func cancelAll() {
        lock.lock()
        let tasks = Array(activeTasks.values)
        activeTasks.removeAll()
        lock.unlock()
        tasks.forEach { $0.cancel() }
    }

    public func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        let totalSize = max(0, target.item.size)

        if let infoRequest = loadingRequest.contentInformationRequest {
            infoRequest.contentType = Self.utTypeIdentifier(for: target.item.fileExtension)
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
        let targetCopy = self.target

        let task = Task.detached(priority: .userInitiated) { [weak self] in
            defer {
                self?.removeTask(for: reqId)
            }
            do {
                // Stream in 512 KiB chunks so playback starts almost instantly and seeks stay snappy
                let chunkSize: Int64 = 512 * 1024
                var cursor = requestedOffset

                while cursor <= endOffset {
                    if Task.isCancelled || loadingRequest.isCancelled { return }
                    let chunkEnd = min(cursor + chunkSize - 1, endOffset)
                    let data = try await SmbClientService.shared.readRange(
                        server: targetCopy.server,
                        shareName: targetCopy.shareName,
                        remotePath: targetCopy.item.path,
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
                    await MainActor.run {
                        DebugLogStore.shared.log(
                            .error,
                            tag: "SMBStream",
                            "流式读取失败 \(targetCopy.item.name) [\(requestedOffset)-\(endOffset)]: \(error.localizedDescription)"
                        )
                    }
                    loadingRequest.finishLoading(with: error)
                }
            }
        }

        lock.lock()
        activeTasks[reqId] = task
        lock.unlock()
        return true
    }

    public func resourceLoader(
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

    private static func utTypeIdentifier(for ext: String) -> String {
        if let ut = UTType(filenameExtension: ext.lowercased()) {
            return ut.identifier
        }
        switch ext.lowercased() {
        case "mp4", "m4v": return UTType.mpeg4Movie.identifier
        case "mov": return UTType.quickTimeMovie.identifier
        case "mp3": return UTType.mp3.identifier
        case "m4a", "aac": return UTType.mpeg4Audio.identifier
        case "wav": return UTType.wav.identifier
        case "flac": return "org.xiph.flac"
        default: return UTType.data.identifier
        }
    }
}
#endif
