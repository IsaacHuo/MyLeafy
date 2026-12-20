import Foundation
import SwiftUI
import WidgetKit

struct LeafyWidgetBackground: View {
    let palette: LeafyWidgetPalette

    var body: some View {
        LinearGradient(colors: [palette.surface, palette.surfaceTint],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay(alignment: .top) {
                if let festival = palette.ornament {
                    Image(decorative: festival.asset + "Decoration")
                        .resizable()
                        .scaledToFit()
                        .opacity(palette.isDark ? 0.24 : 0.16)
                }
            }
    }
}

struct LeafyWidgetRestMark: View {
    let palette: LeafyWidgetPalette
    let size: CGFloat
    let symbol: String

    var body: some View {
        if let festival = palette.ornament {
            Image(decorative: festival.asset + "Emblem")
                .resizable().scaledToFit()
                .frame(width: size, height: size)
        } else {
            Image(systemName: symbol).foregroundStyle(palette.brand)
        }
    }
}

struct LeafyWidgetPalette {
    let ornament: Festival?
    let surface: Color
    let surfaceTint: Color
    let brand: Color
    let primary: Color
    let secondary: Color
    let tertiary: Color
    let courseAccents: [Color]
    let isFullColor: Bool
    let isDark: Bool
    let onAccent: Color

    var rule: Color { primary.opacity(isFullColor ? 0.08 : 0.18) }

    init(theme: LeafyWidgetThemeSnapshot, colorScheme: ColorScheme,
         renderingMode: WidgetRenderingMode = .fullColor) {
        let base = LeafyWidgetThemePalette.baseColor(for: theme)
        let emphasis = LeafyWidgetThemePalette.emphasisColor(for: theme)
        let textBase = Self.mix(base, with: .black, amount: 0.76)
        let secondaryText = Self.mix(base, with: .black, amount: 0.58)
        let tertiaryText = Self.mix(base, with: .black, amount: 0.44)

        isFullColor = renderingMode == .fullColor
        isDark = colorScheme == .dark
        let festival = isFullColor ? theme.festival ?? .standard : .standard
        ornament = festival != .standard && theme.decorations != false ? festival : nil
        switch festival {
        case .standard:
            surface = isDark ? Color(white: 0.08) : .white
            surfaceTint = Self.color(Self.mix(base, with: isDark ? .black : .white, amount: isDark ? 0.88 : 0.96))
        case .christmas:
            surface = isDark ? Self.color(.init(16, 47, 40)) : Self.color(.init(255, 249, 237))
            surfaceTint = isDark ? Self.color(.init(13, 28, 26)) : Self.color(.init(229, 242, 230))
        case .spring:
            surface = isDark ? Self.color(.init(73, 23, 31)) : Self.color(.init(255, 244, 223))
            surfaceTint = isDark ? Self.color(.init(40, 14, 21)) : Self.color(.init(255, 227, 211))
        }
        let controlColor: LeafyWidgetThemePalette.ColorComponents
        if festival != .standard {
            let isPreset = theme.customColorHex.caseInsensitiveCompare(festival.accent) == .orderedSame
            if isDark {
                controlColor = isPreset ? LeafyWidgetThemePalette.rgbComponents(fromHex: festival.nightAccent) ?? base :
                    Self.mix(base, with: .white, amount: 0.48)
            } else {
                controlColor = isPreset ? base : emphasis
            }
        } else {
            controlColor = isDark ? base : Self.mix(emphasis, with: .black, amount: 0.04)
        }
        brand = isFullColor ? Self.color(controlColor) : .white
        onAccent = isFullColor ? Self.contrastingText(on: controlColor) : .white
        primary = !isFullColor || colorScheme == .dark ? .white : Self.color(textBase)
        secondary = !isFullColor || colorScheme == .dark ? .white.opacity(0.78) : Self.color(secondaryText)
        tertiary = !isFullColor || colorScheme == .dark ? .white.opacity(0.58) : Self.color(tertiaryText)
        let colors = festival.courses(dark: isDark).compactMap { LeafyWidgetThemePalette.rgbComponents(fromHex: $0) }
        courseAccents = (colors.isEmpty ? LeafyWidgetThemePalette.courseAccentColors(for: theme) : colors)
            .map(Self.color)
    }

    nonisolated private static func contrastingText(on color: LeafyWidgetThemePalette.ColorComponents) -> Color {
        func linear(_ component: Double) -> Double {
            component <= 0.04045 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear(color.normalizedRed)
            + 0.7152 * linear(color.normalizedGreen) + 0.0722 * linear(color.normalizedBlue)
        return luminance > 0.179 ? .black : .white
    }

    nonisolated private static func color(_ components: LeafyWidgetThemePalette.ColorComponents) -> Color {
        Color(
            red: components.normalizedRed,
            green: components.normalizedGreen,
            blue: components.normalizedBlue
        )
    }

    nonisolated private static func mix(
        _ base: LeafyWidgetThemePalette.ColorComponents,
        with target: LeafyWidgetThemePalette.ColorComponents,
        amount: Double
    ) -> LeafyWidgetThemePalette.ColorComponents {
        LeafyWidgetThemePalette.ColorComponents(
            red: base.red + (target.red - base.red) * amount,
            green: base.green + (target.green - base.green) * amount,
            blue: base.blue + (target.blue - base.blue) * amount
        )
    }
}

private extension LeafyWidgetThemePalette.ColorComponents {
    static let black = LeafyWidgetThemePalette.ColorComponents(red: 0, green: 0, blue: 0)
    static let white = LeafyWidgetThemePalette.ColorComponents(red: 255, green: 255, blue: 255)
}
