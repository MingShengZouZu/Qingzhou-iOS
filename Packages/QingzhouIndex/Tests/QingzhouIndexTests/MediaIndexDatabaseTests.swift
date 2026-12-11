import XCTest
@testable import QingzhouIndex
import QingzhouCore

final class MediaIndexDatabaseTests: XCTestCase {
    func testFts5SearchAndRecentFiles() {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("qz_test_\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let db = MediaIndexDatabase(databaseURL: tempURL)
        let r1 = IndexedFileRecord(
            serverId: "srv1",
            serverName: "客厅NAS",
            shareName: "Media",
            path: "Movies\\星际穿越.mkv",
            name: "星际穿越.mkv",
            size: 10_000_000,
            lastModifiedMillis: 1_700_000_000_000
        )
        let r2 = IndexedFileRecord(
            serverId: "srv1",
            serverName: "客厅NAS",
            shareName: "Docs",
            path: "Notes\\QingzhouDesign.pdf",
            name: "QingzhouDesign.pdf",
            size: 2048,
            lastModifiedMillis: 1_700_000_100_000
        )

        db.upsertIndexedBatch([r1, r2])
        db.upsertRecent(r2)

        let englishHits = db.search(query: "Qingzhou")
        XCTAssertEqual(englishHits.map(\.name), ["QingzhouDesign.pdf"])

        let chineseHits = db.search(query: "星际")
        XCTAssertEqual(chineseHits.map(\.name), ["星际穿越.mkv"])

        let recent = db.loadRecent(limit: 10)
        XCTAssertEqual(recent.first?.name, "QingzhouDesign.pdf")
    }
}
