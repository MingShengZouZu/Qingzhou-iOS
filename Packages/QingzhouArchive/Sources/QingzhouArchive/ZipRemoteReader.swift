import Foundation
import Compression
import QingzhouCore

public struct ZipRemoteEntry: Identifiable, Hashable, Sendable {
    public var id: String { path }
    public let path: String
    public let name: String
    public let isDirectory: Bool
    public let compressionMethod: UInt16
    public let compressedSize: UInt64
    public let uncompressedSize: UInt64
    public let localHeaderOffset: UInt64
    public let isEncrypted: Bool

    public var compressionLabel: String {
        switch compressionMethod {
        case 0: return "存储"
        case 8: return "Deflate"
        default: return "方法 \(compressionMethod)"
        }
    }
}

public enum ZipRemoteError: LocalizedError, Sendable {
    case invalidArchive
    case encryptedEntryUnsupported
    case unsupportedCompressionMethod(UInt16)
    case decompressionFailed

    public var errorDescription: String? {
        switch self {
        case .invalidArchive:
            return "无法识别为有效的 ZIP 压缩包（未找到中央目录）"
        case .encryptedEntryUnsupported:
            return "该条目已加密，暂不支持远程直接解压"
        case .unsupportedCompressionMethod(let method):
            return "不支持的 ZIP 压缩算法（method \(method)）"
        case .decompressionFailed:
            return "ZIP 数据解压失败"
        }
    }
}

/// Pure-Swift remote random-access `.zip` reader.
/// Only fetches the EOCD tail + Central Directory bytes over any random-access source (such as SMB `readRange`)
/// so multi-GB `.zip` files open in milliseconds without downloading the entire archive.
public enum ZipRemoteReader {
    public typealias RangeReader = @Sendable (_ range: ClosedRange<UInt64>) async throws -> Data

    public static func listEntries(fileSize: UInt64, readRange: RangeReader) async throws -> [ZipRemoteEntry] {
        guard fileSize >= 22 else { throw ZipRemoteError.invalidArchive }

        let tailSize = min(fileSize, UInt64(65557))
        let tailStart = fileSize - tailSize
        let tail = try await readRange(tailStart...(fileSize - 1))

        guard let eocdIdx = findEOCD(in: tail) else {
            throw ZipRemoteError.invalidArchive
        }

        let cdSize = UInt64(readUInt32LE(tail, at: eocdIdx + 12))
        let cdOffset = UInt64(readUInt32LE(tail, at: eocdIdx + 16))
        guard cdSize > 0, cdOffset + cdSize <= fileSize else {
            throw ZipRemoteError.invalidArchive
        }

        let cdData = try await readRange(cdOffset...(cdOffset + cdSize - 1))
        return parseCentralDirectory(cdData)
    }

    public static func extractEntry(
        _ entry: ZipRemoteEntry,
        fileSize: UInt64,
        readRange: RangeReader
    ) async throws -> Data {
        if entry.isDirectory { return Data() }
        if entry.isEncrypted { throw ZipRemoteError.encryptedEntryUnsupported }
        guard entry.compressionMethod == 0 || entry.compressionMethod == 8 else {
            throw ZipRemoteError.unsupportedCompressionMethod(entry.compressionMethod)
        }

        // Read 30-byte Local File Header
        let lfhStart = entry.localHeaderOffset
        guard lfhStart + 30 <= fileSize else { throw ZipRemoteError.invalidArchive }
        let lfh = try await readRange(lfhStart...(lfhStart + 29))
        guard readUInt32LE(lfh, at: 0) == 0x04034b50 else { throw ZipRemoteError.invalidArchive }

        let nameLen = UInt64(readUInt16LE(lfh, at: 26))
        let extraLen = UInt64(readUInt16LE(lfh, at: 28))
        let dataStart = lfhStart + 30 + nameLen + extraLen

        if entry.compressedSize == 0 { return Data() }
        let dataEnd = dataStart + entry.compressedSize - 1
        guard dataEnd < fileSize else { throw ZipRemoteError.invalidArchive }

        let compressed = try await readRange(dataStart...dataEnd)
        if entry.compressionMethod == 0 {
            return compressed
        }
        return try inflateRawDeflate(compressed, expectedSize: Int(entry.uncompressedSize))
    }

