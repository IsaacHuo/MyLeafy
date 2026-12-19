import Foundation
import UIKit

nonisolated enum NativeTimetableClient {
    static let path = "/v1/academics/native/timetable"

    struct Input: Encodable, Sendable {
        let operation: String
        let portal: String
        var account: String?
        var challengeId: String?
        var password: String?
        var captcha: String?
        var kind: String?
        var semesterId: String?
        var week: Int?
        var weekday: Int?
        var start: Int?
        var end: Int?
        var candidate: Int?
    }

    enum Resource: String, Sendable {
        case grades, ranking, exams, plan, program, classrooms
    }

    struct SchoolDocument: Decodable, Sendable {
        let portal: String
        let account: String
        let kind: String
        let document: String

        func checked(for expected: Resource, account expectedAccount: String) throws -> String {
            guard portal == "undergraduate", account == expectedAccount.uppercased(), kind == expected.rawValue,
                  !document.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw SchoolNetworkError.featureUnavailable("无法确认教务数据的身份或类型，已保留原有缓存。")
            }
            return document
        }
    }

    struct Challenge: Decodable, Sendable {
        let challengeId: String
        let image: Data
        let publicKey: String?
        var key: String { "myleafy:" + challengeId }
    }

    struct Verified: Decodable, Sendable {
        let portal: String
        let account: String
        let displayName: String
    }

    struct Timetable: Decodable, Sendable {
        struct Snapshot: Decodable, Sendable {
            let semesterId: String
            let result: String?
            let courses: [ParsedCourseRecord]?
            let document: String?
        }

        let account: String
        let portal: String
        let snapshot: Snapshot

        func checkedDocument(account expected: String,
                             portal expectedPortal: SchoolPortal) throws -> FetchedTimetableDocument {
            let failure = SchoolNetworkError.timetableDataUnavailable("无法确认课表身份或学期，已保留原课表。")
            guard account == expected.uppercased(), portal == expectedPortal.rawValue else { throw failure }
            let semester = snapshot.semesterId
            switch expectedPortal {
            case .undergraduate:
                guard semester.range(of: #"^\d{4}-\d{4}-[12]$"#, options: .regularExpression) != nil,
                      snapshot.result == "records", let records = snapshot.courses, !records.isEmpty,
                      records.allSatisfy({ course in
                          !course.courseName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                              (1 ... 7).contains(course.dayOfWeek) && !course.weeks.isEmpty &&
                              course.weeks.allSatisfy { (1 ... 53).contains($0) } && !course.duration.isEmpty &&
                              course.duration.allSatisfy { (1 ... 24).contains($0) }
                      }) else { throw failure }
                return FetchedTimetableDocument(html: "", sourceSemesterID: semester, records: records)
            case .graduate:
                guard semester.range(of: #"^[A-Za-z0-9_-]{1,32}$"#, options: .regularExpression) != nil,
                      let document = snapshot.document, document.hasPrefix("{") else { throw failure }
                return FetchedTimetableDocument(html: document, sourceSemesterID: semester)
            }
        }
    }

    static func canUseDirectConnection(_ error: Error) -> Bool {
        if let failure = error as? MyLeafyBackendError {
            return ["school_bridge_offline", "school_portal_disabled"].contains(failure.code)
                || (failure.status == 404 && failure.code == "not_found")
        }
        guard let urlError = error as? URLError else { return false }
        return [.cannotConnectToHost, .cannotFindHost, .dnsLookupFailed, .notConnectedToInternet,
                .networkConnectionLost, .timedOut].contains(urlError.code)
    }

    static func request<T: Decodable & Sendable>(_ input: Input) async throws -> T {
        let path = input.operation == "document" ? "/v1/academics/native/document" : Self.path
        let client = try MyLeafyBackendEnvironment.client()
        try await client.establishSession()
        do {
            return try await client.request(path, body: input)
        } catch let error as MyLeafyBackendError
            where error.code == "unauthenticated" && input.operation == "challenge" {
            try await client.establishSession()
            return try await client.request(path, body: input)
        }
    }
}

private final class CampusProbeDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

extension SchoolNetworkManager {
    // Never share the probe's response cookies with a signed-in school session.
    func campusPortalIsReachable(
        _ portal: SchoolPortal,
        load: ((URLRequest) async throws -> (Data, URLResponse))? = nil
    ) async throws -> Bool {
        let endpoint = portal == .undergraduate
            ? URL(string: "\(baseURL)/Logon.do?method=logon&flag=sess")
            : graduateURL(path: "/home/stulogin")
        guard let endpoint else { return false }
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 1.5)
        request.allowsCellularAccess = false
        request.httpShouldHandleCookies = false
        let scope = CampusOperationScope()
        do {
            let result: (Data, URLResponse)
            if let load {
                result = try await load(request)
            } else {
                guard !AppRuntimeEnvironment.isRunningUnitTests else { return false }
                let configuration = URLSessionConfiguration.ephemeral
                configuration.httpCookieStorage = nil
                configuration.urlCredentialStorage = nil
                configuration.urlCache = nil
                configuration.timeoutIntervalForResource = 1.5
                let probe = URLSession(
                    configuration: configuration,
                    delegate: CampusProbeDelegate(),
                    delegateQueue: nil
                )
                defer { probe.invalidateAndCancel() }
                result = try await probe.data(for: request)
            }
            try scope.check()
            guard let response = result.1 as? HTTPURLResponse, response.url == endpoint,
                  response.statusCode == 200, result.0.count <= 512 * 1024 else { return false }
            switch portal {
            case .undergraduate:
                guard result.0.count <= 4096 else { return false }
                _ = try undergraduateLoginKey(from: result.0, response: response)
            case .graduate:
                let html = try decodedHTML(from: result.0)
                guard html.contains("stulogin_do") || html.contains("verificationcode") else { return false }
                _ = try extractGraduatePublicKey(from: html)
            }
            return true
        } catch {
            if scope.wasCancelled(error) { throw CancellationError() }
            return false
        }
    }

    func remoteChallenge(for portal: SchoolPortal) async throws -> SchoolCaptchaChallenge? {
        guard !ReviewDemoMode.isEnabled, !AppRuntimeEnvironment.isRunningUnitTests else { return nil }
        pendingRemoteLogin = nil
        let scope = CampusOperationScope()
        if try await campusPortalIsReachable(portal) { return nil }
        try scope.check()
        do {
            let result: NativeTimetableClient.Challenge = try await NativeTimetableClient.request(
                .init(operation: "challenge", portal: portal.rawValue)
            )
            try scope.check()
            guard UUID(uuidString: result.challengeId) != nil, let image = UIImage(data: result.image),
                  portal != .graduate || result.publicKey?.isEmpty == false else {
                throw SchoolNetworkError.loginUnavailable("无法读取教务验证信息，请刷新。")
            }
            pendingRemoteLogin = (portal, result)
            return SchoolCaptchaChallenge(portal: portal, key: result.key, image: image, credential: nil)
        } catch where NativeTimetableClient.canUseDirectConnection(error) {
            try scope.check()
            return nil
        }
    }

    func submitRemoteLogin(account: String, password: String, captcha: String, key: String,
                           portal: SchoolPortal) async throws -> Bool {
        guard let pending = pendingRemoteLogin, pending.portal == portal, pending.challenge.key == key else {
            throw SchoolNetworkError.loginUnavailable("验证信息已过期，请刷新验证码。")
        }
        pendingRemoteLogin = nil
        let scope = CampusOperationScope()
        let trimmed = account.trimmingCharacters(in: .whitespacesAndNewlines)
        let submitted = portal == .graduate
            ? try encryptGraduatePassword(password, publicKeyPEM: pending.challenge.publicKey ?? "")
            : password
        let result: NativeTimetableClient.Verified = try await NativeTimetableClient.request(
            .init(operation: "verify", portal: portal.rawValue, account: trimmed,
                  challengeId: pending.challenge.challengeId, password: submitted, captcha: captcha)
        )
        try scope.check()
        guard result.account == trimmed.uppercased(), result.portal == portal.rawValue else {
            throw SchoolNetworkError.loginFailed("返回的教务身份不一致，请重新登录。")
        }
        if currentPortal != portal || authenticatedEduID?.uppercased() != result.account {
            clearPersistedCookies()
            lastLandingURLString = nil
        }
        currentPortal = portal
        persistAuthenticatedIdentity(eduID: result.account, displayName: result.displayName)
        isLoggedIn = true
        return true
    }

    func remoteTimetable() async throws -> FetchedTimetableDocument? {
        try await routedSchoolRead { account, portal in
            let result: NativeTimetableClient.Timetable = try await NativeTimetableClient.request(
                .init(operation: "refresh", portal: portal.rawValue, account: account)
            )
            return try result.checkedDocument(account: account, portal: portal)
        }
    }

    func remoteAcademicDocument(
        _ resource: NativeTimetableClient.Resource, semester: String? = nil, week: Int? = nil,
        weekday: Int? = nil, start: Int? = nil, end: Int? = nil
    ) async throws -> String? {
        try await routedSchoolRead { account, portal in
            guard portal == .undergraduate else { throw SchoolNetworkError.featureUnavailable("仅支持本科教务。") }
            func read(_ kind: NativeTimetableClient.Resource, candidate: Int? = nil) async throws -> String {
                try Task.checkCancellation()
                let result: NativeTimetableClient.SchoolDocument = try await NativeTimetableClient.request(
                    .init(operation: "document", portal: portal.rawValue, account: account,
                          kind: kind.rawValue, semesterId: semester, week: week, weekday: weekday,
                          start: start, end: end, candidate: candidate)
                )
                return try result.checked(for: kind, account: account)
            }

            let first = try await read(resource == .ranking ? .grades : resource)
            switch resource {
            case .ranking:
                if (try? HTMLParser.parseGradeRankings(html: first)) != nil { return first }
            case .exams:
                if self.isExamSchedulePage(first) { return first }
            default:
                return first
            }
            // Match the fixed alternate pages used by the direct school connector.
            for index in 0 ..< (resource == .ranking ? 5 : 4) {
                do {
                    let html = try await read(resource, candidate: index)
                    if resource == .ranking {
                        if (try? HTMLParser.parseGradeRankings(html: html)) != nil { return html }
                    } else if self.isExamSchedulePage(html) { return html }
                } catch let error as MyLeafyBackendError where error.code == "school_response_invalid" {
                    continue
                }
            }
            throw SchoolNetworkError.featureUnavailable(resource == .ranking ? "教务暂未开放成绩排名。" : "考试安排页面未返回可解析的数据。")
        }
    }

    private func routedSchoolRead<T>(_ read: (String, SchoolPortal) async throws -> T) async throws -> T? {
        guard !AppRuntimeEnvironment.isRunningUnitTests, ActiveCampusContext.descriptor.id == .bjfu,
              let account = authenticatedEduID, !account.isEmpty else { return nil }
        let scope = CampusOperationScope()
        let portal = currentPortal
        if try await campusPortalIsReachable(portal) { return nil }
        try scope.check()
        do {
            let value = try await read(account, portal)
            try scope.check()
            return value
        } catch where NativeTimetableClient.canUseDirectConnection(error) {
            try scope.check()
            return nil
        } catch let failure as MyLeafyBackendError
            where ["school_verification_required", "unauthenticated"].contains(failure.code) {
            try scope.check()
            throw SchoolNetworkError.sessionExpired
        }
    }
}
