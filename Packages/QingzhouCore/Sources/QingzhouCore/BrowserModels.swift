import Foundation

public enum SortField: String, Codable, CaseIterable, Sendable {
    case name = "名称"
    case size = "大小"
    case modified = "修改时间"
}

public enum SortDirection: String, Codable, Sendable {
    case ascending
    case descending
}

public enum BrowserViewMode: String, Codable, CaseIterable, Sendable {
    case list = "列表"
    case grid = "网格"
}

public struct SortConfig: Codable, Equatable, Sendable {
    public var field: SortField
    public var direction: SortDirection
    public var foldersFirst: Bool

    public init(
        field: SortField = .name,
        direction: SortDirection = .ascending,
        foldersFirst: Bool = true
    ) {
        self.field = field
        self.direction = direction
        self.foldersFirst = foldersFirst
    }
}

public enum ClipboardMode: String, Sendable {
    case copy = "复制"
    case move = "移动"
}

public struct FileClipboard: Sendable {
    public let mode: ClipboardMode
    public let server: SmbServer
    public let shareName: String
    public let items: [SmbFileItem]

    public init(mode: ClipboardMode, server: SmbServer, shareName: String, items: [SmbFileItem]) {
        self.mode = mode
        self.server = server
        self.shareName = shareName
        self.items = items
    }
}

public struct SmbShareInfo: Identifiable, Hashable, Sendable {
    public var id: String { name }
    public let name: String
    public let comment: String

    public init(name: String, comment: String = "") {
        self.name = name
        self.comment = comment
    }
}

public enum FileListSorter {
    public static func filterAndSort(
        items: [SmbFileItem],
        query: String,
        sort: SortConfig,
        showHidden: Bool
    ) -> [SmbFileItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = items.filter { item in
            if !showHidden && item.name.hasPrefix(".") {
                return false
            }
            if trimmed.isEmpty { return true }
            return item.name.localizedCaseInsensitiveContains(trimmed)
        }

        return filtered.sorted { a, b in
            if sort.foldersFirst && a.isDirectory != b.isDirectory {
                return a.isDirectory
            }
            let cmp: ComparisonResult
            switch sort.field {
            case .name:
                cmp = a.name.localizedStandardCompare(b.name)
            case .size:
                if a.size == b.size {
                    cmp = a.name.localizedStandardCompare(b.name)
                } else {
                    cmp = a.size < b.size ? .orderedAscending : .orderedDescending
                }
            case .modified:
                if a.lastModifiedMillis == b.lastModifiedMillis {
                    cmp = a.name.localizedStandardCompare(b.name)
                } else {
                    cmp = a.lastModifiedMillis < b.lastModifiedMillis ? .orderedAscending : .orderedDescending
                }
            }
            return sort.direction == .ascending ? (cmp == .orderedAscending) : (cmp == .orderedDescending)
        }
    }
}