    private static func findEOCD(in data: Data) -> Int? {
        guard data.count >= 22 else { return nil }
        for i in stride(from: data.count - 22, through: 0, by: -1) {
            if data[i] == 0x50 && data[i + 1] == 0x4B && data[i + 2] == 0x05 && data[i + 3] == 0x06 {
                return i
            }
        }
        return nil
    }

    private static func parseCentralDirectory(_ data: Data) -> [ZipRemoteEntry] {
        var entries: [ZipRemoteEntry] = []
        var offset = 0

        while offset + 46 <= data.count {
            guard readUInt32LE(data, at: offset) == 0x02014b50 else { break }
            let flags = readUInt16LE(data, at: offset + 8)
            let method = readUInt16LE(data, at: offset + 10)
            let compSize = UInt64(readUInt32LE(data, at: offset + 20))
            let uncompSize = UInt64(readUInt32LE(data, at: offset + 24))
            let nameLen = Int(readUInt16LE(data, at: offset + 28))
            let extraLen = Int(readUInt16LE(data, at: offset + 30))
            let commentLen = Int(readUInt16LE(data, at: offset + 32))
            let localOffset = UInt64(readUInt32LE(data, at: offset + 42))

            let nameStart = offset + 46
            let nameEnd = nameStart + nameLen
            guard nameEnd <= data.count else { break }

            let nameData = data.subdata(in: nameStart..<nameEnd)
            let rawPath = decodeZipName(nameData, isUTF8: (flags & 0x0800) != 0)
            let isDir = rawPath.hasSuffix("/")
            let cleanPath = rawPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let fileName = cleanPath.split(separator: "/").last.map(String.init) ?? cleanPath

            if !cleanPath.isEmpty {
                entries.append(
                    ZipRemoteEntry(
                        path: cleanPath,
                        name: fileName,
                        isDirectory: isDir,
                        compressionMethod: method,
                        compressedSize: compSize,
                        uncompressedSize: uncompSize,
                        localHeaderOffset: localOffset,
                        isEncrypted: (flags & 0x0001) != 0
                    )
                )
            }

            offset = nameEnd + extraLen + commentLen
        }
        return entries
    }

    private static func decodeZipName(_ data: Data, isUTF8: Bool) -> String {
        if isUTF8, let s = String(data: data, encoding: .utf8) { return s }
        if let utf8 = String(data: data, encoding: .utf8) { return utf8 }
        let gb18030 = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        return String(data: data, encoding: String.Encoding(rawValue: gb18030)) ?? String(decoding: data, as: UTF8.self)
    }

    private static func inflateRawDeflate(_ compressed: Data, expectedSize: Int) throws -> Data {
        let dstCapacity = max(expectedSize, compressed.count * 4, 4096)
        var dstBuffer = [UInt8](repeating: 0, count: dstCapacity)
        let decodedSize = compressed.withUnsafeBytes { srcRaw -> Int in
            guard let srcPtr = srcRaw.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compression_decode_buffer(
                &dstBuffer,
                dstCapacity,
                srcPtr,
                compressed.count,
                nil,
                COMPRESSION_ZLIB
            )
        }
        guard decodedSize > 0 else { throw ZipRemoteError.decompressionFailed }
        return Data(dstBuffer.prefix(decodedSize))
    }

    private static func readUInt16LE(_ data: Data, at offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[offset]) |
        (UInt32(data[offset + 1]) << 8) |
        (UInt32(data[offset + 2]) << 16) |
        (UInt32(data[offset + 3]) << 24)
    }
}
