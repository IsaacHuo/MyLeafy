import UIKit
import XCTest
@testable import Leafy

final class FestivalAppearanceTests: XCTestCase {
    private func withDefaults(_ test: (UserDefaults) throws -> Void) throws {
        let suite = "FestivalAppearanceTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try test(defaults)
    }

    @MainActor
    func testPreviewAndThemeSwitchKeepIndependentSettings() throws {
        try withDefaults { defaults in
            defaults.set("irisPurple", forKey: AppThemeColorPreference.storageKey)
            defaults.set("daily.jpg", forKey: TimetableBackgroundStore.filenameKey)
            XCTAssertEqual(try FestivalAppearance.current(defaults: defaults), .standard)

            var winter = try FestivalAppearance.load(.christmas, defaults: defaults)
            winter.options.photo = "festival-campus.jpg"
            winter.options.decorations = false
            winter.options.icon = .candyPink
            winter.options.accent = "#145541"
            XCTAssertEqual(try FestivalAppearance.current(defaults: defaults), .standard)
            XCTAssertNil(defaults.data(forKey: Festival.christmas.key))

            try winter.save(defaults: defaults)
            var spring = try FestivalAppearance.load(.spring, defaults: defaults)
            XCTAssertEqual(spring.options, FestivalOptions())
            spring.options.motion = false
            try spring.save(defaults: defaults)
            XCTAssertEqual(try FestivalAppearance.current(defaults: defaults), spring)
            XCTAssertEqual(try FestivalAppearance.load(.christmas, defaults: defaults), winter)

            try FestivalAppearance.standard.save(defaults: defaults)
            XCTAssertEqual(try FestivalAppearance.current(defaults: defaults), .standard)
            XCTAssertEqual(defaults.string(forKey: AppThemeColorPreference.storageKey), "irisPurple")
            XCTAssertEqual(defaults.string(forKey: TimetableBackgroundStore.filenameKey), "daily.jpg")
            XCTAssertEqual(try FestivalAppearance.load(.spring, defaults: defaults), spring)
            XCTAssertEqual(try FestivalAppearance.load(.christmas, defaults: defaults), winter)
        }
    }

    @MainActor
    func testResetKeepsPhotoUntilLastReferenceIsRemoved() throws {
        try withDefaults { defaults in
            let photo = "festival-shared.jpg"
            for theme in [Festival.spring, .christmas] {
                var value = try FestivalAppearance.load(theme, defaults: defaults)
                value.options.photo = photo
                try value.save(defaults: defaults)
            }
            try FestivalAppearance(theme: .spring, options: .init()).save(defaults: defaults)
            XCTAssertTrue(try FestivalAppearance.references(photo, defaults: defaults))
            try FestivalAppearance(theme: .christmas, options: .init()).save(defaults: defaults)
            XCTAssertFalse(try FestivalAppearance.references(photo, defaults: defaults))
            defaults.set(photo, forKey: TimetableBackgroundStore.filenameKey)
            XCTAssertTrue(try FestivalAppearance.references(photo, defaults: defaults))
        }
    }

    @MainActor
    func testCorruptSelectionAndInvalidPhotoReferencesDoNotSilentlyReset() throws {
        try withDefaults { defaults in
            let corrupt = Data("unknown".utf8)
            defaults.set(corrupt, forKey: Festival.selectionKey)
            XCTAssertThrowsError(try FestivalAppearance.current(defaults: defaults))
            XCTAssertEqual(defaults.data(forKey: Festival.selectionKey), corrupt)
            for name in ["daily.jpg", "festival-../other.jpg", "festival-..\\other.jpg"] {
                var options = FestivalOptions()
                options.photo = name
                let data = try JSONEncoder().encode(options)
                defaults.set(data, forKey: Festival.spring.key)
                XCTAssertThrowsError(try FestivalAppearance.load(.spring, defaults: defaults))
                XCTAssertThrowsError(try FestivalAppearance.references("unrelated.jpg", defaults: defaults))
                XCTAssertEqual(defaults.data(forKey: Festival.spring.key), data)
            }
        }
    }

    func testPhotoPaletteRequiresOptInAndAnAvailablePhoto() {
        for theme in [Festival.spring, .christmas] {
            var options = FestivalOptions()
            options.photo = "festival-campus.jpg"
            options.photoLight = ["#DACFB9"]
            options.photoDark = ["#374839"]
            for dark in [false, true] {
                XCTAssertFalse(theme.courses(dark: dark).isEmpty)
                XCTAssertEqual(options.colors(for: theme, dark: dark), theme.courses(dark: dark))
            }
            options.usePhotoColors = true
            XCTAssertEqual(options.colors(for: theme, dark: false), options.photoLight)
            XCTAssertEqual(options.colors(for: theme, dark: true), options.photoDark)
            options.photoDark = []
            XCTAssertEqual(options.colors(for: theme, dark: true), theme.courses(dark: true))
            options.photo = nil
            XCTAssertEqual(options.colors(for: theme, dark: false), theme.courses(dark: false))
        }
    }

    func testLegacyWidgetSnapshotAndFestivalRoundTrip() throws {
        let old = Data(##"{"preferenceRaw":"custom","customColorHex":"#123456"}"##.utf8)
        let decoder = JSONDecoder()
        let decoded = try decoder.decode(LeafyWidgetThemeSnapshot.self, from: old)
        XCTAssertNil(decoded.festival)
        XCTAssertNil(decoded.decorations)
        XCTAssertEqual(LeafyWidgetThemePalette.baseColor(for: decoded), .init(18, 52, 86))
        for theme in [Festival.christmas, .spring] {
            let snapshot = LeafyWidgetThemeSnapshot(preferenceRaw: "custom", customColorHex: theme.accent,
                                                    festival: theme, decorations: false)
            let data = try JSONEncoder().encode(snapshot)
            XCTAssertEqual(try decoder.decode(LeafyWidgetThemeSnapshot.self, from: data), snapshot)
        }
    }

    @MainActor
    func testFestivalArtLoadsFromAppBundle() {
        for theme in [Festival.christmas, .spring] {
            for suffix in ["Icon", "Emblem", "Decoration", "Scene"] {
                let name = theme.asset + suffix
                for style in [UIUserInterfaceStyle.light, .dark] {
                    let traits = UITraitCollection(userInterfaceStyle: style)
                    XCTAssertNotNil(UIImage(named: name, in: .main, compatibleWith: traits), name)
                }
            }
        }
    }
}
