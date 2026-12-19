import Foundation
import XCTest
@testable import Leafy

@MainActor
final class NativeTimetableClientTests: XCTestCase {
    func testCampusProbeRequiresTheSelectedSchoolAndDoesNotSendCookies() async throws {
        let manager = SchoolNetworkManager.shared
        let original = manager.persistedCookieValues
        func reachable(_ portal: SchoolPortal, _ body: String, status: Int = 200,
                       redirected: Bool = false) async throws -> Bool {
            try await manager.campusPortalIsReachable(portal) { request in
                XCTAssertFalse(request.allowsCellularAccess)
                XCTAssertFalse(request.httpShouldHandleCookies)
                XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
                XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
                XCTAssertNil(request.httpBody)
                XCTAssertLessThanOrEqual(request.timeoutInterval, 1.5)
                let url = redirected ? URL(string: "https://example.invalid/")! : request.url!
                let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
                                               headerFields: ["Set-Cookie": "JSESSIONID=unused"])!
                return (Data(body.utf8), response)
            }
        }

        let undergraduate = try await reachable(.undergraduate, "sample#1234")
        let graduate = try await reachable(.graduate, "<input id='pubkey' value='key'><form action='stulogin_do'>")
        let wrongPortal = try await reachable(.graduate, "sample#1234")
        let captive = try await reachable(.undergraduate, "<html>Wi-Fi 登录</html>")
        let unavailable = try await reachable(.undergraduate, "sample#1234", status: 503)
        let redirected = try await reachable(.undergraduate, "sample#1234", redirected: true)
        let timedOut = try await manager.campusPortalIsReachable(.undergraduate) { _ in throw URLError(.timedOut) }
        XCTAssertTrue(undergraduate)
        XCTAssertTrue(graduate)
        XCTAssertFalse(wrongPortal || captive || unavailable || redirected || timedOut)
        XCTAssertEqual(manager.persistedCookieValues, original)
    }

    func testCancelledCampusProbeDoesNotChangeRoute() async {
        do {
            _ = try await SchoolNetworkManager.shared.campusPortalIsReachable(.graduate) { _ in
                throw URLError(.cancelled)
            }
            XCTFail("A cancelled operation must not contact another service")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
    }

    func testSchoolDocumentsRequireMatchingAccountPortalAndKind() throws {
        for kind in [NativeTimetableClient.Resource.grades, .ranking, .exams, .plan, .program, .classrooms] {
            let value = NativeTimetableClient.SchoolDocument(
                portal: "undergraduate", account: "TEST123", kind: kind.rawValue, document: "<table></table>"
            )
            XCTAssertEqual(try value.checked(for: kind, account: "test123"), "<table></table>")
            XCTAssertThrowsError(try value.checked(for: kind, account: "other"))
            XCTAssertThrowsError(try value.checked(for: kind == .grades ? .plan : .grades, account: "TEST123"))
        }
        for (portal, html) in [("graduate", "<table></table>"), ("undergraduate", "  ")] {
            let value = NativeTimetableClient.SchoolDocument(
                portal: portal, account: "TEST123", kind: "grades", document: html
            )
            XCTAssertThrowsError(try value.checked(for: .grades, account: "TEST123"))
        }
    }

    func testDirectConnectionOnlyForRoutingFailures() {
        for code in ["school_portal_disabled", "school_bridge_offline"] {
            XCTAssertTrue(NativeTimetableClient.canUseDirectConnection(
                MyLeafyBackendError(status: 503, code: code, message: "", requestID: nil)
            ))
        }
        for code in ["school_unreachable", "school_busy", "school_verification_required",
                     "school_account_locked", "school_credentials_invalid", "school_captcha_invalid"] {
            XCTAssertFalse(NativeTimetableClient.canUseDirectConnection(
                MyLeafyBackendError(status: 503, code: code, message: "", requestID: nil)
            ))
        }
        XCTAssertTrue(NativeTimetableClient.canUseDirectConnection(URLError(.cannotConnectToHost)))
        XCTAssertFalse(NativeTimetableClient.canUseDirectConnection(URLError(.cancelled)))
        XCTAssertFalse(NativeTimetableClient.canUseDirectConnection(URLError(.serverCertificateUntrusted)))
    }

    func testUndergraduateSnapshotChecksScopeAndSemester() async throws {
        let record = ParsedCourseRecord(courseName: "测试课程", teacher: "", classInfo: "", room: "",
                                        location: "", dayOfWeek: 3, weeks: [1, 2], duration: [1, 2])
        func reply(_ term: String, _ records: [ParsedCourseRecord]) -> NativeTimetableClient.Timetable {
            .init(account: "TEST123", portal: "undergraduate", snapshot: .init(
                semesterId: term, result: "records", courses: records, document: nil
            ))
        }
        let valid = reply("2026-2027-1", [record])
        let document = try valid.checkedDocument(account: "test123", portal: .undergraduate)
        let records = try await document.parsedRecords()
        XCTAssertEqual(records.first?.courseName, "测试课程")
        XCTAssertEqual(document.sourceSemesterID, "2026-2027-1")
        XCTAssertThrowsError(try valid.checkedDocument(account: "other", portal: .undergraduate))
        XCTAssertThrowsError(try valid.checkedDocument(account: "test123", portal: .graduate))
        XCTAssertThrowsError(try reply("", [record]).checkedDocument(account: "test123", portal: .undergraduate))
        XCTAssertThrowsError(try reply("2026-2027-1", []).checkedDocument(account: "test123", portal: .undergraduate))
    }

    func testGraduateDocumentUsesExistingParser() async throws {
        let valid = NativeTimetableClient.Timetable(account: "TEST123", portal: "graduate", snapshot: .init(
            semesterId: "47", result: nil, courses: nil,
            document: #"{"rows":[{"mc":"1-2","z1":"测试课[1-2周]教师[一教]"}]}"#
        ))
        let document = try valid.checkedDocument(account: "test123", portal: .graduate)
        let records = try await document.parsedRecords()
        XCTAssertEqual(document.sourceSemesterID, "47")
        XCTAssertEqual(records.first?.courseName, "测试课")
    }
}
