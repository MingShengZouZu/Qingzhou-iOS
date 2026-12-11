import Foundation

public struct SubtitleCue: Identifiable, Hashable, Sendable {
    public let id: Int
    public let startTime: TimeInterval
    public let endTime: TimeInterval
    public let text: String

    public init(id: Int, startTime: TimeInterval, endTime: TimeInterval, text: String) {
        self.id = id
        self.startTime = startTime
        self.endTime = endTime
        self.text = text
    }
}

/// Parses `.srt`, `.vtt`, `.ass`, and `.ssa` subtitle tracks.
public enum SubtitleParser {
    public static func parse(data: Data, fileExtension: String) -> [SubtitleCue] {
        let text = decodeText(data)
        let ext = fileExtension.lowercased()
        if ext == "ass" || ext == "ssa" {
            return parseASS(text)
        }
        return parseSRTOrVTT(text)
    }

    public static func activeCue(in cues: [SubtitleCue], at time: TimeInterval) -> SubtitleCue? {
        guard !cues.isEmpty else { return nil }
        var low = 0
        var high = cues.count - 1
        while low <= high {
            let mid = (low + high) / 2
            let cue = cues[mid]
            if time < cue.startTime {
                high = mid - 1
            } else if time > cue.endTime {
                low = mid + 1
            } else {
                return cue
            }
        }
        return nil
    }

    private static func decodeText(_ data: Data) -> String {
        if let utf8 = String(data: data, encoding: .utf8) { return utf8 }
        if let utf16 = String(data: data, encoding: .utf16) { return utf16 }
        let gb18030 = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        if let gbk = String(data: data, encoding: String.Encoding(rawValue: gb18030)) { return gbk }
        return String(decoding: data, as: UTF8.self)
    }

    private static func parseSRTOrVTT(_ raw: String) -> [SubtitleCue] {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let blocks = normalized.components(separatedBy: "\n\n")
        var result: [SubtitleCue] = []
        var nextId = 0

        for block in blocks {
            let lines = block.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            guard let timingIdx = lines.firstIndex(where: { $0.contains("-->") }) else { continue }
            let timingLine = lines[timingIdx]
            let parts = timingLine.components(separatedBy: "-->")
            guard parts.count >= 2,
                  let start = parseTimestamp(parts[0]),
                  let end = parseTimestamp(parts[1].split(separator: " ").first.map(String.init) ?? parts[1]) else {
                continue
            }
            let bodyLines = lines[(timingIdx + 1)...].map { stripHtmlTags($0) }.filter { !$0.isEmpty }
            guard !bodyLines.isEmpty else { continue }
            result.append(SubtitleCue(id: nextId, startTime: start, endTime: end, text: bodyLines.joined(separator: "\n")))
            nextId += 1
        }
        return result.sorted { $0.startTime < $1.startTime }
    }

    private static func parseASS(_ raw: String) -> [SubtitleCue] {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var result: [SubtitleCue] = []
        var nextId = 0

        for line in normalized.split(separator: "\n") {
            let str = String(line)
            guard str.hasPrefix("Dialogue:") else { continue }
            let payload = String(str.dropFirst("Dialogue:".count)).trimmingCharacters(in: .whitespaces)
            // Format: Layer,Start,End,Style,Name,MarginL,MarginR,MarginV,Effect,Text
            let fields = payload.split(separator: ",", maxSplits: 9, omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 10,
                  let start = parseTimestamp(fields[1]),
                  let end = parseTimestamp(fields[2]) else { continue }
            var text = fields[9]
            // Strip ASS override tags `{...}`
            text = text.replacingOccurrences(of: #"\{[^}]*\}"#, with: "", options: .regularExpression)
            text = text.replacingOccurrences(of: "\\N", with: "\n").replacingOccurrences(of: "\\n", with: "\n")
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            result.append(SubtitleCue(id: nextId, startTime: start, endTime: end, text: text))
            nextId += 1
        }
        return result.sorted { $0.startTime < $1.startTime }
    }

    private static func parseTimestamp(_ raw: String) -> TimeInterval? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        let parts = cleaned.split(separator: ":")
        if parts.count == 3,
           let h = Double(parts[0]),
           let m = Double(parts[1]),
           let s = Double(parts[2]) {
            return h * 3600 + m * 60 + s
        }
        if parts.count == 2,
           let m = Double(parts[0]),
           let s = Double(parts[1]) {
            return m * 60 + s
        }
        return nil
    }

    private static func stripHtmlTags(_ text: String) -> String {
        text.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
