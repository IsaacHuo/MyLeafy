import XCTest
@testable import Leafy

@MainActor
final class TimetableUnpublishedTermTests: XCTestCase {
    private func emptyTermHTML() throws -> String {
        try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/timetable_unpublished_term.html"), encoding: .utf8)
    }

    func testSchoolUnpublishedTermIsVerifiedEmpty() throws {
        guard case .verifiedEmpty = try HTMLParser.parseTimetableResult(html: emptyTermHTML()) else {
            return XCTFail("School's complete unpublished-term structure is a verified empty response")
        }
    }

    func testIncompleteOrNonemptyUnpublishedTermRemainsAnError() throws {
        let html = try emptyTermHTML()
        let variants = [
            html.replacingOccurrences(of: "星期一", with: "未知列"),
            html.replacingOccurrences(of: "colspan=\"7\"", with: "colspan=\"6\""),
            html.replacingOccurrences(of: "colspan=\"7\"", with: "colspan=\"7\" rowspan=\"2\""),
            html.replacingOccurrences(of: "style=\"color: red;\"></td>", with: "style=\"color: red;\">未解析课程</td>"),
            html.replacingOccurrences(
                of: "style=\"color: red;\"></td>",
                with: "style=\"color: red;\"><div class=\"kbcontent\"></div></td>"
            ),
            html.replacingOccurrences(
                of: "<td colspan=\"7\"",
                with: "<td colspan=\"7\" data-test=\"extra\"></td><td colspan=\"7\""
            ),
            "<table id='kbtable'><tr><th></th>"
                + ["一", "二", "三", "四", "五", "六", "日"].map { "<th>星期\($0)</th>" }.joined()
                + "</tr></table>"
        ]
        for variant in variants {
            XCTAssertThrowsError(try HTMLParser.parseTimetableResult(html: variant))
        }
    }

    func testLatestEmptyTermContinuesToCurrentTermWithCourses() async throws {
        ReviewDemoMode.disable()
        let empty = try emptyTermHTML()
        let current = currentTermHTML()
        var requestedTerms: [String] = []
        let manager = SchoolNetworkManager(requestLoader: { request in
            let term = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?
                .first { $0.name == "xnxq01id" }?.value ?? "default"
            requestedTerms.append(term)
            let html = term == "2026-2027-2" ? empty : current
            return (Data(html.utf8), HTTPURLResponse(url: request.url!, statusCode: 200,
                                                     httpVersion: nil, headerFields: nil)!)
        })
        manager.currentPortal = .undergraduate
        manager.isLoggedIn = true
        defer { manager.isLoggedIn = false }

        let document = try await manager.fetchTimetable()
        let records = try await TimetableRefreshUseCase.parseRecords(html: document.html)
        XCTAssertEqual(requestedTerms, ["default", "2026-2027-2"])
        XCTAssertEqual(document.sourceSemesterID, "2026-2027-1")
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(records.first?.dayOfWeek, 2)
        XCTAssertEqual(records.first?.duration, [3, 4])
        XCTAssertEqual(records.first?.weeks, [2, 3, 4])
    }

    func testMalformedNewerTermDoesNotSilentlyFallBackToOlderCourses() async throws {
        ReviewDemoMode.disable()
        let invalid = try emptyTermHTML().replacingOccurrences(of: "colspan=\"7\"", with: "colspan=\"6\"")
        let current = currentTermHTML()
        let manager = SchoolNetworkManager(requestLoader: { request in
            let isFuture = request.url!.query?.contains("2026-2027-2") == true
            return (Data((isFuture ? invalid : current).utf8), HTTPURLResponse(url: request.url!, statusCode: 200,
                                                                               httpVersion: nil, headerFields: nil)!)
        })
        manager.currentPortal = .undergraduate
        manager.isLoggedIn = true
        defer { manager.isLoggedIn = false }
        do {
            _ = try await manager.fetchTimetable()
            XCTFail("Malformed newer-term response must remain visible")
        } catch {
            guard case HTMLParserError.tableRowsUnparseable("课表") = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    private func currentTermHTML() -> String {
        let table = TimetableTeacherParserFixtures.completeTableHTML(entries: [
            .init(courseName: "课程甲", teacher: "教师甲", weeks: "2-4周", dayOfWeek: 2, periodIndex: 2, room: "二教101")
        ])
        return table.replacingOccurrences(of: "<body>", with: """
        <body><select name="xnxq01id"><option value="2026-2027-2">下学期</option>
        <option value="2026-2027-1" selected>本学期</option></select>
        """)
    }
}
