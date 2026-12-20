import Foundation
import UIKit
import WidgetKit

@MainActor
enum LeafyAppIconManager {
    static func primaryIconImage(in bundle: Bundle = .main) throws -> UIImage {
        guard let icons = bundle.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any],
              let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
              let files = primary["CFBundleIconFiles"] as? [String] else {
            throw LeafyAppIconImageError.unavailable
        }
        for name in files.reversed() {
            if let image = UIImage(named: name, in: bundle, compatibleWith: nil) { return image }
        }
        throw LeafyAppIconImageError.unavailable
    }

    static func syncTheme(
        preferenceRaw: String,
        customColorHex: String,
        iconPreferenceRaw: String
    ) {
        let store = FestivalStore.shared
        let current = store.current
        let choice = current.options.icon ?? LeafyAppIconAppearancePreference.storedValue(iconPreferenceRaw)
        LeafyWidgetThemeStore.save(preferenceRaw: current.active ? "custom" : preferenceRaw,
                                   customHex: current.active ? current.hex : customColorHex,
                                   festival: current.theme, decorations: current.options.decorations)
        WidgetCenter.shared.reloadTimelines(ofKind: LeafyWidgetConstants.widgetKind)
        let name = current.active && current.options.icon == nil
            ? (current.theme == .christmas ? "AppIconChristmas" : "AppIconSpringFestival")
            : alternateIconName(iconPreference: choice)
        store.retryIcon = false
        guard UIApplication.shared.alternateIconName != name else { return }
        guard UIApplication.shared.supportsAlternateIcons else {
            store.failure = String(localized: "当前设备无法更换图标，其他外观已保留。")
            return
        }
        UIApplication.shared.setAlternateIconName(name) { error in
            guard error != nil else { return }
            Task { @MainActor in
                guard store.current == current else { return }
                store.retryIcon = true
                store.failure = String(localized: "桌面图标未更换，其他外观已保留。")
            }
        }
    }

    static func alternateIconName(
        iconPreference: LeafyAppIconAppearancePreference
    ) -> String? {
        let resolvedTheme = iconPreference.themePreferenceRaw

        switch resolvedTheme {
        case .green:
            return nil
        case .tiffanyBlue:
            return "AppIconTiffanyBlue"
        case .candyPink:
            return "AppIconCandyPink"
        case .sunsetApricot:
            return "AppIconSunsetApricot"
        case .irisPurple:
            return "AppIconIrisPurple"
        case .custom:
            return nil
        }
    }
}

private enum LeafyAppIconImageError: LocalizedError {
    case unavailable
    var errorDescription: String? {
        L10n.text("App 图标资源不可用，无法生成分享卡片。")
    }
}

extension LeafyAppIconAppearancePreference {
    func title(language: AppLanguagePreference) -> String {
        L10n.text(title, language: language)
    }
}
