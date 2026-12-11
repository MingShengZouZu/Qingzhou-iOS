import Foundation
import Network
import Darwin
import Observation
import QingzhouCore

public struct DiscoveredLanHost: Identifiable, Hashable, Sendable {
    public var id: String { "\(host):\(port)" }
    public let name: String
    public let host: String
    public let port: Int
    public let source: String

    public init(name: String, host: String, port: Int = 445, source: String) {
        self.name = name
        self.host = host
        self.port = port
        self.source = source
    }
}

/// Discovers SMB devices on the local network via Bonjour (`_smb._tcp`) + concurrent TCP 445 subnet scan.
@MainActor
@Observable
public final class LanScanner {
    public private(set) var discovered: [DiscoveredLanHost] = []
    public private(set) var isScanning: Bool = false
    public private(set) var scanProgress: Double = 0
    public private(set) var statusText: String = ""

    private var browser: NWBrowser?
    private var scanTask: Task<Void, Never>?

    public init() {}

    public func startScan() {
        stopScan()
        discovered = []
        isScanning = true
        scanProgress = 0
        statusText = "正在通过 Bonjour 与 445 端口扫描局域网..."
        DebugLogStore.shared.log(.info, tag: "LanScanner", "开始局域网 SMB 设备发现")

        startBonjourBrowser()

        scanTask = Task { [weak self] in
            guard let self else { return }
            if let subnet = Self.localIPv4Subnet() {
                await self.scanSubnet(prefix: subnet.prefix, localHostOctet: subnet.lastOctet)
            } else {
                self.statusText = "未检测到 Wi-Fi 局域网 IPv4，仅使用 Bonjour 发现"
                try? await Task.sleep(for: .seconds(2.5))
            }
            if !Task.isCancelled {
                self.isScanning = false
                self.scanProgress = 1.0
                self.statusText = self.discovered.isEmpty ? "未发现开放 SMB(445) 的设备" : "已发现 \(self.discovered.count) 台设备"
                DebugLogStore.shared.log(.info, tag: "LanScanner", "扫描完成: \(self.discovered.count) 台")
            }
        }
    }

    public func stopScan() {
        scanTask?.cancel()
        scanTask = nil
        browser?.cancel()
        browser = nil
        isScanning = false
    }

    public static func probeOnline(host: String, port: Int = 445, timeoutMillis: UInt64 = 600) async -> Bool {
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else { return false }
        return await withCheckedContinuation { continuation in
            let queue = DispatchQueue(label: "com.qingzhou.probe.\(host)")
            let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
            let lock = NSLock()
            var finished = false

            func finish(_ result: Bool) {
                lock.lock()
                defer { lock.unlock() }
                guard !finished else { return }
                finished = true
                connection.cancel()
                continuation.resume(returning: result)
            }

            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    finish(true)
                case .failed, .cancelled:
                    finish(false)
                default:
                    break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + .milliseconds(Int(timeoutMillis))) {
                finish(false)
            }
        }
    }

    private func startBonjourBrowser() {
        let params = NWParameters()
        params.includePeerToPeer = true
        let browser = NWBrowser(for: .bonjour(type: "_smb._tcp", domain: nil), using: params)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            for result in results {
                if case let .service(name, _, _, _) = result.endpoint {
                    let hostCandidate = "\(name).local"
                    Task { @MainActor [weak self] in
                        self?.appendDiscovered(
                            DiscoveredLanHost(name: name, host: hostCandidate, port: 445, source: "Bonjour")
                        )
                    }
                }
            }
        }
        browser.start(queue: DispatchQueue(label: "com.qingzhou.bonjour"))
        self.browser = browser
    }

    private func scanSubnet(prefix: String, localHostOctet: Int) async {
        let targets = (1...254).filter { $0 != localHostOctet }.map { "\(prefix).\($0)" }
        let total = Double(targets.count)
        var completed = 0
        let batchSize = 32

        for startIdx in stride(from: 0, to: targets.count, by: batchSize) {
            if Task.isCancelled { break }
            let endIdx = min(startIdx + batchSize, targets.count)
            let batch = targets[startIdx..<endIdx]

            await withTaskGroup(of: String?.self) { group in
                for ip in batch {
                    group.addTask {
                        let online = await Self.probeOnline(host: ip, port: 445, timeoutMillis: 450)
                        return online ? ip : nil
                    }
                }
                for await hit in group {
                    completed += 1
                    self.scanProgress = min(Double(completed) / total, 0.99)
                    if let ip = hit {
                        self.appendDiscovered(
                            DiscoveredLanHost(name: ip, host: ip, port: 445, source: "TCP 445")
                        )
                    }
                }
            }
        }
    }

    private func appendDiscovered(_ item: DiscoveredLanHost) {
        if !discovered.contains(where: { $0.host.caseInsensitiveCompare(item.host) == .orderedSame }) {
            discovered.append(item)
        }
    }

    private static func localIPv4Subnet() -> (prefix: String, lastOctet: Int)? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = ptr {
            let interface = current.pointee
            let addrFamily = interface.ifa_addr.pointee.sa_family
            if addrFamily == UInt8(AF_INET) {
                let name = String(cString: interface.ifa_name)
                if name == "en0" || name == "en1" {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    getnameinfo(
                        interface.ifa_addr,
                        socklen_t(interface.ifa_addr.pointee.sa_len),
                        &hostname,
                        socklen_t(hostname.count),
                        nil,
                        0,
                        NI_NUMERICHOST
                    )
                    let ip = String(cString: hostname)
                    let parts = ip.split(separator: ".")
                    if parts.count == 4, let last = Int(parts[3]) {
                        return ("\(parts[0]).\(parts[1]).\(parts[2])", last)
                    }
                }
            }
            ptr = interface.ifa_next
        }
        return nil
    }
}
