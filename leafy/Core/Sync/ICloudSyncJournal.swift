import CryptoKit
import Foundation

nonisolated struct ICloudSyncValue: Codable, Equatable, Sendable {
    var key: String
    var payload: Data
    var modifiedAt: Date
    var revision: String = UUID().uuidString
    var deleted = false
    var filePath: String?
    var fileDigest: String?
    var isPersonalText: Bool { [
        "ScheduleMemo/",
        "CourseNote/",
        "CourseOccurrenceNote/",
        "CustomSchedule/",
        "TimetableCellReminder/",
        "ManualExam/"
    ].contains { key.hasPrefix($0) } }
    var isFestival: Bool { key.hasPrefix("preference/festival.") }
    var recordName: String { (isFestival ? "festival-" : "") + Self.digest(Data(key.utf8)) }
    static func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    var isSingleton: Bool { key.hasPrefix("preference/") || key.hasPrefix("settings/") || key.hasPrefix("school/") }
    static func winner(local: Self, remote: Self) -> Self {
        if local.isSingleton,
           local.modifiedAt != remote.modifiedAt { return local.modifiedAt > remote.modifiedAt ? local : remote }
        if local.deleted != remote.deleted { return local.deleted ? local : remote }
        if local.modifiedAt != remote.modifiedAt { return local.modifiedAt > remote.modifiedAt ? local : remote }
        if local.modifiedAt == .distantPast { return remote }
        return local.revision > remote.revision ? local : remote
    }
}

nonisolated struct ICloudSyncJournal: Codable {
    var records: [String: ICloudSyncValue] = [:]
    var pending: Set<String> = []
    var inbox: [String: ICloudSyncValue] = [:]
    var refetch: Set<String> = []
    var systemFields: [String: Data] = [:]
    var engineState: Data?
    var accountID: String?
    var lastSuccess: Date?
    var automaticRetryAt: Date?
    var enabled = false

    // Keep the old top-level dictionaries readable on downgrade. The two zones
    // still checkpoint atomically with the shared CKSyncEngine cursor.
    private var festivalState: FestivalState?
    private struct FestivalState: Codable {
        var records: [String: ICloudSyncValue] = [:]
        var pending: Set<String> = []
        var inbox: [String: ICloudSyncValue] = [:]
        var refetch: Set<String> = []
        var systemFields: [String: Data] = [:]
    }

    static func load(from url: URL) throws -> Self {
        guard FileManager.default.fileExists(atPath: url.path) else { return Self() }
        var result = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
        if let festival = result.festivalState {
            result.records.merge(festival.records) { _, remote in remote }
            result.pending.formUnion(festival.pending)
            result.inbox.merge(festival.inbox) { _, remote in remote }
            result.refetch.formUnion(festival.refetch)
            result.systemFields.merge(festival.systemFields) { _, remote in remote }
            result.festivalState = nil
        }
        return result
    }
    func save(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var disk = self
        var festival = FestivalState()
        for name in ICloudFestivalData.keys {
            let key = "preference/" + name
            festival.records[key] = disk.records.removeValue(forKey: key)
            festival.inbox[key] = disk.inbox.removeValue(forKey: key)
            festival.systemFields[key] = disk.systemFields.removeValue(forKey: key)
            if disk.pending.remove(key) != nil { festival.pending.insert(key) }
        }
        festival.refetch = disk.refetch.filter { $0.hasPrefix("festival-") }
        disk.refetch.subtract(festival.refetch)
        disk.festivalState = festival
        try JSONEncoder().encode(disk).write(
            to: url,
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        )
    }
    @discardableResult
    mutating func capture(_ values: [ICloudSyncValue], now: Date = Date()) -> Bool {
        var changed = false
        let live = Set(values.map(\.key))
        for var value in values {
            if let previous = records[value.key], previous.payload == value.payload,
               previous.fileDigest == value.fileDigest, !previous.deleted { continue }
            // IDs are never reused after deletion.
            if records[value.key]?.deleted == true && !value.isSingleton { continue }
            // Initial caches retain their real fetch date. Later committed changes are
            // new data even if reminder restoration has not updated cache metadata yet.
            if records[value.key] != nil { value.modifiedAt = max(now, value.modifiedAt) }
            records[value.key] = value
            pending.insert(value.key)
            changed = true
        }
        for (key, var value) in records where !value.deleted && !live.contains(key) {
            if value.isFestival { value.filePath = nil; value.fileDigest = nil }
            value.deleted = true; value.payload = Data(); value.modifiedAt = now; value.revision = UUID().uuidString
            records[key] = value; pending.insert(key); changed = true
        }
        return changed
    }
    /// Refresh only incoming keys; unrelated records waiting for assets cannot hide newly committed edits.
    mutating func captureBeforeMerge(_ current: [ICloudSyncValue], incoming: [ICloudSyncValue],
                                     now: Date = Date()) -> Bool {
        var latest: [String: ICloudSyncValue] = [:]
        for value in current { latest[value.key] = value }
        var changed = false
        for remote in incoming {
            if var value = latest[remote.key] {
                if value.payload == remote.payload && value.fileDigest == remote.fileDigest { continue }
                if let previous = records[value.key] {
                    if previous.deleted && !value.isSingleton { continue }
                    if previous.payload == value.payload && previous.fileDigest == value.fileDigest && !previous
                        .deleted { continue }
                    value.modifiedAt = max(now, value.modifiedAt)
                }
                records[value.key] = value
                pending.insert(value.key)
                changed = true
            } else if var previous = records[remote.key], !previous.deleted, !remote.deleted,
                      !remote.key.hasPrefix("file/") {
                if previous.isFestival { previous.filePath = nil; previous.fileDigest = nil }
                previous.deleted = true; previous.payload = Data(); previous.modifiedAt = now
                previous.revision = UUID().uuidString
                records[previous.key] = previous; pending.insert(previous.key)
                changed = true
            }
        }
        return changed
    }
}
