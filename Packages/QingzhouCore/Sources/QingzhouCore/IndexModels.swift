import Foundation

public enum QuickMediaType: String, CaseIterable, Identifiable, Sendable {
    case image = "图片"
    case video = "视频"
    case document = "文档"
    case audio = "音频"

    public var id: String { rawValue }

    public var subtitle: String {
        switch self {
        case .image: return "画廊 · EXIF"
        case .video: return "流式直连 · 字幕"
        case .document: return "PDF · Office · 代码"
        case .audio: return "LRC · 后台保活"
        }
    }

    public var systemImage: String {
        switch self {
        case .image: return "photo.on.rectangle.angled"
        case .video: return "play.rectangle.fill"
        case .document: return "doc.text.fill"
        case .audio: return "music.note.list"
        }
    }

    public func matches(_ category: FileCategory) -> Bool {
        switch self {
        case .image: return category == .image
        case .video: return category == .video
        case .document: return category == .document || category == .code
        case .audio: return category == .audio
        }
    }
}

public struct FavoriteFolder: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public let serverId: String
    public let serverName: String
    public let shareName: String
    public let path: String
    public let label: String
    public let createdAt: Int64

    public init(
        id: String = UUID().uuidString,
        serverId: String,
        serverName: String,
        shareName: String,
        path: String = "",
        label: String,
        createdAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.id = id
        self.serverId = serverId
        self.serverName = serverName
        self.shareName = shareName
        self.path = SmbPathUtils.normalize(path)
        self.label = label
        self.createdAt = createdAt
    }

    public var displaySubpath: String {
        if path.isEmpty {
            return "\(serverName) · /\(shareName)"
        }
        return "\(serverName) · /\(shareName)/\(path.replacingOccurrences(of: "\\", with: "/"))"
    }
}

public struct IndexedFileRecord: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let serverId: String
    public let serverName: String
    public let shareName: String
    public let path: String
    public let name: String
    public let size: Int64
    public let lastModifiedMillis: Int64
    public let visitedAtMillis: Int64

    public init(
        serverId: String,
        serverName: String,
        shareName: String,
        path: String,
        name: String,
        size: Int64,
        lastModifiedMillis: Int64,
        visitedAtMillis: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        let normalized = SmbPathUtils.normalize(path)
        self.id = "\(serverId)|\(shareName)|\(normalized)"
        self.serverId = serverId
        self.serverName = serverName
        self.shareName = shareName
        self.path = normalized
        self.name = name
        self.size = size
        self.lastModifiedMillis = lastModifiedMillis
        self.visitedAtMillis = visitedAtMillis
    }

    public var asFileItem: SmbFileItem {
        SmbFileItem(
            name: name,
            path: path,
            isDirectory: false,
            size: size,
            lastModifiedMillis: lastModifiedMillis
        )
    }

    public var category: FileCategory {
        asFileItem.category
    }

    public var displayLocation: String {
        let parent = SmbPathUtils.parent(of: path).replacingOccurrences(of: "\\", with: "/")
        return parent.isEmpty ? "\(serverName) · /\(shareName)" : "\(serverName) · /\(shareName)/\(parent)"
    }
}
