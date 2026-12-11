import Foundation
import Observation
import QingzhouCore

private final class AtomicCancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }
}

private final class SpeedTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var lastTime = Date()
    private var lastBytes: Int64 = 0
    private var lastSpeed: Int64 = 0

    func update(bytes: Int64) -> Int64 {
        lock.lock()
        defer { lock.unlock() }
        let now = Date()
        let dt = now.timeIntervalSince(lastTime)
        if dt >= 0.35 {
            let delta = max(0, bytes - lastBytes)
            lastSpeed = Int64(Double(delta) / dt)
            lastTime = now
            lastBytes = bytes
        }
        return lastSpeed
    }
}

@MainActor
@Observable
public final class TransferManager {
    public static let shared = TransferManager()

    public private(set) var tasks: [TransferTask] = []
    private var cancelFlags: [String: AtomicCancelFlag] = [:]

    public var activeTasks: [TransferTask] {
        tasks.filter(\.isActive)
    }

    public var aggregateSpeedBytesPerSec: Int64 {
        tasks.filter { $0.status == .running }.reduce(0) { $0 + $1.speedBytesPerSec }
    }

    public var aggregateProgress: Double {
        let running = activeTasks
        guard !running.isEmpty else { return 0 }
        let total = running.reduce(0.0) { $0 + $1.progress }
        return total / Double(running.count)
    }

    public init() {}

