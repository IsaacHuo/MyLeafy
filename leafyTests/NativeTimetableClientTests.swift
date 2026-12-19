import Foundation
import XCTest
@testable import Leafy

@MainActor
final class NativeTimetableClientTests: XCTestCase {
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
