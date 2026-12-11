import Foundation
import Network
import Darwin
import Observation
import QingzhouCore

public struct DiscoveredLanHost: Identifiable, Hashable, Sendable {
    public var id: String { "\(host):\(port)" }
    public var name: String
    public let host: String
    public let port: Int
    public var source: String

    public init(name: String, host: String, port: Int = 445, source: String) {
        self.name = name
        self.host = host
        self.port = port
        self.source = source
    }
}

/// Discovers SMB devices on the local network via Bonjour (`_smb._tcp`) + concurrent TCP 445 subnet scan,
/// resolving friendly device names separately from IPv4 addresses and warming up iOS Local Network permission.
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
        statusText = "正在触发局域网权限并发现 SMB 设备..."
        DebugLogStore.shared.log(.info, tag: "LanScanner", "开始局域网 SMB 设备发现")

        startBonjourBrowser()

        scanTask = Task { [weak self] in
            guard let self else { return }
            if let subnet = Self.localIPv4Subnet() {
                // Warm up iOS Local Network permission dialog before starting the /24 sweep
                // so the very first scan doesn't fail early while the user is tapping "Allow".
                let gateway = "\(subnet.prefix).1"
                _ = await Self.probeOnline(host: gateway, port: 445, timeoutMillis: 1500)
                if Task.isCancelled { return }

                self.statusText = "正在扫描 \(subnet.prefix).1 ~ 254 (端口 445)..."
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
                if case let .service(serviceName, _, _, _) = result.endpoint {
                    let localHostName = "\(serviceName).local"
                    Task.detached { [weak self] in
                        let resolvedIP = Self.resolveIPv4(forHostname: localHostName) ?? localHostName
                        await MainActor.run {
                            self?.mergeDiscovered(
                                DiscoveredLanHost(
                                    name: serviceName,
                                    host: resolvedIP,
                                    port: 445,
                                    source: "Bonjour"
                                )
                            )
                        }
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

            await withTaskGroup(of: (String, String?)?.self) { group in
                for ip in batch {
                    group.addTask {
                        let online = await Self.probeOnline(host: ip, port: 445, timeoutMillis: 550)
                        guard online else { return nil }
                        let nbName = Self.queryNetBIOSName(forIPv4: ip, timeoutMillis: 350)
                        let hostName = nbName ?? Self.reverseLookupHostname(forIPv4: ip)
                        return (ip, hostName)
                    }
                }
                for await hit in group {
                    completed += 1
                    self.scanProgress = min(Double(completed) / total, 0.99)
                    if let (ip, resolvedName) = hit {
                        let friendlyName = Self.cleanDisplayName(resolvedName) ?? "SMB 设备 (\(ip.split(separator: ".").last.map(String.init) ?? ip))"
                        self.mergeDiscovered(
                            DiscoveredLanHost(name: friendlyName, host: ip, port: 445, source: "TCP 445")
                        )
                    }
                }
            }
        }
    }

    private func mergeDiscovered(_ incoming: DiscoveredLanHost) {
        if let idx = discovered.firstIndex(where: { $0.host.caseInsensitiveCompare(incoming.host) == .orderedSame }) {
            // Prefer Bonjour's real friendly device name over a generic TCP 445 fallback name
            if incoming.source == "Bonjour" || discovered[idx].name.hasPrefix("SMB 设备") {
                discovered[idx].name = incoming.name
            }
            if !discovered[idx].source.contains(incoming.source) {
                discovered[idx].source = "\(discovered[idx].source) · \(incoming.source)"
            }
        } else {
            discovered.append(incoming)
        }
    }

    private nonisolated static func cleanDisplayName(_ raw: String?) -> String? {
        guard let raw else { return nil }
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty { return nil }
        if cleaned.lowercased().hasSuffix(".local") {
            cleaned = String(cleaned.dropLast(6))
        }
        if cleaned.lowercased().hasSuffix(".lan") {
            cleaned = String(cleaned.dropLast(4))
        }
        // Ignore if reverse lookup just echoed back an IPv4 address
        if cleaned.split(separator: ".").count == 4, cleaned.allSatisfy({ $0.isNumber || $0 == "." }) {
            return nil
        }
        return cleaned.isEmpty ? nil : cleaned
    }

    private nonisolated static func resolveIPv4(forHostname hostname: String) -> String? {
        var hints = addrinfo(
            ai_flags: 0,
            ai_family: AF_INET,
            ai_socktype: SOCK_STREAM,
            ai_protocol: 0,
            ai_addrlen: 0,
            ai_canonname: nil,
            ai_addr: nil,
            ai_next: nil
        )
        var res: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(hostname, nil, &hints, &res) == 0, let first = res else { return nil }
        defer { freeaddrinfo(first) }

        var hostBuf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        if getnameinfo(
            first.pointee.ai_addr,
            first.pointee.ai_addrlen,
            &hostBuf,
            socklen_t(hostBuf.count),
            nil,
            0,
            NI_NUMERICHOST
        ) == 0 {
            let ip = String(cString: hostBuf)
            return ip.isEmpty ? nil : ip
        }
        return nil
    }

    /// Queries Windows / Samba NetBIOS Name Service (UDP 137 NBSTAT) to retrieve the real machine name.
    private nonisolated static func queryNetBIOSName(forIPv4 ip: String, timeoutMillis: Int) -> String? {
        let sock = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard sock >= 0 else { return nil }
        defer { Darwin.close(sock) }

        var tv = timeval(
            tv_sec: timeoutMillis / 1000,
            tv_usec: __darwin_suseconds_t((timeoutMillis % 1000) * 1000)
        )
        setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = UInt16(137).bigEndian
        guard inet_pton(AF_INET, ip, &addr.sin_addr) == 1 else { return nil }

        // 50-byte NBSTAT wildcard (*) query packet
        var packet: [UInt8] = [
            0x13, 0x37,             // Transaction ID
            0x00, 0x00,             // Flags: standard query
            0x00, 0x01,             // Questions: 1
            0x00, 0x00,             // Answer RRs
            0x00, 0x00,             // Authority RRs
            0x00, 0x00,             // Additional RRs
            0x20,                   // Name length = 32
            0x43, 0x4B,             // Encoded '*' (0x2A -> 'C','K')
        ]
        packet.append(contentsOf: Array(repeating: UInt8(0x41), count: 30)) // 15 padded NUL bytes ('A','A')
        packet.append(contentsOf: [
            0x00,                   // Name terminator
            0x00, 0x21,             // Type: NBSTAT (33)
            0x00, 0x01,             // Class: IN (1)
        ])

        let sent = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                Darwin.sendto(sock, packet, packet.count, 0, saPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard sent == packet.count else { return nil }

        var buffer = [UInt8](repeating: 0, count: 1024)
        let received = Darwin.recv(sock, &buffer, buffer.count, 0)
        guard received > 57 else { return nil }

        let numNames = Int(buffer[56])
        var offset = 57
        var fallbackName: String?

        for _ in 0..<numNames {
            guard offset + 18 <= received else { break }
            let nameBytes = buffer[offset..<(offset + 15)]
            let suffix = buffer[offset + 15]
            let flags = (UInt16(buffer[offset + 16]) << 8) | UInt16(buffer[offset + 17])
            offset += 18

            let isGroup = (flags & 0x8000) != 0
            guard !isGroup else { continue }

            let candidate = String(bytes: nameBytes, encoding: .ascii)?
                .trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
            guard let candidate, !candidate.isEmpty else { continue }

            if suffix == 0x20 || suffix == 0x00 {
                return candidate
            }
            if fallbackName == nil {
                fallbackName = candidate
            }
        }
        return fallbackName
    }

    private nonisolated static func reverseLookupHostname(forIPv4 ip: String) -> String? {
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        guard inet_pton(AF_INET, ip, &addr.sin_addr) == 1 else { return nil }

        var hostBuf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let result = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                getnameinfo(
                    saPtr,
                    socklen_t(MemoryLayout<sockaddr_in>.size),
                    &hostBuf,
                    socklen_t(hostBuf.count),
                    nil,
                    0,
                    NI_NAMEREQD
                )
            }
        }
        guard result == 0 else { return nil }
        return String(cString: hostBuf)
    }

    private nonisolated static func localIPv4Subnet() -> (prefix: String, lastOctet: Int)? {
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