    public nonisolated static func downloadsDirectory(for serverName: String) throws -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let safeFolder = serverName.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        let dir = docs.appendingPathComponent("Downloads", isDirectory: true)
            .appendingPathComponent(safeFolder.isEmpty ? "Default" : safeFolder, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public func enqueueDownload(server: SmbServer, shareName: String, item: SmbFileItem) {
        let taskId = UUID().uuidString
        let flag = AtomicCancelFlag()
        cancelFlags[taskId] = flag

        let task = TransferTask(
            id: taskId,
            fileName: item.name,
            direction: .download,
            serverName: server.name,
            remotePath: item.path,
            destinationLabel: "我的 iPad / 轻舟 / Downloads / \(server.name)",
            bytesTransferred: 0,
            totalBytes: item.size,
            speedBytesPerSec: 0,
            status: .running
        )
        tasks.insert(task, at: 0)
        DebugLogStore.shared.log(.info, tag: "Transfer", "开始下载: \(item.name) (\(SmbPathUtils.formatSize(item.size)))")

        let tracker = SpeedTracker()

        Task.detached(priority: .userInitiated) {
            do {
                let dir = try Self.downloadsDirectory(for: server.name)
                let destinationURL = Self.uniqueLocalURL(in: dir, fileName: item.name)
                try await SmbClientService.shared.downloadItem(
                    server: server,
                    shareName: shareName,
                    remotePath: item.path,
                    to: destinationURL
                ) { bytes, total in
                    if flag.isCancelled { return false }
                    let speed = tracker.update(bytes: bytes)
                    Task { @MainActor in
                        TransferManager.shared.updateProgress(
                            taskId: taskId,
                            bytes: bytes,
                            total: total > 0 ? total : item.size,
                            speed: speed
                        )
                    }
                    return true
                }

                await MainActor.run {
                    if flag.isCancelled {
                        TransferManager.shared.markStatus(taskId: taskId, status: .cancelled, error: nil)
                    } else {
                        TransferManager.shared.markStatus(taskId: taskId, status: .completed, error: nil)
                        DebugLogStore.shared.log(.info, tag: "Transfer", "下载完成: \(destinationURL.lastPathComponent)")
                    }
                }
            } catch {
                await MainActor.run {
                    if flag.isCancelled {
                        TransferManager.shared.markStatus(taskId: taskId, status: .cancelled, error: nil)
                    } else {
                        TransferManager.shared.markStatus(taskId: taskId, status: .failed, error: error.localizedDescription)
                        DebugLogStore.shared.log(.error, tag: "Transfer", "下载失败 \(item.name): \(error.localizedDescription)")
                    }
                }
            }
        }
    }

    public func enqueueUpload(server: SmbServer, shareName: String, remoteDir: String, localURL: URL) {
        let taskId = UUID().uuidString
        let flag = AtomicCancelFlag()
        cancelFlags[taskId] = flag

        let fileName = localURL.lastPathComponent
        let remotePath = SmbPathUtils.join(remoteDir, fileName)
        let scoped = localURL.startAccessingSecurityScopedResource()
        let fileSize = (try? FileManager.default.attributesOfItem(atPath: localURL.path)[.size] as? Int64) ?? -1

        let task = TransferTask(
            id: taskId,
            fileName: fileName,
            direction: .upload,
            serverName: server.name,
            remotePath: remotePath,
            destinationLabel: "\(server.name) · /\(shareName)/\(SmbClientService.toAMSMB2Path(remoteDir))",
            bytesTransferred: 0,
            totalBytes: fileSize,
            speedBytesPerSec: 0,
            status: .running
        )
        tasks.insert(task, at: 0)
        DebugLogStore.shared.log(.info, tag: "Transfer", "开始上传: \(fileName) -> \(remotePath)")

        let tracker = SpeedTracker()

        Task.detached(priority: .userInitiated) {
            defer {
                if scoped { localURL.stopAccessingSecurityScopedResource() }
            }
            do {
                try await SmbClientService.shared.uploadItem(
                    server: server,
                    shareName: shareName,
                    localURL: localURL,
                    toRemotePath: remotePath
                ) { bytes in
                    if flag.isCancelled { return false }
                    let speed = tracker.update(bytes: bytes)
                    Task { @MainActor in
                        TransferManager.shared.updateProgress(
                            taskId: taskId,
                            bytes: bytes,
                            total: fileSize,
                            speed: speed
                        )
                    }
                    return true
                }

                await MainActor.run {
                    if flag.isCancelled {
                        TransferManager.shared.markStatus(taskId: taskId, status: .cancelled, error: nil)
                    } else {
                        TransferManager.shared.markStatus(taskId: taskId, status: .completed, error: nil)
                        DebugLogStore.shared.log(.info, tag: "Transfer", "上传完成: \(fileName)")
                    }
                }
            } catch {
                await MainActor.run {
                    if flag.isCancelled {
                        TransferManager.shared.markStatus(taskId: taskId, status: .cancelled, error: nil)
                    } else {
                        TransferManager.shared.markStatus(taskId: taskId, status: .failed, error: error.localizedDescription)
                        DebugLogStore.shared.log(.error, tag: "Transfer", "上传失败 \(fileName): \(error.localizedDescription)")
                    }
                }
            }
        }
    }

    public func cancel(taskId: String) {
        cancelFlags[taskId]?.cancel()
        markStatus(taskId: taskId, status: .cancelled, error: nil)
    }

    public func clearFinished() {
        tasks.removeAll { !$0.isActive }
    }

    private func updateProgress(taskId: String, bytes: Int64, total: Int64, speed: Int64) {
        guard let idx = tasks.firstIndex(where: { $0.id == taskId }), tasks[idx].status == .running else { return }
        tasks[idx].bytesTransferred = bytes
        if total > 0 { tasks[idx].totalBytes = total }
        tasks[idx].speedBytesPerSec = speed
    }

    private func markStatus(taskId: String, status: TransferStatus, error: String?) {
        guard let idx = tasks.firstIndex(where: { $0.id == taskId }) else { return }
        tasks[idx].status = status
        tasks[idx].speedBytesPerSec = 0
        tasks[idx].errorMessage = error
        if status == .completed, tasks[idx].totalBytes > 0 {
            tasks[idx].bytesTransferred = tasks[idx].totalBytes
        }
        cancelFlags.removeValue(forKey: taskId)
    }

    private nonisolated static func uniqueLocalURL(in directory: URL, fileName: String) -> URL {
        var candidate = directory.appendingPathComponent(fileName)
        if !FileManager.default.fileExists(atPath: candidate.path) {
            return candidate
        }
        let base = (fileName as NSString).deletingPathExtension
        let ext = (fileName as NSString).pathExtension
        var counter = 1
        while FileManager.default.fileExists(atPath: candidate.path) {
            let nextName = ext.isEmpty ? "\(base) (\(counter))" : "\(base) (\(counter)).\(ext)"
            candidate = directory.appendingPathComponent(nextName)
            counter += 1
        }
        return candidate
    }
}
