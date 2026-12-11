import XCTest
@testable import QingzhouArchive

final class ZipRemoteReaderTests: XCTestCase {
    func testStoredZipRemoteListAndExtract() async throws {
        // Minimal valid ZIP archive containing one stored file "hello.txt" = "Qingzhou!"
        let payload = Data("Qingzhou!".utf8)
        let name = Data("hello.txt".utf8)

        var zip = Data()
        // Local file header (30 bytes + name + payload)
        zip.append(contentsOf: [0x50, 0x4B, 0x03, 0x04]) // signature
        zip.append(contentsOf: [20, 0, 0, 0, 0, 0])      // version, flags, method=0 (stored)
        zip.append(contentsOf: [0, 0, 0, 0])             // mod time/date
        zip.append(contentsOf: [0, 0, 0, 0])             // crc32 (unchecked)
        zip.append(contentsOf: [UInt8(payload.count), 0, 0, 0]) // comp size
        zip.append(contentsOf: [UInt8(payload.count), 0, 0, 0]) // uncomp size
        zip.append(contentsOf: [UInt8(name.count), 0, 0, 0])    // name len, extra len
        zip.append(name)
        zip.append(payload)

        let cdOffset = zip.count
        // Central Directory header (46 bytes + name)
        zip.append(contentsOf: [0x50, 0x4B, 0x01, 0x02]) // signature
        zip.append(contentsOf: [20, 0, 20, 0, 0, 0, 0, 0]) // ver made, ver needed, flags, method=0
        zip.append(contentsOf: [0, 0, 0, 0, 0, 0, 0, 0])   // time, date, crc32
        zip.append(contentsOf: [UInt8(payload.count), 0, 0, 0])
        zip.append(contentsOf: [UInt8(payload.count), 0, 0, 0])
        zip.append(contentsOf: [UInt8(name.count), 0, 0, 0, 0, 0]) // name, extra, comment len
        zip.append(contentsOf: [0, 0, 0, 0, 0, 0, 0, 0])           // disk, attrs
        zip.append(contentsOf: [0, 0, 0, 0])                       // local header offset = 0
        zip.append(name)
        let cdSize = zip.count - cdOffset

        // End of Central Directory (22 bytes)
        zip.append(contentsOf: [0x50, 0x4B, 0x05, 0x06])
        zip.append(contentsOf: [0, 0, 0, 0, 1, 0, 1, 0])
        zip.append(contentsOf: [UInt8(cdSize), 0, 0, 0])
        zip.append(contentsOf: [UInt8(cdOffset), 0, 0, 0])
        zip.append(contentsOf: [0, 0])

        let reader: ZipRemoteReader.RangeReader = { range in
            zip.subdata(in: Int(range.lowerBound)..<(Int(range.upperBound) + 1))
        }

        let entries = try await ZipRemoteReader.listEntries(fileSize: UInt64(zip.count), readRange: reader)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].name, "hello.txt")

        let extracted = try await ZipRemoteReader.extractEntry(entries[0], fileSize: UInt64(zip.count), readRange: reader)
        XCTAssertEqual(String(data: extracted, encoding: .utf8), "Qingzhou!")
    }
}
