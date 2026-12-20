import SwiftUI

nonisolated struct FestivalOptions: Codable, Equatable, Sendable {
    var photo: String?
    var photoLight = [String]()
    var photoDark = [String]()
    var usePhotoColors = false
    var motion = true
    var decorations = true
    var accent: String?
    var icon: LeafyAppIconAppearancePreference?
    var opacity = 0.55
    var blur = 0.0
    var fill = true
    var cardOpacity = 0.92

    func colors(for festival: Festival, dark: Bool) -> [String] {
        let palette = dark ? photoDark : photoLight
        if photo != nil, usePhotoColors, !palette.isEmpty { return palette }
        return festival.courses(dark: dark)
    }
}

extension Festival {
    var title: LocalizedStringKey {
        switch self {
        case .standard: "默认外观"
        case .christmas: "冬日来信"
        case .spring: "岁岁长安"
        }
    }

    nonisolated var key: String { "festival." + rawValue }
    nonisolated static func localKey(_ key: String, scope: String) -> String {
        scope.isEmpty ? key : key + "." + scope
    }

    nonisolated static var scope: String { ActiveCampusContext.identity?.scopeKey ?? "local" }
    nonisolated static let selectionKey = "festival.selection"
}

struct FestivalAppearance: Equatable {
    let theme: Festival
    var options: FestivalOptions
    static let standard = FestivalAppearance(theme: .standard, options: .init())
    var active: Bool { theme != .standard }
    var hex: String { options.accent ?? theme.accent }
    var accent: Color { AppThemeColorPreference.color(fromHex: hex) }

    static func load(_ theme: Festival, defaults: UserDefaults = .standard, scope: String = "") throws -> Self {
        guard theme != .standard, let data = defaults.data(forKey: Festival.localKey(theme.key, scope: scope)) else {
            return Self(theme: theme, options: .init())
        }
        return Self(theme: theme, options: try validatedOptions(data))
    }

    private static func validatedOptions(_ data: Data) throws -> FestivalOptions {
        let options = try JSONDecoder().decode(FestivalOptions.self, from: data)
        if let name = options.photo {
            guard name.hasPrefix("festival-"), !name.contains("\0"), !name.contains("/"), !name.contains("\\") else {
                throw CocoaError(.fileReadCorruptFile)
            }
        }
        return options
    }

    static func current(defaults: UserDefaults = .standard, scope: String = "") throws -> Self {
        guard let data = defaults.data(forKey: Festival.localKey(Festival.selectionKey, scope: scope))
        else { return .standard }
        return try load(JSONDecoder().decode(Festival.self, from: data), defaults: defaults, scope: scope)
    }

    func save(defaults: UserDefaults = .standard, scope: String = "") throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let selection = try encoder.encode(theme)
        if active { defaults.set(try encoder.encode(options), forKey: Festival.localKey(theme.key, scope: scope)) }
        defaults.set(selection, forKey: Festival.localKey(Festival.selectionKey, scope: scope))
    }

    static func references(_ filename: String, defaults: UserDefaults = .standard) throws -> Bool {
        if defaults.string(forKey: TimetableBackgroundStore.filenameKey) == filename { return true }
        return try festivalReferences(filename, defaults: defaults)
    }

    static func festivalReferences(_ filename: String, defaults: UserDefaults = .standard) throws -> Bool {
        for (key, value) in defaults.dictionaryRepresentation() where
            [Festival.christmas.key, Festival.spring.key].contains(where: { key == $0 || key.hasPrefix($0 + ".") }) {
            guard let data = value as? Data else { throw CocoaError(.fileReadCorruptFile) }
            if try validatedOptions(data).photo == filename { return true }
        }
        return false
    }
}

extension EnvironmentValues {
    @Entry var festivalAppearance = FestivalAppearance.standard
}

@MainActor @Observable final class FestivalStore {
    static let shared = FestivalStore()
    private(set) var current = FestivalAppearance.standard
    var failure: String?
    var retryIcon = false

    init() { reload() }

    func reload() {
        do { current = try .current(scope: Festival.scope) }
        catch { current = .standard; failure = error.localizedDescription }
    }

    func apply(_ value: FestivalAppearance) throws {
        let old = try FestivalAppearance.load(value.theme, scope: Festival.scope)
        try value.save(scope: Festival.scope)
        current = value
        if let photo = old.options.photo, photo != value.options.photo {
            do { try ICloudSyncCoordinator.shared.discardFestivalPhotoIfUnused(photo) }
            catch { failure = error.localizedDescription }
        }
    }
}
