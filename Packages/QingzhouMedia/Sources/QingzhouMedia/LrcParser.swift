import Foundation

public struct LrcLine: Identifiable, Hashable, Sendable {
    public let id: Int
    public let time: TimeInterval
    public let text: String

    public init(id: Int, time: TimeInterval, text: String) {
        self.id = id
        self.time = time
        self.text = text
    }
}

/// Parses `.lrc` synced lyric files with multi-timestamp support (`[mm:ss.xx]`).
public enum LrcParser {
    private static let tagRegex = try! NSRegularExpression(pattern: #"\[(\d{1,3}):(\d{2})(?:[\.:](\d{1,3}))?\]"#)

    public static func parse(data: Data) -> [LrcLine] {
        let text: String
        if let utf8 = String(data: data, encoding: .utf8) {
            text = utf8
        } else {
            let gb18030 = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
            text = String(data: data, encoding: String.Encoding(rawValue: gb18030)) ?? String(decoding: data, as: UTF8.self)
        }
        return parse(text: text)
    }

    public static func parse(text: String) -> [LrcLine] {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var rawPairs: [(TimeInterval, String)] = []

        for lineSub in normalized.split(separator: "\n") {
            let line = String(lineSub)
            let nsLine = line as NSString
            let matches = tagRegex.matches(in: line, range: NSRange(location: 0, length: nsLine.length))
            guard !matches.isEmpty else { continue }

            let lyricText = tagRegex.stringByReplacingMatches(
                in: line,
                range: NSRange(location: 0, length: nsLine.length),
                withTemplate: ""
            ).trimmingCharacters(in: .whitespacesAndNewlines)

            guard !lyricText.isEmpty else { continue }

            for match in matches {
                let minStr = nsLine.substring(with: match.range(at: 1))
                let secStr = nsLine.substring(with: match.range(at: 2))
                var fracSec: Double = 0
                if match.range(at: 3).location != NSNotFound {
                    let fracStr = nsLine.substring(with: match.range(at: 3))
                    if let fracVal = Double(fracStr) {
                        fracSec = fracVal / pow(10.0, Double(fracStr.count))
                    }
                }
                if let m = Double(minStr), let s = Double(secStr) {
                    rawPairs.append((m * 60 + s + fracSec, lyricText))
                }
            }
        }

        let sorted = rawPairs.sorted { $0.0 < $1.0 }
        return sorted.enumerated().map { idx, pair in
            LrcLine(id: idx, time: pair.0, text: pair.1)
        }
    }

    public static func activeIndex(in lines: [LrcLine], at time: TimeInterval) -> Int? {
        guard !lines.isEmpty else { return nil }
        var low = 0
        var high = lines.count - 1
        var result: Int?
        while low <= high {
            let mid = (low + high) / 2
            if lines[mid].time <= time {
                result = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return result
    }
}
