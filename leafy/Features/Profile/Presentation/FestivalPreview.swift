import SwiftUI

/// A local draft only. These samples never start school requests, sync, or WidgetKit updates.
struct FestivalPreview: View {
    let appearance: FestivalAppearance
    @Environment(\.colorScheme) private var scheme
    @State private var page = 0
    @State private var dailyImage: UIImage?
    private let daily = TimetableBackgroundConfiguration.load()
    private let dailyColor = AppThemeColorPreference.storedValue(
        UserDefaults.standard.string(forKey: AppThemeColorPreference.storageKey)
    )

    private var accent: Color {
        if appearance.active {
            if scheme == .dark, appearance.options.accent == nil {
                return AppThemeColorPreference.color(fromHex: appearance.theme.nightAccent)
            }
            return appearance.accent
        }
        if dailyColor == .custom {
            return AppThemeColorPreference
                .color(fromHex: UserDefaults.standard.string(forKey: AppThemeColorPreference.customColorHexKey))
        }
        return dailyColor.swatchColor
    }

    private var decorated: Bool { appearance.active && appearance.options.decorations }

    var body: some View {
        VStack(spacing: 6) {
            TabView(selection: $page) {
                timetable.tag(0)
                menu(campus: true).tag(1)
                menu(campus: false).tag(2)
                widget.tag(3)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .background(accent.opacity(0.09))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            Picker("预览", selection: $page) {
                Text("课表").tag(0)
                Text("校园").tag(1)
                Text("我的").tag(2)
                Text("小组件").tag(3)
            }
            .pickerStyle(.segmented)
        }
        .environment(\.festivalAppearance, appearance)
        .task(id: daily.filename) {
            guard !appearance.active, daily.usesCustomBackground, daily.kind == .photo else { return }
            let image = await TimetableBackgroundStore.image(filename: daily.filename)
            if !Task.isCancelled { dailyImage = image }
        }
    }

    private var timetable: some View {
        ZStack {
            if appearance.active {
                FestivalScene(appearance: appearance, visible: page == 0)
            } else if daily.usesCustomBackground {
                TimetableBackgroundLayer(configuration: daily, image: dailyImage)
                    .environment(\.leafyThemeColorPreference, dailyColor)
            }
            VStack(spacing: 7) {
                HStack(spacing: 5) {
                    ForEach(0 ..< 3, id: \.self) { index in
                        Text([LocalizedStringKey("周一"), "周二", "周三"][index])
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(.regularMaterial, in: Capsule())
                            .overlay { if index == 1 { Capsule().stroke(accent, lineWidth: 2) } }
                    }
                }
                HStack(alignment: .top, spacing: 5) {
                    course("高等数学", time: "08:00", index: 0)
                    course("大学英语", time: "10:00", index: 1).padding(.top, 39)
                    course("数据结构", time: "08:00", index: 2)
                }
            }
            .padding(.horizontal, 12)
        }
    }

    private func course(_ name: LocalizedStringKey, time: String, index: Int) -> some View {
        let colors = appearance.active
            ? appearance.options.colors(for: appearance.theme, dark: scheme == .dark)
            .map { AppThemeColorPreference.color(fromHex: $0) }
            : daily.coursePalette(colorScheme: scheme) ?? []
        let color = colors.isEmpty ? accent.opacity(0.42) : colors[index % colors.count]
        let opacity = appearance.active ? appearance.options.cardOpacity : daily.courseCardOpacity
        return VStack(alignment: .leading, spacing: 5) {
            Text(name).font(.caption.bold()).lineLimit(2).minimumScaleFactor(0.75)
            Text(verbatim: time).font(.caption2.monospacedDigit())
        }
        .padding(7)
        .frame(maxWidth: .infinity, minHeight: 72, alignment: .topLeading)
        .background(color.opacity(opacity), in: RoundedRectangle(cornerRadius: 10))
    }

    private func menu(campus: Bool) -> some View {
        VStack(spacing: 8) {
            if decorated {
                FestivalBanner(appearance: appearance, visible: page == (campus ? 1 : 2))
                    .frame(maxHeight: 76)
            }
            VStack(spacing: 0) {
                if campus {
                    sampleRow("成绩查询", symbol: "chart.bar")
                    Divider()
                    sampleRow("考试安排", symbol: "calendar")
                    Divider()
                    sampleRow("校园社区", symbol: "bubble.left.and.bubble.right")
                } else {
                    sampleRow("个性化", symbol: "paintpalette")
                    Divider()
                    sampleRow("课表背景", symbol: "photo")
                    Divider()
                    sampleRow("iCloud 同步", symbol: "icloud")
                }
            }
            .padding(.horizontal, 12)
            .background(.background, in: RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal, 14)
        }
    }

    private func sampleRow(_ title: LocalizedStringKey, symbol: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(accent)
                .frame(width: 30, height: 30)
                .background(accent.opacity(0.16), in: Circle())
                .overlay(alignment: .topTrailing) { LeafyFestivalEmblem(size: 14).offset(x: 4, y: -3) }
            Text(title).font(.subheadline).lineLimit(1)
            Spacer()
            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
        }
        .frame(height: 46)
    }

    private var widget: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("周一").font(.headline)
                Spacer()
                LeafyFestivalEmblem(size: 34)
            }
            Label("08:00  高等数学", systemImage: "clock")
            Label("10:00  大学英语", systemImage: "clock")
        }
        .font(.subheadline.weight(.medium))
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .tint(accent)
        .padding(18)
        .background(.background, in: RoundedRectangle(cornerRadius: 23))
        .overlay {
            RoundedRectangle(cornerRadius: 23).stroke(accent.opacity(0.28))
        }
        .shadow(color: accent.opacity(0.14), radius: 9, y: 4)
        .padding(20)
    }
}
