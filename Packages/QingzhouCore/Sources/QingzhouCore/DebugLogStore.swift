import Foundation
import Observation

public enum LogLevel: String, CaseIterable, Sendable {
    case info = "INFO"
    case warn = "WARN"
    case error = "ERROR"
}

public struct DebugLogEntry: Identifiable, Sendable {
    public let id = UUID()
    public let timestamp: Date
    public let level: LogLevel
    public let tag: String
    public let message: String

    public init(timestamp: Date = Date(), level: LogLevel, tag: String, message: String) {
        self.timestamp = timestamp
        self.level = level
        self.tag = tag
        self.message = message
    }

    public var formattedLine: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return "[\(formatter.string(from: timestamp))] [\(level.rawValue)] [\(tag)] \(message)"
    }
}

/// In-app diagnostic ring buffer so developers testing on iPadOS without Xcode can inspect
/// live SMB/index/media logs directly inside Qingzhou and copy them with one tap.
@MainActor
@Observable
public final class DebugLogStore {
    public static let shared = DebugLogStore()

    public private(set) var entries: [DebugLogEntry] = []
    private let maxEntries = 500

    public init() {}

    public func log(_ level: LogLevel = .info, tag: String, _ message: String) {
        entries.append(DebugLogEntry(level: level, tag: tag, message: message))
        if entries.count > maxEntries {
            entries.removeFirst(entries.count - maxEntries)
        }
    }

    public func clear() {
        entries.removeAll()
    }

    public func exportText() -> String {
        entries.map(\.formattedLine).joined(separator: "\n")
    }
}
