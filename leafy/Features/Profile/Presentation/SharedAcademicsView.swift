import SwiftUI
import UIKit

private nonisolated enum SharedAcademicKind: String, CaseIterable, Identifiable, Sendable {
    case timetable, grades, exams

    var id: String { rawValue }
    var title: String {
        switch self {
        case .timetable: "课表"
        case .grades: "成绩"
        case .exams: "考试"
        }
    }
}

private nonisolated struct SharedAcademicClient {
    struct Empty: Encodable, Sendable {}

    struct Challenge: Decodable, Identifiable, Sendable {
        var id: UUID { challengeId }
        let challengeId: UUID
        let expiresAt: Double
        let image: Data
    }

    struct Verification: Encodable, Sendable {
        let challengeId: UUID
        let account: String
        let password: String
        let captcha: String
        let semesterId: String
    }

    struct Record: Decodable, Identifiable, Sendable {
        let id: String
        let courseName: String?
        let teacher: String?
        let location: String?
        let room: String?
        let name: String?
        let date: String?
        let start: String?
        let end: String?
        let score: String?
        let credit: Double?
        let dayOfWeek: Int?
        let duration: [Int]?
    }

    struct Snapshot: Decodable, Sendable {
        let semesterId: String
        let syncedAt: Double
        let courses: [Record]?
        let records: [Record]?
        var updatedAt: Date { Date(timeIntervalSince1970: syncedAt / 1_000) }
        var entries: [Record] { courses ?? records ?? [] }
    }

    struct Envelope: Decodable, Sendable {
        let snapshot: Snapshot?
    }

    let backend: MyLeafyBackendClient

    func challenge() async throws -> Challenge {
        try await backend.request("/v1/academics/verification/challenge", body: Empty())
    }

    func verify(_ input: Verification) async throws -> Snapshot {
        try await backend.request("/v1/academics/verification", body: input)
    }

    func snapshot(_ kind: SharedAcademicKind, semester: String, refresh: Bool) async throws -> Snapshot? {
        let path = "/v1/academics/\(kind.rawValue)/\(semester)"
        let result: Envelope = if refresh {
            try await backend.request(path + "/refresh", body: Empty())
        } else {
            try await backend.get(path)
        }
        guard result.snapshot?.semesterId == semester || result.snapshot == nil else {
            throw URLError(.cannotDecodeContentData)
        }
        return result.snapshot
    }
}

struct SharedAcademicsView: View {
    let account: String
    let semester: String
    @State private var kind = SharedAcademicKind.timetable
    @State private var snapshots: [SharedAcademicKind: SharedAcademicClient.Snapshot] = [:]
    @State private var challenge: SharedAcademicClient.Challenge?
    @State private var requiresVerification = false
    @State private var busy = false
    @State private var message = ""

    var body: some View {
        List {
            Section {
                Picker("教务数据", selection: $kind) {
                    ForEach(SharedAcademicKind.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(busy)
                LabeledContent("学期", value: semester)
                if let snapshot = snapshots[kind] {
                    LabeledContent("最后更新", value: snapshot.updatedAt.formatted(date: .abbreviated, time: .shortened))
                }
                Button(requiresVerification ? "验证教务身份" : "刷新教务数据") {
                    Task { await load(kind, refresh: true) }
                }
                .disabled(busy)
                if busy { ProgressView() }
                if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
            }
            if let snapshot = snapshots[kind] {
                Section(kind.title) {
                    if snapshot.entries.isEmpty { Text("教务暂无记录").foregroundStyle(.secondary) }
                    ForEach(snapshot.entries) { record in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(record.courseName ?? record.name ?? "")
                            Text(detail(for: record)).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("公共教务")
        .task(id: kind) { await load(kind, refresh: false) }
        .refreshable { await load(kind, refresh: true) }
        .sheet(item: $challenge) { item in
            SharedAcademicVerificationSheet(challenge: item, submit: verify)
        }
    }

    private func detail(for record: SharedAcademicClient.Record) -> String {
        let credit = record.credit?.formatted().appending(" 学分")
        let time: String?
        if let day = record.dayOfWeek, let duration = record.duration {
            time = "周\(day) · " + duration.map(String.init).joined(separator: "、") + " 节"
        } else {
            time = [record.date, record.start, record.end].compactMap { $0 }.joined(separator: " ")
        }
        return [time, record.score, credit, record.teacher, record.location, record.room]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func load(_ selected: SharedAcademicKind, refresh: Bool) async {
        guard !busy else { return }
        busy = true
        message = ""
        defer { busy = false }
        do {
            let client = SharedAcademicClient(backend: try MyLeafyBackendEnvironment.client())
            if refresh && requiresVerification {
                challenge = try await client.challenge()
            } else {
                let snapshot = try await client.snapshot(selected, semester: semester, refresh: refresh)
                try Task.checkCancellation()
                snapshots[selected] = snapshot
                requiresVerification = false
                if snapshot == nil { message = "所选学期暂无共享数据，可手动刷新。" }
            }
        } catch is CancellationError {
            return
        } catch let error as MyLeafyBackendError where error.code == "school_verification_required" {
            requiresVerification = true
            message = error.localizedDescription
        } catch {
            message = error.localizedDescription
        }
    }

    private func verify(_ item: SharedAcademicClient.Challenge, password: String, captcha: String) async throws {
        let client = SharedAcademicClient(backend: try MyLeafyBackendEnvironment.client())
        let selected = kind
        snapshots[.timetable] = try await client.verify(.init(
            challengeId: item.id, account: account, password: password, captcha: captcha, semesterId: semester
        ))
        requiresVerification = false
        message = ""
        if selected != .timetable { await load(selected, refresh: true) }
    }
}

private struct SharedAcademicVerificationSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var challenge: SharedAcademicClient.Challenge
    let submit: (SharedAcademicClient.Challenge, String, String) async throws -> Void
    @State private var password = ""
    @State private var captcha = ""
    @State private var busy = false
    @State private var message = ""

    init(
        challenge: SharedAcademicClient.Challenge,
        submit: @escaping (SharedAcademicClient.Challenge, String, String) async throws -> Void
    ) {
        _challenge = State(initialValue: challenge)
        self.submit = submit
    }

    var body: some View {
        NavigationStack {
            Form {
                SecureField("教务密码", text: $password)
                if let image = UIImage(data: challenge.image) {
                    Image(uiImage: image).accessibilityLabel("教务验证码")
                }
                TextField("四位验证码", text: $captcha).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("重新获取验证码") { Task { await reload() } }
                    .disabled(busy)
                if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
            }
            .navigationTitle("教务身份验证")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.disabled(busy) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确认") { Task { await confirm() } }.disabled(busy || password.isEmpty || captcha.count != 4)
                }
            }
        }
    }

    private func reload() async {
        busy = true
        defer { busy = false }
        do {
            challenge = try await SharedAcademicClient(backend: MyLeafyBackendEnvironment.client()).challenge()
            captcha = ""
            message = ""
        } catch { message = error.localizedDescription }
    }

    private func confirm() async {
        guard Date().timeIntervalSince1970 * 1_000 < challenge.expiresAt else {
            message = "验证码已过期，请重新获取。"
            return
        }
        busy = true
        defer { busy = false }
        do {
            try await submit(challenge, password, captcha)
            dismiss()
        } catch { message = error.localizedDescription }
    }
}
