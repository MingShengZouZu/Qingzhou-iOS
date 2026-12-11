#if os(iOS)
import Foundation
import Network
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

/// Lightweight loopback (`127.0.0.1`) HTTP/1.1 Range server backed by `AMSMB2` random-access `readRange`.
/// Enables instant SMB video & audio streaming with arbitrary seeking in `AVPlayer` without full downloads.
public final class LocalSmbHttpServer: @unchecked Sendable {
    public static let shared = LocalSmbHttpServer()

    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.qingzhou.local.http", qos: .userInitiated)
    private var listener: NWListener?
    private var port: UInt16 = 0
    private var registry: [String: StreamTarget] = [:]

    private init() {}

    public func streamURL(for target: StreamTarget) async throws -> URL {
        let listeningPort = try await ensureRunning()
        let token = UUID().uuidString
        lock.lock()
        registry[token] = target
        // Bound registry size to avoid unbounded growth
        if registry.count > 40, let firstKey = registry.keys.first, firstKey != token {
            registry.removeValue(forKey: firstKey)
        }
        lock.unlock()

        let ext = target.item.fileExtension.isEmpty ? "bin" : target.item.fileExtension
        guard let url = URL(string: "http://127.0.0.1:\(listeningPort)/stream/\(token).\(ext)") else {
            throw URLError(.badURL)
        }
        return url
    }

