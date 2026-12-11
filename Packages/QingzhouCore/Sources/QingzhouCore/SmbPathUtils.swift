import Foundation

public struct BreadcrumbSegment: Identifiable, Hashable, Sendable {
    public var id: String { path.isEmpty ? "__root__" : path }
    public let label: String
    public let path: String

    public init(label: String, path: String) {
        self.label = label
        self.path = path
    }
}

public enum SmbPathUtils {
    private static let invalidChars = CharacterSet(charactersIn: "\\/:*?\"<>|")

    public static func normalize(_ path: String) -> String {
        path
            .replacingOccurrences(of: "/", with: "\\")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\\"))
    }

    public static func join(_ parent: String, _ child: String) -> String {
        let cleanParent = normalize(parent)
        let cleanChild = normalize(child)
        if cleanParent.isEmpty { return cleanChild }
        if cleanChild.isEmpty { return cleanParent }
        return "\(cleanParent)\\\(cleanChild)"
    }

    public static func parent(of path: String) -> String {
        let normalized = normalize(path)
        guard !normalized.isEmpty, let idx = normalized.lastIndex(of: "\\") else {
            return ""
        }
        return String(normalized[..<idx])
    }

    public static func name(of path: String) -> String {
        let normalized = normalize(path)
        guard !normalized.isEmpty else { return "" }
        if let idx = normalized.lastIndex(of: "\\") {
            return String(normalized[normalized.index(after: idx)...])
        }
        return normalized
    }

    public static func breadcrumbs(for path: String, rootLabel: String = "根目录") -> [BreadcrumbSegment] {
        let normalized = normalize(path)
        var result = [BreadcrumbSegment(label: rootLabel, path: "")]
        guard !normalized.isEmpty else { return result }
        var acc = ""
        for part in normalized.split(separator: "\\").map(String.init) where !part.isEmpty {
            acc = acc.isEmpty ? part : "\(acc)\\\(part)"
            result.append(BreadcrumbSegment(label: part, path: acc))
        }
        return result
    }

    public static func validateEntryName(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "名称不能为空" }
        if trimmed == "." || trimmed == ".." { return "名称不能为 . 或 .." }
        if trimmed.rangeOfCharacter(from: invalidChars) != nil {
            return "名称不能包含 \\ / : * ? \" < > |"
        }
        return nil
    }

    public static func formatSize(_ bytes: Int64) -> String {
        if bytes < 0 { return "未知大小" }
        if bytes < 1024 { return "\(bytes) B" }
        let units = ["B", "KB", "MB", "GB", "TB"]
        let exp = min(max(Int(log(Double(bytes)) / log(1024.0)), 1), units.count - 1)
        let value = Double(bytes) / pow(1024.0, Double(exp))
        return String(format: "%.1f %@", value, units[exp])
    }

    public static func formatSpeed(_ bytesPerSec: Int64) -> String {
        if bytesPerSec <= 0 { return "0 B/s" }
        return "\(formatSize(bytesPerSec))/s"
    }
}
