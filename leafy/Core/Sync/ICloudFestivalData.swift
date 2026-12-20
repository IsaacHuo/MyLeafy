import Foundation

/// Each theme and its optional photo travel in one record. An older client only
/// fetches the personal zone, whose preference allowlist does not include themes.
@MainActor
enum ICloudFestivalData {
    nonisolated static let keys = [Festival.selectionKey, Festival.christmas.key, Festival.spring.key]

    static func photoPath(key: String, data: Data) throws -> String? {
        guard keys.contains(key) else { throw CocoaError(.fileReadCorruptFile) }
        if key == Festival.selectionKey {
            _ = try JSONDecoder().decode(Festival.self, from: data)
            return nil
        }
        guard let photo = try JSONDecoder().decode(FestivalOptions.self, from: data).photo else { return nil }
        guard photo.hasPrefix("festival-"), !photo.contains("/"), !photo.contains("\\"),
              !photo.contains("\0") else { throw CocoaError(.fileReadCorruptFile) }
        return "background/" + photo
    }

    static func capture(defaults: UserDefaults, scope: String, journal: ICloudSyncJournal,
                        onlyKeys: Set<String>?) throws -> [ICloudSyncValue] {
        try keys.compactMap { key in
            let recordKey = "preference/" + key
            guard onlyKeys?.contains(recordKey) ?? true, let data = defaults.data(forKey: Festival.localKey(
                key,
                scope: scope
            )) else { return nil }
            let path = try photoPath(key: key, data: data)
            let digest: String?
            if let path {
                let previous = journal.records[recordKey]
                let url = try ICloudLocalData.fileURL(path)
                // Imported names are immutable. A missing or damaged file must not
                // turn into a deletion, or change the expected digest on the server.
                if let previous, previous.filePath == path, !previous.deleted, let known = previous.fileDigest {
                    digest = known
                } else if FileManager.default.fileExists(atPath: url.path) {
                    digest = try ICloudLocalData.fileDigest(url)
                } else {
                    return previous
                }
            } else { digest = nil }
            return ICloudSyncValue(key: recordKey, payload: data, modifiedAt: .distantPast,
                                   filePath: path, fileDigest: digest)
        }
    }

    static func needsRepair(_ value: ICloudSyncValue) throws -> Bool {
        guard value.isFestival, !value.deleted, let path = value.filePath else { return false }
        let url = try ICloudLocalData.fileURL(path)
        guard FileManager.default.fileExists(atPath: url.path) else { return true }
        return try ICloudLocalData.fileDigest(url) != value.fileDigest
    }

    static func restorePhoto(_ value: ICloudSyncValue, source: URL, previous: ICloudSyncValue?) throws {
        guard let path = value.filePath, try ICloudLocalData.fileDigest(source) == value.fileDigest else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let target = try ICloudLocalData.fileURL(path)
        if FileManager.default.fileExists(atPath: target.path) {
            if try ICloudLocalData.fileDigest(target) == value.fileDigest { return }
            guard previous?.filePath == path, previous?.fileDigest == value.fileDigest else {
                throw CocoaError(.fileWriteFileExists)
            }
        }
        try FileManager.default.createDirectory(
            at: target.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(contentsOf: source, options: .mappedIfSafe).write(
            to: target,
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        )
    }

    static func validate(_ value: ICloudSyncValue) throws {
        let key = String(value.key.dropFirst("preference/".count))
        guard keys.contains(key) else { throw CocoaError(.fileReadCorruptFile) }
        if value.deleted { return }
        let path = try photoPath(key: key, data: value.payload)
        guard value.filePath == path, (path == nil) == (value.fileDigest == nil) else {
            throw CocoaError(.fileReadCorruptFile)
        }
    }

    static func discardIfUnused(_ path: String, journal: ICloudSyncJournal, defaults: UserDefaults) throws {
        guard path.hasPrefix("background/festival-"),
              !journal.inbox.values.contains(where: { !$0.deleted && $0.filePath == path }),
              !journal.records.values.contains(where: { !$0.deleted && $0.filePath == path }) else { return }
        let url = try ICloudLocalData.fileURL(path)
        guard try !FestivalAppearance.references(url.lastPathComponent, defaults: defaults) else { return }
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }

    static func apply(_ value: ICloudSyncValue, defaults: UserDefaults, scope: String) throws {
        try validate(value)
        let key = Festival.localKey(String(value.key.dropFirst("preference/".count)), scope: scope)
        if value.deleted { defaults.removeObject(forKey: key) }
        else { defaults.set(value.payload, forKey: key) }
    }
}
