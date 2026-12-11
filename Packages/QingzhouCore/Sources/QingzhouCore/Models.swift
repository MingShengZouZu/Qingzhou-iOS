import Foundation

public struct SmbServer: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var host: String
    public var port: Int
    public var shareName: String
    public var isGuest: Bool
    public var username: String
    public var password: String
    public var domain: String
    public var lastConnectedAt: Int64

    public init(
        id: String = UUID().uuidString,
        name: String,
        host: String,
        port: Int = 445,
        shareName: String = "",
        isGuest: Bool = false,
        username: String = "",
        password: String = "",
        domain: String = "",
        lastConnectedAt: Int64 = 0
    ) {
        self.id = id
        self.name = name
        self.host = host
        self.port = port
        self.shareName = shareName
        self.isGuest = isGuest
        self.username = username
        self.password = password
        self.domain = domain
        self.lastConnectedAt = lastConnectedAt
    }

    public var hostDisplay: String {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        return port == 445 ? trimmed : "\(trimmed):\(port)"
    }

    public var displayAddress: String {
        let cleanShare = shareName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/\\"))
        return cleanShare.isEmpty ? hostDisplay : "\(hostDisplay)/\(cleanShare)"
    }
}

public enum FileCategory: String, Codable, CaseIterable, Sendable {
    case folder
    case image
    case video
    case audio
    case document
    case archive
    case code
    case apk
    case other
}

public enum OfficeKind: String, Codable, Sendable {
    case word = "Word 文档"
    case excel = "Excel 表格"
    case ppt = "PPT 演示"
    case csv = "CSV 表格"
}

public struct SmbFileItem: Identifiable, Codable, Hashable, Sendable {
    public var id: String { path.isEmpty ? name : path }
    public let name: String
    public let path: String
    public let isDirectory: Bool
    public let size: Int64
    public let lastModifiedMillis: Int64

    public init(
        name: String,
        path: String,
        isDirectory: Bool,
        size: Int64,
        lastModifiedMillis: Int64
    ) {
        self.name = name
        self.path = path
        self.isDirectory = isDirectory
        self.size = size
        self.lastModifiedMillis = lastModifiedMillis
    }

    public var fileExtension: String {
        guard !isDirectory else { return "" }
        guard let dotIndex = name.lastIndex(of: "."), dotIndex < name.index(before: name.endIndex) else {
            return ""
        }
        return String(name[name.index(after: dotIndex)...]).lowercased()
    }

    public var category: FileCategory {
        if isDirectory { return .folder }
        switch fileExtension {
        case "jpg", "jpeg", "png", "gif", "webp", "bmp", "heic", "svg":
            return .image
        case "mp4", "mkv", "avi", "mov", "wmv", "flv", "webm", "m4v", "ts":
            return .video
        case "mp3", "flac", "wav", "aac", "ogg", "m4a", "wma", "opus":
            return .audio
        case "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "txt", "md", "csv", "tsv", "epub":
            return .document
        case "zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "tbz2", "xz", "txz", "iso":
            return .archive
        case "swift", "kt", "java", "py", "js", "json", "xml", "yaml", "yml", "html", "css", "sh", "c", "cpp", "rs", "go":
            return .code
        case "apk", "aab", "xapk", "ipa":
            return .apk
        default:
            return .other
        }
    }

    public var isPdf: Bool { !isDirectory && fileExtension == "pdf" }
    public var isZip: Bool { !isDirectory && fileExtension == "zip" }
    public var isSubtitle: Bool { !isDirectory && ["srt", "vtt", "ass", "ssa"].contains(fileExtension) }
    public var isLyrics: Bool { !isDirectory && fileExtension == "lrc" }

    public var officeKind: OfficeKind? {
        guard !isDirectory else { return nil }
        switch fileExtension {
        case "doc", "docx": return .word
        case "xls", "xlsx": return .excel
        case "ppt", "pptx": return .ppt
        case "csv", "tsv": return .csv
        default: return nil
        }
    }
}

public enum TransferDirection: String, Codable, Sendable {
    case download
    case upload
}

public enum TransferStatus: String, Codable, Sendable {
    case queued
    case running
    case completed
    case failed
    case cancelled
}

public struct TransferTask: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var fileName: String
    public var direction: TransferDirection
    public var serverName: String
    public var remotePath: String
    public var destinationLabel: String
    public var bytesTransferred: Int64
    public var totalBytes: Int64
    public var speedBytesPerSec: Int64
    public var status: TransferStatus
    public var errorMessage: String?

    public init(
        id: String = UUID().uuidString,
        fileName: String,
        direction: TransferDirection,
        serverName: String,
        remotePath: String,
        destinationLabel: String,
        bytesTransferred: Int64 = 0,
        totalBytes: Int64 = -1,
        speedBytesPerSec: Int64 = 0,
        status: TransferStatus = .queued,
        errorMessage: String? = nil
    ) {
        self.id = id
        self.fileName = fileName
        self.direction = direction
        self.serverName = serverName
        self.remotePath = remotePath
        self.destinationLabel = destinationLabel
        self.bytesTransferred = bytesTransferred
        self.totalBytes = totalBytes
        self.speedBytesPerSec = speedBytesPerSec
        self.status = status
        self.errorMessage = errorMessage
    }

    public var progress: Double {
        if totalBytes > 0 {
            return min(max(Double(bytesTransferred) / Double(totalBytes), 0.0), 1.0)
        }
        return status == .completed ? 1.0 : 0.0
    }

    public var isActive: Bool {
        status == .queued || status == .running
    }
}

public enum ThemeMode: String, Codable, CaseIterable, Sendable {
    case system = "跟随系统"
    case light = "浅色"
    case dark = "深色"
}
