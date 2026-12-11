import XCTest
@testable import QingzhouCore

final class QingzhouCoreTests: XCTestCase {
    func testPathNormalizationAndBreadcrumbs() {
        XCTAssertEqual(SmbPathUtils.normalize("/Movies/2026/"), "Movies\\2026")
        XCTAssertEqual(SmbPathUtils.join("Movies", "SciFi/Dune.mkv"), "Movies\\SciFi\\Dune.mkv")
        XCTAssertEqual(SmbPathUtils.parent(of: "Movies\\SciFi\\Dune.mkv"), "Movies\\SciFi")

        let crumbs = SmbPathUtils.breadcrumbs(for: "Movies/SciFi")
        XCTAssertEqual(crumbs.map(\.label), ["根目录", "Movies", "SciFi"])
        XCTAssertEqual(crumbs.last?.path, "Movies\\SciFi")
    }

    func testFileCategoryDetection() {
        let video = SmbFileItem(name: "demo.mkv", path: "demo.mkv", isDirectory: false, size: 1024, lastModifiedMillis: 0)
        XCTAssertEqual(video.category, .video)

        let office = SmbFileItem(name: "report.xlsx", path: "report.xlsx", isDirectory: false, size: 2048, lastModifiedMillis: 0)
        XCTAssertEqual(office.category, .document)
        XCTAssertEqual(office.officeKind, .excel)

        let archive = SmbFileItem(name: "bundle.7z", path: "bundle.7z", isDirectory: false, size: 4096, lastModifiedMillis: 0)
        XCTAssertEqual(archive.category, .archive)
    }

    func testFormatSizeAndSpeed() {
        XCTAssertEqual(SmbPathUtils.formatSize(512), "512 B")
        XCTAssertEqual(SmbPathUtils.formatSize(1024 * 1024), "1.0 MB")
        XCTAssertEqual(SmbPathUtils.formatSpeed(2 * 1024 * 1024), "2.0 MB/s")
    }

    func testFileListSorterFoldersFirstAndHiddenFilter() {
        let items = [
            SmbFileItem(name: ".DS_Store", path: ".DS_Store", isDirectory: false, size: 10, lastModifiedMillis: 0),
            SmbFileItem(name: "b.txt", path: "b.txt", isDirectory: false, size: 20, lastModifiedMillis: 0),
            SmbFileItem(name: "Alpha", path: "Alpha", isDirectory: true, size: 0, lastModifiedMillis: 0),
        ]
        let sorted = FileListSorter.filterAndSort(items: items, query: "", sort: SortConfig(), showHidden: false)
        XCTAssertEqual(sorted.map(\.name), ["Alpha", "b.txt"])
    }
}
