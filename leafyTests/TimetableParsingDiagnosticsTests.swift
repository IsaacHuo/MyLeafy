import SwiftSoup
import XCTest
@testable import Leafy

final class TimetableParsingDiagnosticsTests: XCTestCase {
    func testStructuralSnapshotPreservesPlacementWithoutPersonalContent() throws {
        let document = try SwiftSoup.parse("""
        <table id="kbtable" data-token="secret-token"><tr><th></th><th>星期一</th></tr>
        <tr><th>12节</th><td colspan="2"><input value="secret-password">
        <div class="kbcontent" id="student-secret">私人课程<br><font title="老师">私人教师</font><br>
        <font title="周次(节次)">1-8(周)</font><br><font title="教室">私人教室</font></div></td></tr>
        </table>
        """)
        let shape = try TimetableParsingDiagnostics.structure(of: XCTUnwrap(document.select("#kbtable").first()))
        let data = try JSONSerialization.data(withJSONObject: shape, options: [.sortedKeys])
        let text = try XCTUnwrap(String(data: data, encoding: .utf8))
        for forbidden in ["secret", "私人", "老师", "教室", "password", "token"] {
            XCTAssertFalse(text.contains(forbidden), forbidden)
        }
        XCTAssertEqual(shape.count, 2)
        XCTAssertEqual(shape[1][0]["label"] as? String, "12节")
        XCTAssertEqual(shape[1][1]["colspan"] as? String, "2")
        let details = try XCTUnwrap(shape[1][1]["details"] as? [[String: Any]])
        XCTAssertEqual(details.first?["weekTokens"] as? [String], ["1-8(周)"])
    }

    func testUnexpectedLabelsAndWeekFieldsAreRedacted() throws {
        let document = try SwiftSoup.parse("""
        <table><tr><th>student@example.com</th><td><div class="kbcontent">
        <font title="周次">13800138000周</font><font title="周次">session=private</font>
        </div></td></tr></table>
        """)
        let shape = try TimetableParsingDiagnostics.structure(of: XCTUnwrap(document.select("table").first()))
        let text = String(decoding: try JSONSerialization.data(withJSONObject: shape), as: UTF8.self)
        XCTAssertFalse(text.contains("student@example.com"))
        XCTAssertFalse(text.contains("13800138000"))
        XCTAssertFalse(text.contains("session=private"))
        XCTAssertTrue(text.contains("[redacted]"))
    }
}
