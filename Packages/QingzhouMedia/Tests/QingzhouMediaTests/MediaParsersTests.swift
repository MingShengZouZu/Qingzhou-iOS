import XCTest
@testable import QingzhouMedia

final class MediaParsersTests: XCTestCase {
    func testSrtAndAssSubtitleParsing() {
        let srt = """
        1
        00:00:01,500 --> 00:00:04,000
        <i>Hello</i> Qingzhou!

        2
        00:00:05,000 --> 00:00:08,250
        第二行字幕
        """
        let cues = SubtitleParser.parse(data: Data(srt.utf8), fileExtension: "srt")
        XCTAssertEqual(cues.count, 2)
        XCTAssertEqual(SubtitleParser.activeCue(in: cues, at: 2.0)?.text, "Hello Qingzhou!")
        XCTAssertNil(SubtitleParser.activeCue(in: cues, at: 4.5))

        let ass = """
        [Events]
        Dialogue: 0,0:00:10.00,0:00:15.50,Default,,0,0,0,,{\\pos(100,200)}轻舟已过\\N万重山
        """
        let assCues = SubtitleParser.parse(data: Data(ass.utf8), fileExtension: "ass")
        XCTAssertEqual(assCues.first?.text, "轻舟已过\n万重山")
    }

    func testLrcParsingAndBinarySearch() {
        let lrc = """
        [00:02.50][00:10.00]副歌歌词
        [00:05.20]中间一句
        """
        let lines = LrcParser.parse(text: lrc)
        XCTAssertEqual(lines.count, 3)
        XCTAssertEqual(LrcParser.activeIndex(in: lines, at: 6.0), 1)
        XCTAssertEqual(lines[1].text, "中间一句")
    }
}