    private func ensureRunning() async throws -> UInt16 {
        lock.lock()
        if listener != nil && port != 0 {
            let p = port
            lock.unlock()
            return p
        }
        lock.unlock()

        return try await withCheckedThrowingContinuation { continuation in
            do {
                let params = NWParameters.tcp
                params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any)
                let newListener = try NWListener(using: params)
                let once = NSLock()
                var resumed = false

                newListener.stateUpdateHandler = { [weak self] state in
                    switch state {
                    case .ready:
                        if let boundPort = newListener.port?.rawValue {
                            self?.lock.lock()
                            self?.listener = newListener
                            self?.port = boundPort
                            self?.lock.unlock()
                            once.lock()
                            if !resumed {
                                resumed = true
                                continuation.resume(returning: boundPort)
                            }
                            once.unlock()
                        }
                    case .failed(let error):
                        once.lock()
                        if !resumed {
                            resumed = true
                            continuation.resume(throwing: error)
                        }
                        once.unlock()
                    default:
                        break
                    }
                }

                newListener.newConnectionHandler = { [weak self] connection in
                    self?.handle(connection: connection)
                }
                newListener.start(queue: queue)
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    private func handle(connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, error in
            guard let self, let data, error == nil,
                  let requestStr = String(data: data, encoding: .utf8) else {
                connection.cancel()
                return
            }
            Task.detached(priority: .userInitiated) {
                await self.serveRequest(requestStr, on: connection)
            }
        }
    }

    private func serveRequest(_ request: String, on connection: NWConnection) async {
        let lines = request.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else {
            sendSimple(status: "400 Bad Request", on: connection)
            return
        }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else {
            sendSimple(status: "400 Bad Request", on: connection)
            return
        }
        let method = String(parts[0]).uppercased()
        let rawPath = String(parts[1])
        guard rawPath.hasPrefix("/stream/") else {
            sendSimple(status: "404 Not Found", on: connection)
            return
        }

        let filePart = String(rawPath.dropFirst("/stream/".count))
        let token = filePart.split(separator: ".").first.map(String.init) ?? filePart

        lock.lock()
        let target = registry[token]
        lock.unlock()

        guard let target else {
            sendSimple(status: "404 Not Found", on: connection)
            return
        }

        let totalSize = max(0, target.item.size)
        let mime = Self.mimeType(for: target.item.fileExtension)

        if totalSize == 0 {
            sendSimple(status: "404 Not Found", on: connection)
            return
        }

        // Parse optional Range header: `Range: bytes=start-end`
        var rangeStart: Int64 = 0
        var rangeEnd: Int64 = totalSize - 1
        var isRangeRequest = false

        for line in lines.dropFirst() {
            if line.lowercased().hasPrefix("range:") {
                let value = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
                if value.lowercased().hasPrefix("bytes=") {
                    let spec = value.dropFirst(6).split(separator: ",", maxSplits: 1).first.map(String.init) ?? ""
                    let bounds = spec.split(separator: "-", omittingEmptySubsequences: false)
                    if bounds.count == 2 {
                        let startStr = String(bounds[0]).trimmingCharacters(in: .whitespaces)
                        let endStr = String(bounds[1]).trimmingCharacters(in: .whitespaces)
                        if let s = Int64(startStr) {
                            rangeStart = max(0, min(s, totalSize - 1))
                            isRangeRequest = true
                            if let e = Int64(endStr) {
                                rangeEnd = max(rangeStart, min(e, totalSize - 1))
                            } else {
                                rangeEnd = totalSize - 1
                            }
                        }
                    }
                }
            }
        }

        // Cap each HTTP chunk to 2 MiB so AVPlayer gets fast first-byte latency & smooth scrubbing
        let maxChunk: Int64 = 2 * 1024 * 1024
        if rangeEnd - rangeStart + 1 > maxChunk {
            rangeEnd = rangeStart + maxChunk - 1
        }
        let contentLength = rangeEnd - rangeStart + 1

        if method == "HEAD" {
            let header = """
            HTTP/1.1 200 OK\r
            Content-Type: \(mime)\r
            Content-Length: \(totalSize)\r
            Accept-Ranges: bytes\r
            Connection: close\r
            \r\n
            """
            sendAndClose(Data(header.utf8), on: connection)
            return
        }

        do {
            let chunk = try await SmbClientService.shared.readRange(
                server: target.server,
                shareName: target.shareName,
                remotePath: target.item.path,
                range: UInt64(rangeStart)...UInt64(rangeEnd)
            )
            let actualEnd = rangeStart + Int64(chunk.count) - 1
            let statusLine = isRangeRequest ? "HTTP/1.1 206 Partial Content" : "HTTP/1.1 200 OK"
            var header = """
            \(statusLine)\r
            Content-Type: \(mime)\r
            Content-Length: \(chunk.count)\r
            Accept-Ranges: bytes\r
            """
            if isRangeRequest && chunk.count > 0 {
                header += "\r\nContent-Range: bytes \(rangeStart)-\(actualEnd)/\(totalSize)"
            }
            header += "\r\nConnection: close\r\n\r\n"

            var payload = Data(header.utf8)
            payload.append(chunk)
            sendAndClose(payload, on: connection)
        } catch {
            let errMsg = error.localizedDescription
            await MainActor.run {
                DebugLogStore.shared.log(.error, tag: "HTTPStream", "Range \(rangeStart)-\(rangeEnd) 读取失败: \(errMsg)")
            }
            sendSimple(status: "502 Bad Gateway", on: connection)
        }
    }

    private func sendSimple(status: String, on connection: NWConnection) {
        let resp = "HTTP/1.1 \(status)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        sendAndClose(Data(resp.utf8), on: connection)
    }

    private func sendAndClose(_ data: Data, on connection: NWConnection) {
        connection.send(content: data, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private static func mimeType(for ext: String) -> String {
        switch ext.lowercased() {
        case "mp4", "m4v": return "video/mp4"
        case "mov": return "video/quicktime"
        case "ts": return "video/mp2t"
        case "webm": return "video/webm"
        case "mkv": return "video/x-matroska"
        case "mp3": return "audio/mpeg"
        case "m4a", "aac": return "audio/mp4"
        case "flac": return "audio/flac"
        case "wav": return "audio/wav"
        case "ogg", "opus": return "audio/ogg"
        default: return "application/octet-stream"
        }
    }
}
#endif
