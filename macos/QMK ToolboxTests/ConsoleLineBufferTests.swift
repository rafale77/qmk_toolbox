import XCTest
@testable import QMK_Toolbox

final class ConsoleLineBufferTests: XCTestCase {
    private func report(_ string: String, padding: Int = 0) -> Data {
        var data = Data(string.utf8)
        data.append(contentsOf: repeatElement(0, count: padding))
        return data
    }

    func testSingleLine() {
        var buffer = ConsoleLineBuffer()
        XCTAssertEqual(buffer.append(report("hello\n")), ["hello"])
    }

    func testLineSplitAcrossReports() {
        var buffer = ConsoleLineBuffer()
        XCTAssertEqual(buffer.append(report("hel")), [])
        XCTAssertEqual(buffer.append(report("lo\n")), ["hello"])
    }

    func testMultipleLinesInOneReport() {
        var buffer = ConsoleLineBuffer()
        XCTAssertEqual(buffer.append(report("one\ntwo\nthree\n")), ["one", "two", "three"])
    }

    func testTrailingPartialLineIsHeld() {
        var buffer = ConsoleLineBuffer()
        XCTAssertEqual(buffer.append(report("one\ntw")), ["one"])
        XCTAssertEqual(buffer.append(report("o\n")), ["two"])
    }

    func testNULPaddingTerminatesReport() {
        var buffer = ConsoleLineBuffer()
        // Bytes after the first NUL belong to padding, not the line.
        XCTAssertEqual(buffer.append(report("hi\n", padding: 8)), ["hi"])
        XCTAssertEqual(buffer.append(Data([0x61, 0, 0x62, 0x0A])), [])
        XCTAssertEqual(buffer.append(report("b\n")), ["ab"])
    }

    func testEmptyReportProducesNoLines() {
        var buffer = ConsoleLineBuffer()
        XCTAssertEqual(buffer.append(Data()), [])
        XCTAssertEqual(buffer.append(Data([0, 0, 0])), [])
    }

    func testUTF8SequenceSplitAcrossReports() {
        var buffer = ConsoleLineBuffer()
        // First half of "é" (U+00E9) arrives without a newline: no line yet.
        XCTAssertEqual(buffer.append(Data([0xC3])), [])
        // The second half plus the newline decodes as one character.
        XCTAssertEqual(buffer.append(Data([0xA9, 0x0A])), ["\u{e9}"])
    }

    func testInvalidUTF8BeforeNewlineIsHeldNotLossy() {
        var buffer = ConsoleLineBuffer()
        // 0xFF is never valid UTF-8, so the bytes stay queued instead of
        // being decoded lossily or dropped.
        XCTAssertEqual(buffer.append(Data([0xFF, 0x0A])), [])
        XCTAssertEqual(buffer.append(report("ok\n")), [])
    }
}
