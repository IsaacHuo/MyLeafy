import SwiftData
import SwiftSoup
import SwiftUI
import UniformTypeIdentifiers
import UIKit

private struct CourseBlockContent {
    let displayCourseName: String
    let teacher: String
    let locationText: String
    let timetableCardLocationText: String
}

struct CourseBlockView: View {
    @Environment(\.leafyControlScale) private var leafyControlScale
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.leafyThemeColorPreference) private var themeColorPreference
    @AppStorage("appThemeColorPreference") private var appThemeColorPreferenceRaw = AppThemeColorPreference.green
        .rawValue
    @AppStorage("timetableHidesWeekends") private var timetableHidesWeekends = false

    private let content: CourseBlockContent
    private let contextMenuCourse: Course?
    let hasNote: Bool
    var noteText: String?
    let height: CGFloat
    let width: CGFloat
    let isCompact: Bool
    var isTodayCourse: Bool
    var backgroundPalette: [Color]?
    var courseCardOpacity: Double?
    var showsContextMenu: Bool
    var prefersExpandedTypography: Bool

    init(
        course: Course,
        hasNote: Bool,
        noteText: String? = nil,
        height: CGFloat,
        width: CGFloat,
        isCompact: Bool,
        isTodayCourse: Bool = false,
        backgroundPalette: [Color]? = nil,
        courseCardOpacity: Double? = nil,
        showsContextMenu: Bool = true,
        prefersExpandedTypography: Bool = false
    ) {
        content = CourseBlockContent(
            displayCourseName: course.displayCourseName,
            teacher: course.teacher,
            locationText: course.locationText,
            timetableCardLocationText: course.timetableCardLocationText
        )
        contextMenuCourse = course
        self.hasNote = hasNote
        self.noteText = noteText
        self.height = height
        self.width = width
        self.isCompact = isCompact
        self.isTodayCourse = isTodayCourse
        self.backgroundPalette = backgroundPalette
        self.courseCardOpacity = courseCardOpacity
        self.showsContextMenu = showsContextMenu
        self.prefersExpandedTypography = prefersExpandedTypography
    }

    init(
        renderValue: TimetableCourseRenderValue,
        hasNote: Bool,
        noteText: String? = nil,
        height: CGFloat,
        width: CGFloat,
        isCompact: Bool,
        isTodayCourse: Bool = false,
        backgroundPalette: [Color]? = nil,
        courseCardOpacity: Double? = nil,
        showsContextMenu: Bool = false,
        prefersExpandedTypography: Bool = false
    ) {
        content = CourseBlockContent(
            displayCourseName: renderValue.displayCourseName,
            teacher: renderValue.teacher,
            locationText: renderValue.locationText,
            timetableCardLocationText: renderValue.timetableCardLocationText
        )
        contextMenuCourse = nil
        self.hasNote = hasNote
        self.noteText = noteText
        self.height = height
        self.width = width
        self.isCompact = isCompact
        self.isTodayCourse = isTodayCourse
        self.backgroundPalette = backgroundPalette
        self.courseCardOpacity = courseCardOpacity
        self.showsContextMenu = showsContextMenu
        self.prefersExpandedTypography = prefersExpandedTypography
    }

    var body: some View {
        VStack(alignment: .leading, spacing: contentSpacing) {
            Text(content.displayCourseName)
                .font(.system(size: courseNameFontSize, weight: isCompact ? .semibold : .regular))
                .lineSpacing(isCompact ? 0 : 2)
                .foregroundStyle(AppTheme.primaryText)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
                .lineLimit(isCompact ? compactCourseNameLineLimit : nil)
                .minimumScaleFactor(isCompact ? 0.82 : 1)
                .allowsTightening(isCompact)

            Text(content.timetableCardLocationText)
                .font(.system(size: locationFontSize, weight: isCompact ? .medium : .regular))
                .lineSpacing(isCompact ? 0 : 2)
                .foregroundStyle(AppTheme.secondaryText)
                .lineLimit(isCompact ? 1 : 2)
                .minimumScaleFactor(isCompact ? 0.5 : 0.82)
                .allowsTightening(true)

            if let noteDisplayText {
                Text(noteDisplayText)
                    .font(.system(size: noteFontSize, weight: .bold))
                    .foregroundStyle(noteColor)
                    .lineLimit(noteLineLimit)
                    .truncationMode(.tail)
                    .minimumScaleFactor(0.68)
                    .allowsTightening(true)
            }
        }
        .padding(.horizontal, horizontalPadding)
        .padding(.top, topPadding)
        .padding(.bottom, bottomPadding)
        .frame(width: width, height: height, alignment: .topLeading)
        .background(courseBackground)
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(AppTheme.separator, lineWidth: 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(todayCourseStrokeColor, lineWidth: todayCourseStrokeWidth)
        )
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .shadow(
            color: Color.black.opacity(isCompact ? 0.02 : 0.05),
            radius: isCompact ? 1 : 4,
            y: isCompact ? 0 : 2
        )
        .shadow(
            color: todayCourseGlowColor,
            radius: todayCourseGlowRadius,
            y: 0
        )
        .modifier(CourseBlockContextMenuModifier(course: contextMenuCourse, isEnabled: showsContextMenu))
    }

    private var cornerRadius: CGFloat {
        isCompact ? AppRadius.small * 0.72 : AppRadius.small
    }

    private var contentSpacing: CGFloat {
        if usesExpandedCompactTypography {
            return 3.2 * compactSpacingScale * leafyControlScale
        }
        return (isCompact ? 2 * compactSpacingScale : 6) * leafyControlScale
    }

    private var courseNameFontSize: CGFloat {
        (isCompact ? 8 * compactTypographyScale : 11) * leafyControlScale
    }

    private var locationFontSize: CGFloat {
        (isCompact ? 6.8 * compactTypographyScale : 11) * leafyControlScale
    }

    private var noteFontSize: CGFloat {
        (isCompact ? 7.4 * compactTypographyScale : 12) * leafyControlScale
    }

    private var horizontalPadding: CGFloat {
        if usesExpandedCompactTypography {
            return min(max(width * 0.10, 5.5 * leafyControlScale), 8 * leafyControlScale)
        }
        return (isCompact ? 3.5 * compactPaddingScale : 10) * leafyControlScale
    }

    private var topPadding: CGFloat {
        if usesExpandedCompactTypography {
            return min(max(height * 0.11, 6 * leafyControlScale), 9 * leafyControlScale)
        }
        return (isCompact ? 5 * compactPaddingScale : 10) * leafyControlScale
    }

    private var bottomPadding: CGFloat {
        if usesExpandedCompactTypography {
            return min(max(height * 0.06, 3.5 * leafyControlScale), 6 * leafyControlScale)
        }
        return (isCompact ? 2.5 * compactPaddingScale : 10) * leafyControlScale
    }

    private var compactCourseNameLineLimit: Int {
        if height < 44 * leafyControlScale { return 1 }
        if height < 64 * leafyControlScale { return 2 }
        if height < 112 * leafyControlScale { return 3 }
        return 4
    }

    private var compactContentScale: CGFloat {
        guard isCompact else { return 1 }
        let baselineHeight = 82 * leafyControlScale
        guard height > baselineHeight else { return 1 }
        let progress = (height - baselineHeight) / max(44 * leafyControlScale, 1)
        return 1 + min(progress, 1) * 0.16
    }

    private var compactTypographyScale: CGFloat {
        guard isCompact else { return 1 }
        if timetableHidesWeekends {
            let verticalInsets = topPadding + bottomPadding
            let targetTextHeight = max(height * 0.74 - verticalInsets, 1)
            let targetScale = targetTextHeight / max(compactBaseTextHeight * leafyControlScale, 1)
            let minimumScale = compactContentScale * 1.4
            return min(max(targetScale, minimumScale), compactTypographyScaleCap)
        }
        return min(compactContentScale, 1.28)
    }

    private var compactSpacingScale: CGFloat {
        guard isCompact else { return 1 }
        let weekendBoost: CGFloat = timetableHidesWeekends ? 1.06 : 1
        return min(compactContentScale * weekendBoost, 1.2)
    }

    private var compactPaddingScale: CGFloat {
        min(compactContentScale, 1.12)
    }

    private var usesExpandedCompactTypography: Bool {
        isCompact && (timetableHidesWeekends || prefersExpandedTypography)
    }

    private var compactBaseTextHeight: CGFloat {
        let noteHeight: CGFloat = trimmedNoteText == nil ? 0 : 7.4
        let noteGap: CGFloat = trimmedNoteText == nil ? 0 : 1.2
        return 8 + 6.8 + 3.2 + noteHeight + noteGap
    }

    private var compactTypographyScaleCap: CGFloat {
        if height < 48 * leafyControlScale { return 1.36 }
        if height < 70 * leafyControlScale { return 1.55 }
        return 1.72
    }

    private var noteColor: Color {
        AppTheme.danger.opacity(colorScheme == .dark ? 0.76 : 0.64)
    }

    private var trimmedNoteText: String? {
        let trimmed = noteText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    private var noteDisplayText: String? {
        guard let trimmed = trimmedNoteText else { return nil }
        guard isCompact else { return trimmed }
        let limit = compactNoteCharacterLimit
        guard trimmed.count > limit else { return trimmed }
        return "\(trimmed.prefix(limit))..."
    }

    private var noteLineLimit: Int? {
        isCompact ? compactNoteLineLimit : nil
    }

    private var compactNoteLineLimit: Int {
        guard isCompact else { return Int.max }
        if height >= 124 * leafyControlScale && width >= 58 * leafyControlScale { return 3 }
        if height >= 92 * leafyControlScale && width >= 46 * leafyControlScale { return 2 }
        return 1
    }

    private var compactNoteCharacterLimit: Int {
        let contentWidth = max(width - horizontalPadding * 2, 1)
        let charactersPerLine = max(Int(contentWidth / max(noteFontSize * 0.82, 1)), 2)
        return max(charactersPerLine * compactNoteLineLimit - 3, 1)
    }

    private var todayCourseStrokeColor: Color {
        guard isTodayCourse else { return .clear }
        return AppTheme.accentEmphasis(for: themeColorPreference).opacity(colorScheme == .dark ? 0.92 : 0.78)
    }

    private var todayCourseStrokeWidth: CGFloat {
        guard isTodayCourse else { return 0 }
        return max(1.5, (isCompact ? 1.7 : 2.0) * leafyControlScale)
    }

    private var todayCourseGlowColor: Color {
        guard isTodayCourse else { return .clear }
        return AppTheme.accent(for: themeColorPreference).opacity(colorScheme == .dark ? 0.24 : 0.16)
    }

    private var todayCourseGlowRadius: CGFloat {
        guard isTodayCourse else { return 0 }
        return (isCompact ? 4 : 7) * leafyControlScale
    }

    private var courseBackground: Color {
        if let backgroundPalette, !backgroundPalette.isEmpty {
            return AppTheme.courseCardColor(
                for: content.displayCourseName + content.teacher,
                colors: backgroundPalette
            )
            .opacity(courseCardOpacity ?? (isCompact ? 0.86 : 0.9))
        }

        if colorScheme == .dark {
            return AppTheme.accent(for: themeColorPreference).opacity(isCompact ? 0.26 : 0.3)
        }

        return AppTheme.courseCardColor(
            for: content.displayCourseName + content.teacher,
            themeColorPreferenceRaw: appThemeColorPreferenceRaw
        )
        .opacity(isCompact ? 0.82 : 0.9)
    }
}

private struct CourseBlockContextMenuModifier: ViewModifier {
    let course: Course?
    let isEnabled: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isEnabled, let course {
            content.contextMenu {
                Label(course.teacher.isEmpty ? L10n.text("未填写教师") : course.teacher, systemImage: "person")
                Label(course.locationText, systemImage: "mappin.and.ellipse")
                Label(course.weeksText, systemImage: "calendar")
            }
        } else {
            content
        }
    }
}

struct TimetableCellReminderBlockView: View {
    @Environment(\.leafyControlScale) private var leafyControlScale
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.leafyThemeColorPreference) private var themeColorPreference
    @AppStorage("appThemeColorPreference") private var appThemeColorPreferenceRaw = AppThemeColorPreference.green
        .rawValue

    private let reminder: TimetableCellReminderRenderValue
    let height: CGFloat
    let width: CGFloat

    init(reminder: TimetableCellReminder, height: CGFloat, width: CGFloat) {
        self.reminder = TimetableCellReminderRenderValue(reminder: reminder)
        self.height = height
        self.width = width
    }

    init(renderValue: TimetableCellReminderRenderValue, height: CGFloat, width: CGFloat) {
        reminder = renderValue
        self.height = height
        self.width = width
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2.5 * leafyControlScale) {
            HStack(alignment: .firstTextBaseline, spacing: 4 * leafyControlScale) {
                Image(systemName: "bell.fill")
                    .font(.system(size: iconFontSize, weight: .semibold))
                    .foregroundStyle(AppTheme.accentEmphasis)

                Text(reminder.title)
                    .font(.system(size: titleFontSize, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(titleLineLimit)
                    .minimumScaleFactor(0.72)
                    .allowsTightening(true)
            }

            if height > 34 * leafyControlScale {
                Text(subtitle)
                    .font(.system(size: captionFontSize, weight: .medium))
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .allowsTightening(true)
            }
        }
        .padding(.horizontal, 4.5 * leafyControlScale)
        .padding(.vertical, 4 * leafyControlScale)
        .frame(width: width, height: height, alignment: .topLeading)
        .background(reminderBackground)
        .overlay(
            RoundedRectangle(cornerRadius: AppRadius.small * 0.72, style: .continuous)
                .stroke(AppTheme.accent.opacity(colorScheme == .dark ? 0.28 : 0.18), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.small * 0.72, style: .continuous))
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0 : 0.025), radius: 1, y: 0)
        .accessibilityLabel(accessibilityText)
    }

    private var titleFontSize: CGFloat {
        (height < 36 * leafyControlScale ? 9.2 : 10.4) * leafyControlScale
    }

    private var iconFontSize: CGFloat {
        (height < 36 * leafyControlScale ? 8.2 : 9.2) * leafyControlScale
    }

    private var captionFontSize: CGFloat {
        (height < 42 * leafyControlScale ? 7.4 : 8.2) * leafyControlScale
    }

    private var titleLineLimit: Int {
        height < 40 * leafyControlScale ? 1 : 2
    }

    private var reminderBackground: Color {
        if colorScheme == .dark {
            return AppTheme.accent(for: themeColorPreference).opacity(0.3)
        }

        return AppTheme.courseCardColor(
            for: reminder.cellKey + reminder.title,
            themeColorPreferenceRaw: appThemeColorPreferenceRaw
        )
        .opacity(0.9)
    }

    private var subtitle: String {
        let location = reminder.locationText
        return location.isEmpty ? "日程" : location
    }

    private var accessibilityText: String {
        let location = reminder.locationText
        return location.isEmpty ? reminder.title : "\(reminder.title)，\(location)"
    }
}

struct TimetableCountdownBlockView: View {
    @Environment(\.leafyControlScale) private var leafyControlScale
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.leafyThemeColorPreference) private var themeColorPreference
    @AppStorage("appThemeColorPreference") private var appThemeColorPreferenceRaw = AppThemeColorPreference.green
        .rawValue

    let projection: TimetableCountdownProjection
    let height: CGFloat
    let width: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 2.5 * leafyControlScale) {
            HStack(alignment: .firstTextBaseline, spacing: 4 * leafyControlScale) {
                Image(systemName: "calendar.badge.clock")
                    .font(.system(size: iconFontSize, weight: .semibold))
                    .foregroundStyle(AppTheme.accentEmphasis)

                Text(projection.title)
                    .font(.system(size: titleFontSize, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(titleLineLimit)
                    .minimumScaleFactor(0.72)
                    .allowsTightening(true)
            }

            if height > 34 * leafyControlScale {
                Text(timeRangeText)
                    .font(.system(size: captionFontSize, weight: .medium))
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .allowsTightening(true)
            }
        }
        .padding(.horizontal, 4.5 * leafyControlScale)
        .padding(.vertical, 4 * leafyControlScale)
        .frame(width: width, height: height, alignment: .topLeading)
        .background(countdownBackground)
        .overlay(
            RoundedRectangle(cornerRadius: AppRadius.small * 0.72, style: .continuous)
                .stroke(AppTheme.accent.opacity(colorScheme == .dark ? 0.28 : 0.18), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.small * 0.72, style: .continuous))
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0 : 0.025), radius: 1, y: 0)
        .accessibilityLabel("\(projection.title)，\(timeRangeText)")
    }

    private var titleFontSize: CGFloat {
        (height < 36 * leafyControlScale ? 9.2 : 10.4) * leafyControlScale
    }

    private var iconFontSize: CGFloat {
        (height < 36 * leafyControlScale ? 8.2 : 9.2) * leafyControlScale
    }

    private var captionFontSize: CGFloat {
        (height < 42 * leafyControlScale ? 7.4 : 8.2) * leafyControlScale
    }

    private var titleLineLimit: Int {
        height < 40 * leafyControlScale ? 1 : 2
    }

    private var countdownBackground: Color {
        if colorScheme == .dark {
            return AppTheme.accent(for: themeColorPreference).opacity(0.3)
        }

        return AppTheme.courseCardColor(
            for: projection.eventID + projection.title,
            themeColorPreferenceRaw: appThemeColorPreferenceRaw
        )
        .opacity(0.9)
    }

    private var timeRangeText: String {
        "\(TimetableClock.formatter(DateFormatters.timeOnly).string(from: projection.startsAt))–\(TimetableClock.formatter(DateFormatters.timeOnly).string(from: projection.endsAt))"
    }
}

struct TimetableExamBlockView: View {
    @Environment(\.leafyControlScale) private var leafyControlScale
    @Environment(\.colorScheme) private var colorScheme

    let projection: TimetableExamProjection
    let height: CGFloat
    let width: CGFloat

    var body: some View {
        HStack(alignment: .center, spacing: 3 * leafyControlScale) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 6.9 * leafyControlScale, weight: .bold))
                .foregroundStyle(AppTheme.warning)

            VStack(alignment: .leading, spacing: 0.5 * leafyControlScale) {
                Text(projection.name)
                    .font(.system(size: titleFontSize, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.62)
                    .allowsTightening(true)

                if height > 22 * leafyControlScale {
                    Text(detailText)
                        .font(.system(size: 5.8 * leafyControlScale, weight: .medium))
                        .foregroundStyle(AppTheme.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.62)
                        .allowsTightening(true)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 3.5 * leafyControlScale)
        .frame(width: width, height: height, alignment: .leading)
        .background(examBackground)
        .overlay(
            RoundedRectangle(cornerRadius: AppRadius.small * 0.68, style: .continuous)
                .stroke(AppTheme.warning.opacity(colorScheme == .dark ? 0.46 : 0.34), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.small * 0.68, style: .continuous))
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0 : 0.05), radius: 2, y: 1)
        .accessibilityLabel(accessibilityText)
    }

    private var titleFontSize: CGFloat {
        (height < 24 * leafyControlScale ? 6.8 : 7.6) * leafyControlScale
    }

    private var examBackground: Color {
        colorScheme == .dark ? AppTheme.warning.opacity(0.28) : AppTheme.warning.opacity(0.20)
    }

    private var detailText: String {
        let scheduleText = projection.location.isEmpty
            ? projection.startText
            : "\(projection.startText) \(projection.location)"
        return projection.isCompleted ? "已考完 · \(scheduleText)" : scheduleText
    }

    private var accessibilityText: String {
        [
            "考试 \(projection.name)",
            projection.isCompleted ? "已考完" : nil,
            projection.startText,
            projection.location.isEmpty ? nil : projection.location
        ]
        .compactMap { $0 }
        .joined(separator: "，")
    }
}

enum TimetableReminderOption: String, CaseIterable, Identifiable {
    case none
    case five
    case twenty
    case thirty
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none:
            return "不提醒"
        case .five:
            return "5"
        case .twenty:
            return "20"
        case .thirty:
            return "30"
        case .custom:
            return "自定义"
        }
    }

    func minutes(customMinutes: Int) -> Int {
        switch self {
        case .none:
            return 0
        case .five:
            return 5
        case .twenty:
            return 20
        case .thirty:
            return 30
        case .custom:
            return TimetableNotificationManager.normalizedReminderMinutes(customMinutes)
        }
    }

    static func option(for minutes: Int) -> TimetableReminderOption {
        switch TimetableNotificationManager.normalizedReminderMinutes(minutes) {
        case 0:
            return .none
        case 5:
            return .five
        case 20:
            return .twenty
        case 30:
            return .thirty
        default:
            return .custom
        }
    }

    static func customMinutes(for minutes: Int) -> Int {
        let normalized = TimetableNotificationManager.normalizedReminderMinutes(minutes)
        return normalized > 0 ? normalized : 20
    }
}

struct TimetableReminderOptionPicker: View {
    @Binding var selectedOption: TimetableReminderOption
    @Binding var customMinutes: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("提醒时间", selection: $selectedOption) {
                ForEach(TimetableReminderOption.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
            .pickerStyle(.segmented)

            if selectedOption == .custom {
                Stepper(value: customMinutesBinding, in: TimetableNotificationManager.customReminderRange) {
                    Text("提前 \(customMinutesBinding.wrappedValue) 分钟")
                }
            }
        }
    }

    private var customMinutesBinding: Binding<Int> {
        Binding(
            get: {
                let normalized = TimetableNotificationManager.normalizedReminderMinutes(customMinutes)
                return normalized > 0 ? normalized : TimetableNotificationManager.customReminderRange.lowerBound
            },
            set: { newValue in
                customMinutes = TimetableNotificationManager.normalizedReminderMinutes(newValue)
            }
        )
    }
}

enum CustomScheduleEditorMode: String, CaseIterable, Identifiable {
    case timetable
    case importantDate

    var id: String { rawValue }

    var title: String {
        "日程"
    }

    var systemImage: String {
        switch self {
        case .timetable:
            return "calendar.badge.clock"
        case .importantDate:
            return "timer"
        }
    }
}

struct CustomScheduleEditorPresentation: Identifiable {
    let timetableContext: TimetableCellReminderContext
    let importantDateEvent: CustomScheduleEvent?
    let initialMode: CustomScheduleEditorMode
    let allowsModeSelection: Bool
    let prefillTitle: String
    let prefillNote: String

    var id: String {
        [
            initialMode.rawValue,
            timetableContext.id,
            importantDateEvent?.id ?? "new",
            prefillTitle,
            allowsModeSelection ? "switchable" : "locked"
        ].joined(separator: "-")
    }

    static func timetable(
        _ context: TimetableCellReminderContext,
        allowsModeSelection: Bool? = nil
    ) -> CustomScheduleEditorPresentation {
        CustomScheduleEditorPresentation(
            timetableContext: context,
            importantDateEvent: nil,
            initialMode: .timetable,
            allowsModeSelection: allowsModeSelection ?? (context.allowsDateSelection && context.reminder == nil),
            prefillTitle: "",
            prefillNote: ""
        )
    }

    static func importantDate(
        _ event: CustomScheduleEvent?,
        defaultContext: TimetableCellReminderContext,
        allowsModeSelection: Bool? = nil,
        prefillTitle: String = "",
        prefillNote: String = ""
    ) -> CustomScheduleEditorPresentation {
        CustomScheduleEditorPresentation(
            timetableContext: defaultContext,
            importantDateEvent: event,
            initialMode: .importantDate,
            allowsModeSelection: allowsModeSelection ?? (event == nil && defaultContext.reminder == nil),
            prefillTitle: prefillTitle,
            prefillNote: prefillNote
        )
    }
}

struct CustomScheduleSaveReference: Equatable {
    let kind: ScheduleMemoLinkKind
    let stableID: String
}

struct TimetableCellReminderSheet: View {
    let context: TimetableCellReminderContext

    var body: some View {
        CustomScheduleEditorSheet(presentation: .timetable(context))
    }
}

struct CustomScheduleEditorSheet: View {
    private enum FocusedField: Hashable {
        case title
        case location
        case note
    }

    private enum SaveOutcome {
        case saved
        case savedWithWarning(String)
        case failed(String)
    }

    let presentation: CustomScheduleEditorPresentation
    let onSaved: ((CustomScheduleSaveReference) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.leafyLanguage) private var leafyLanguage
    @Query private var reminders: [TimetableCellReminder]

    @State private var title: String
    @State private var location: String
    @State private var noteText: String
    @State private var selectedReminderOption: TimetableReminderOption
    @State private var customReminderMinutes: Int
    @State private var scheduleDate: Date
    @State private var startTime: Date
    @State private var endTime: Date
    @State private var operationAlert: LeafyOperationAlert?
    @State private var isSaving = false
    @FocusState private var focusedField: FocusedField?
    @State private var importantDateID: String

    init(
        presentation: CustomScheduleEditorPresentation,
        onSaved: ((CustomScheduleSaveReference) -> Void)? = nil
    ) {
        self.presentation = presentation
        self.onSaved = onSaved
        let context = presentation.timetableContext
        let event = presentation.importantDateEvent
        let initialMode = presentation.initialMode
        let initialTitle = initialMode == .importantDate
            ? event?.title ?? presentation.prefillTitle
            : context.reminder?.title ?? ""
        let initialLocation = initialMode == .importantDate
            ? event?.locationText ?? ""
            : context.reminder?.locationText ?? ""
        let initialNote = initialMode == .importantDate
            ? event?.noteText ?? presentation.prefillNote
            : context.reminder?.noteText ?? ""
        let minutes = initialMode == .importantDate
            ? event?.minutesBefore ?? 0
            : context.reminder?.minutesBefore ?? 0
        let slot = TimetablePeriodSchedule.slot(for: context.period)
        let calendar = UserTimetableSettings.calendar
        let tappedCellStartDate = slot.flatMap {
            calendar.date(bySettingHour: $0.startHour, minute: $0.startMinute, second: 0, of: context.date)
        }
        let tappedCellEndDate = slot.flatMap {
            calendar.date(bySettingHour: $0.endHour, minute: $0.endMinute, second: 0, of: context.date)
        }
        let startDate = initialMode == .importantDate
            ? event?.startsAt ?? Date()
            : context.reminder?.resolvedStartDate
            ?? tappedCellStartDate
            ?? context.date
        let endDate = initialMode == .importantDate
            ? event?.endsAt ?? startDate.addingTimeInterval(45 * 60)
            : context.reminder?.resolvedEndDate
            ?? tappedCellEndDate
            ?? startDate.addingTimeInterval(45 * 60)
        _title = State(initialValue: initialTitle)
        _location = State(initialValue: initialLocation)
        _noteText = State(initialValue: initialNote)
        _selectedReminderOption = State(initialValue: TimetableReminderOption.option(for: minutes))
        _customReminderMinutes = State(initialValue: TimetableReminderOption.customMinutes(for: minutes))
        _scheduleDate = State(initialValue: startDate)
        _startTime = State(initialValue: startDate)
        _endTime = State(initialValue: endDate)
        _importantDateID = State(initialValue: event?.id ?? UUID().uuidString)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.card) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("日程信息")
                            .leafyHeadline()

                        TextField(titlePlaceholder, text: $title)
                            .leafyDisableAutocapitalization()
                            .submitLabel(.next)
                            .focused($focusedField, equals: .title)
                            .onSubmit { focusedField = .location }
                            .padding(14)
                            .background(
                                AppTheme.fill,
                                in: RoundedRectangle(cornerRadius: AppRadius.medium, style: .continuous)
                            )

                        TextField("地点（可选）", text: $location)
                            .leafyDisableAutocapitalization()
                            .submitLabel(.next)
                            .focused($focusedField, equals: .location)
                            .onSubmit { focusedField = .note }
                            .padding(14)
                            .background(
                                AppTheme.fill,
                                in: RoundedRectangle(cornerRadius: AppRadius.medium, style: .continuous)
                            )

                        TextField("备注（可选）", text: $noteText, axis: .vertical)
                            .lineLimit(3, reservesSpace: true)
                            .focused($focusedField, equals: .note)
                            .padding(14)
                            .background(
                                AppTheme.fill,
                                in: RoundedRectangle(cornerRadius: AppRadius.medium, style: .continuous)
                            )

                        TimetableReminderOptionPicker(
                            selectedOption: $selectedReminderOption,
                            customMinutes: $customReminderMinutes
                        )

                        Text("日程只保存在本机。开启提醒后，会按所选开始时间创建本地通知。")
                            .microCaption()
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    .padding(18)
                    .leafyCardStyle()

                    VStack(alignment: .leading, spacing: 12) {
                        Text("日程时间")
                            .leafyHeadline()

                        if canSelectScheduleDate {
                            DatePicker("日期", selection: $scheduleDate, displayedComponents: .date)
                                .datePickerStyle(.compact)
                        } else {
                            scheduleInfoRow(title: "周次", value: weekText, icon: "calendar")
                        }

                        scheduleInfoRow(
                            title: "日期",
                            value: TimetableClock.formatter(DateFormatters.header).string(from: scheduleDate),
                            icon: "calendar.badge.clock"
                        )

                        DatePicker("开始时间", selection: $startTime, displayedComponents: .hourAndMinute)
                            .datePickerStyle(.compact)

                        DatePicker("结束时间", selection: $endTime, displayedComponents: .hourAndMinute)
                            .datePickerStyle(.compact)

                        if let validationMessage {
                            Text(validationMessage)
                                .microCaption()
                                .foregroundStyle(AppTheme.warning)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(18)
                    .leafyCardStyle()

                    if canDelete {
                        Button(role: .destructive) {
                            deleteCurrentItem()
                        } label: {
                            Label(deleteTitle, systemImage: "trash")
                                .leafyBody()
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .padding(18)
                        .leafyCardStyle()
                    }
                }
                .padding(AppSpacing.page)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(LeafyPageBackground())
            .navigationTitle(navigationTitle)
            .leafyInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await saveCurrentItem() }
                    } label: {
                        if isSaving {
                            ProgressView()
                        } else {
                            Text("保存")
                        }
                    }
                    .disabled(isSaveDisabled || isSaving)
                }
            }
            .leafyOperationAlert($operationAlert)
        }
    }

    private var context: TimetableCellReminderContext {
        presentation.timetableContext
    }

    private var cellKey: String {
        guard let weekAndDay = selectedWeekAndDay,
              let periodRange = selectedPeriodRange else {
            return TimetableCellReminder.cellKey(week: context.week, dayOfWeek: context.day, period: context.period)
        }
        _ = weekAndDay
        return TimetableCellReminder.cellKey(date: scheduleDate, period: periodRange.lowerBound)
    }

    private var reminderRecord: TimetableCellReminder? {
        context.reminder ?? (selectedWeekAndDay == nil ? nil : reminderRecord(for: cellKey))
    }

    private func reminderRecord(for key: String) -> TimetableCellReminder? {
        return reminders
            .filter { $0.cellKey == key }
            .max { $0.updatedAt < $1.updatedAt }
    }

    private var isSaveDisabled: Bool {
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return true
        }
        return scheduleEndDate <= scheduleStartDate
    }

    private var navigationTitle: String {
        canDelete ? "编辑日程" : "添加日程"
    }

    private var titlePlaceholder: String {
        "日程标题"
    }

    private var weekText: String {
        L10n.text("第 %d 周", language: leafyLanguage, selectedWeekAndDay?.week ?? context.week)
    }

    private var periodText: String {
        guard let selectedPeriodRange else {
            return L10n.text("不在课表节次内", language: leafyLanguage)
        }

        if selectedPeriodRange.lowerBound == selectedPeriodRange.upperBound {
            return L10n.text("第 %d 节", language: leafyLanguage, selectedPeriodRange.lowerBound)
        }
        return L10n.text(
            "第 %d-%d 节",
            language: leafyLanguage,
            selectedPeriodRange.lowerBound,
            selectedPeriodRange.upperBound
        )
    }

    private var canSelectScheduleDate: Bool {
        true
    }

    private var canDelete: Bool {
        reminderRecord != nil || presentation.importantDateEvent != nil
    }

    private var deleteTitle: String {
        "删除日程"
    }

    private var scheduleStartDate: Date {
        combinedDate(date: scheduleDate, time: startTime)
    }

    private var scheduleEndDate: Date {
        combinedDate(date: scheduleDate, time: endTime)
    }

    private var selectedWeekAndDay: (week: Int, day: Int)? {
        academicYearWeekAndDayIfSupported(for: scheduleDate)
    }

    private var selectedPeriodRange: ClosedRange<Int>? {
        TimetablePeriodSchedule.periodRange(overlapping: scheduleStartDate, endDate: scheduleEndDate)
    }

    private var validationMessage: String? {
        if scheduleEndDate <= scheduleStartDate {
            return L10n.text("结束时间需要晚于开始时间。", language: leafyLanguage)
        }
        return nil
    }

    @MainActor
    private func publishWidgetSnapshot() {
        LeafyWidgetSnapshotBuilder.publish(
            from: modelContext,
            isAuthenticated: ActiveCampusContext.networkManager.hasCachedIdentity || ReviewDemoMode.isEnabled
        )
    }

    @MainActor
    private func saveCurrentItem() async {
        guard !isSaving else { return }
        focusedField = nil
        isSaving = true
        let scope = CampusOperationScope()

        let outcome: SaveOutcome
        if selectedWeekAndDay != nil, selectedPeriodRange != nil {
            outcome = await saveReminder()
        } else {
            outcome = await saveImportantDate()
        }
        guard scope.isCurrent, !Task.isCancelled else { return }
        isSaving = false

        switch outcome {
        case .saved:
            dismiss()
        case let .savedWithWarning(message):
            operationAlert = .success(message, buttonTitle: "完成", action: { dismiss() })
        case let .failed(message):
            operationAlert = .failure(message)
        }
    }

    @MainActor
    private func saveReminder() async -> SaveOutcome {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let weekAndDay = selectedWeekAndDay,
              let periodRange = selectedPeriodRange,
              scheduleEndDate > scheduleStartDate
        else { return .failed(L10n.text("请检查日程标题和时间。", language: leafyLanguage)) }
        let trimmedLocation = location.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNote = noteText.trimmingCharacters(in: .whitespacesAndNewlines)
        let reminderMinutes = selectedReminderOption.minutes(customMinutes: customReminderMinutes)

        let original = reminderRecord
        let undoOriginal = original.map(TimetableLocalEdits.cellReminderUndo)
        let oldCellKey = original?.cellKey
        let record: TimetableCellReminder
        if let existing = original {
            existing.week = weekAndDay.week
            existing.dayOfWeek = weekAndDay.day
            existing.period = periodRange.lowerBound
            existing.endPeriod = periodRange.upperBound
            existing.cellKey = TimetableCellReminder.cellKey(date: scheduleDate, period: periodRange.lowerBound)
            existing.title = trimmed
            existing.location = TimetableCellReminder.normalizedOptionalText(trimmedLocation)
            existing.note = TimetableCellReminder.normalizedOptionalText(trimmedNote)
            existing.startsAt = scheduleStartDate
            existing.endsAt = scheduleEndDate
            existing.minutesBefore = reminderMinutes
            existing.updatedAt = Date()
            record = existing
        } else {
            let newRecord = TimetableCellReminder(
                week: weekAndDay.week,
                dayOfWeek: weekAndDay.day,
                period: periodRange.lowerBound,
                endPeriod: periodRange.upperBound,
                title: trimmed,
                location: trimmedLocation,
                note: trimmedNote,
                startsAt: scheduleStartDate,
                endsAt: scheduleEndDate,
                minutesBefore: reminderMinutes,
                createdAt: presentation.importantDateEvent?.createdAt
                    ?? context.reminder?.createdAt
                    ?? Date()
            )
            newRecord.cellKey = TimetableCellReminder.cellKey(
                date: scheduleDate,
                period: periodRange.lowerBound
            )
            modelContext.insert(newRecord)
            record = newRecord
        }

        let duplicates = reminders.filter { $0.cellKey == record.cellKey && $0.id != record.id }
        let duplicateKeys = duplicates.map(\.cellKey)
        for duplicate in duplicates { modelContext.delete(duplicate) }
        do {
            try LocalModelSave.save(modelContext, undo: {
                if let undoOriginal { undoOriginal() } else { modelContext.delete(record) }
                for duplicate in duplicates { modelContext.insert(duplicate) }
            })
            TimetableNotificationManager.cancelCellReminders(cellKeys: duplicateKeys + (oldCellKey.map { [$0] } ?? []))
            var sourceCleanupWarning: String?
            do { try removeSourceImportantDateIfNeeded() }
            catch { sourceCleanupWarning = L10n.text(
                "日程已保存，但原记录未移除：%@",
                language: leafyLanguage,
                error.localizedDescription
            ) }
            publishWidgetSnapshot()
            onSaved?(.init(kind: .timetableReminder, stableID: record.id.uuidString))
            let scheduledCount: Int
            do {
                scheduledCount = try await TimetableNotificationManager.applyReminder(for: record) ? 1 : 0
            } catch {
                return .savedWithWarning(
                    L10n.text("日程已保存，但提醒未创建：%@", language: leafyLanguage, error.localizedDescription)
                )
            }
            _ = scheduledCount
            return sourceCleanupWarning.map(SaveOutcome.savedWithWarning) ?? .saved
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    @MainActor
    private func saveImportantDate() async -> SaveOutcome {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              scheduleEndDate > scheduleStartDate
        else { return .failed(L10n.text("请检查日程标题和时间。", language: leafyLanguage)) }

        let reminderMinutes = selectedReminderOption.minutes(customMinutes: customReminderMinutes)
        let previousEvents: [CustomScheduleEvent]
        do { previousEvents = try CustomScheduleStore.loadForSync() }
        catch { return .failed(error.localizedDescription) }
        var events = previousEvents
        let event = CustomScheduleEvent(
            id: importantDateID,
            title: trimmed,
            startsAt: scheduleStartDate,
            endsAt: scheduleEndDate,
            location: location,
            note: noteText,
            minutesBefore: reminderMinutes,
            createdAt: presentation.importantDateEvent?.createdAt
                ?? context.reminder?.createdAt
                ?? Date(),
            updatedAt: Date()
        )

        if let index = events.firstIndex(where: { $0.id == event.id }) {
            events[index] = event
        } else {
            events.append(event)
        }
        events.sort { lhs, rhs in
            if lhs.startsAt != rhs.startsAt { return lhs.startsAt < rhs.startsAt }
            return lhs.title.localizedCompare(rhs.title) == .orderedAscending
        }
        do { try CustomScheduleStore.save(events) }
        catch { return .failed(error.localizedDescription) }
        if let sourceReminder = context.reminder {
            let oldCellKey = sourceReminder.cellKey
            do {
                try LocalModelSave.delete(sourceReminder, in: modelContext)
                TimetableNotificationManager.cancelCellReminders(cellKeys: [oldCellKey])
            } catch {
                do { try CustomScheduleStore.save(previousEvents) }
                catch { return .savedWithWarning(L10n.text(
                    "日程已保存，但原记录未移除：%@",
                    language: leafyLanguage,
                    error.localizedDescription
                )) }
                return .failed(error.localizedDescription)
            }
        }
        TimetableNotificationManager.cancelReminder(for: event)
        publishWidgetSnapshot()
        onSaved?(.init(kind: .importantDate, stableID: event.id))

        let scheduledCount: Int
        do {
            scheduledCount = try await TimetableNotificationManager.applyReminder(for: event) ? 1 : 0
        } catch {
            return .savedWithWarning(
                L10n.text("日程已保存，但提醒未创建：%@", language: leafyLanguage, error.localizedDescription)
            )
        }
        _ = scheduledCount
        return .saved
    }

    @MainActor
    private func deleteCurrentItem() {
        if reminderRecord != nil {
            deleteReminder()
        } else {
            deleteImportantDate()
        }
    }

    @MainActor
    private func deleteReminder() {
        let records = context.reminder.map { [$0] } ?? reminders.filter { $0.cellKey == cellKey }
        let keys = records.map(\.cellKey)
        for record in records { modelContext.delete(record) }
        do {
            try LocalModelSave.save(modelContext, undo: {
                for record in records { modelContext.insert(record) }
            })
            TimetableNotificationManager.cancelCellReminders(cellKeys: keys)
            publishWidgetSnapshot()
            operationAlert = .success(
                L10n.text("日程已删除。", language: leafyLanguage),
                action: { dismiss() }
            )
        } catch {
            operationAlert = .failure(error.localizedDescription)
        }
    }

    @MainActor
    private func deleteImportantDate() {
        guard let event = presentation.importantDateEvent else { return }
        do {
            var events = try CustomScheduleStore.loadForSync()
            events.removeAll { $0.id == event.id }
            try CustomScheduleStore.save(events)
            TimetableNotificationManager.cancelReminder(for: event)
            publishWidgetSnapshot()
            operationAlert = .success(L10n.text("日程已删除。", language: leafyLanguage), action: { dismiss() })
        } catch { operationAlert = .failure(error.localizedDescription) }
    }

    private func removeSourceImportantDateIfNeeded() throws {
        guard let sourceEvent = presentation.importantDateEvent else { return }
        var events = try CustomScheduleStore.loadForSync()
        guard events.contains(where: { $0.id == sourceEvent.id }) else { return }
        events.removeAll { $0.id == sourceEvent.id }
        try CustomScheduleStore.save(events)
        TimetableNotificationManager.cancelReminder(for: sourceEvent)
    }

    private func scheduleInfoRow(title: String, value: String, icon: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            LeafyIconBadge(systemName: icon)

            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.text(title, language: leafyLanguage))
                    .microCaption()
                    .foregroundStyle(AppTheme.secondaryText)
                Text(value)
                    .leafyBody()
                    .foregroundStyle(AppTheme.primaryText)
            }

            Spacer()
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private func combinedDate(date: Date, time: Date) -> Date {
        let calendar = UserTimetableSettings.calendar
        let dateComponents = calendar.dateComponents([.year, .month, .day], from: date)
        let timeComponents = calendar.dateComponents([.hour, .minute], from: time)
        return calendar.date(
            from: DateComponents(
                year: dateComponents.year,
                month: dateComponents.month,
                day: dateComponents.day,
                hour: timeComponents.hour,
                minute: timeComponents.minute
            )
        ) ?? date
    }

    private func academicYearWeekAndDayIfSupported(for date: Date) -> (week: Int, day: Int)? {
        let calendar = UserTimetableSettings.calendar
        let current = calendar.startOfDay(for: date)
        let timetable = AcademicYearTimetable(container: SemesterConfig.current, calendar: calendar)
        guard let week = timetable.pageIndex(containing: current) else { return nil }
        let weekday = calendar.component(.weekday, from: current)
        return (week, ((weekday + 5) % 7) + 1)
    }
}

struct CourseDetailSheet: View {
    private enum EditScope: String, CaseIterable, Identifiable {
        case occurrence
        case course

        var id: String { rawValue }

        var title: String {
            switch self {
            case .occurrence:
                return L10n.text("仅本次课")
            case .course:
                return L10n.text("所有这门课")
            }
        }
    }

    let context: SelectedCourseContext

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.dismiss) private var dismiss
    @Environment(\.leafyLanguage) private var leafyLanguage
    @Environment(\.modelContext) private var modelContext
    @Environment(\.leafyThemeColorPreference) private var themeColorPreference
    @EnvironmentObject private var appNavigation: AppNavigationCoordinator
    @Query private var allCourses: [Course]
    @Query private var notes: [CourseNote]
    @Query private var occurrenceNotes: [CourseOccurrenceNote]
    @Query private var reminderSettings: [CourseReminderSetting]

    @State private var noteText = ""
    @State private var savedText = ""
    @State private var loaded = false
    @State private var failed = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var savedReminder = 0
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedNoteScope: EditScope = .occurrence
    @State private var selectedReminderScope: EditScope = .occurrence
    @State private var isSavingReminder = false
    @State private var selectedReminderOption: TimetableReminderOption = .none
    @State private var customReminderMinutes = 20
    @State private var selectedReminderAnchorPeriod: Int?
    @State private var operationAlert: LeafyOperationAlert?

    private var course: Course {
        context.course
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.card) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(course.displayCourseName)
                            .title1()

                        CourseOccurrenceProgressView(
                            occurrences: aggregateOccurrences,
                            selectedOccurrence: selectedCourseOccurrence
                        )
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .leafyCardStyle()

                    CourseDetailInformationLayout(
                        columns: dynamicTypeSize.isAccessibilitySize ? 1 : 2,
                        spacing: AppSpacing.compact
                    ) {
                        CourseDetailRow(
                            title: "教室",
                            value: course.locationText,
                            icon: "mappin.and.ellipse",
                            compact: true
                        )
                        CourseDetailRow(
                            title: "节次",
                            value: course.periodTimesText,
                            icon: "clock",
                            compact: true
                        )
                        teacherRow
                        CourseDetailRow(title: "周次", value: course.weeksText, icon: "calendar", compact: true)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Label("课前提醒", systemImage: reminderRecord == nil ? "bell" : "bell.fill")
                            .symbolEffect(.bounce, value: reduced ? 0 : savedReminder)
                            .leafyHeadline()

                        Picker("提醒范围", selection: $selectedReminderScope) {
                            ForEach(EditScope.allCases) { scope in
                                Text(scope.title).tag(scope)
                            }
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: selectedReminderScope) { _, _ in syncReminderStateForSelectedScope() }

                        TimetableReminderOptionPicker(
                            selectedOption: $selectedReminderOption,
                            customMinutes: $customReminderMinutes
                        )

                        if selectedReminderOption != .none && reminderAnchorPeriods.count > 1 {
                            Picker("提醒锚点", selection: reminderAnchorBinding) {
                                ForEach(reminderAnchorPeriods, id: \.self) { period in
                                    Text("第 \(period) 节开始前").tag(period)
                                }
                            }
                            .pickerStyle(.menu)
                        }

                        Button {
                            Task { await saveReminder() }
                        } label: {
                            HStack {
                                Label("应用提醒", systemImage: "bell")
                                if isSavingReminder { ProgressView() }
                            }
                            .leafyBody()
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(AppTheme.accent(for: themeColorPreference))

                        Text(selectedReminderScope == .occurrence
                            ? "只调整这一次课，其他课次不变。"
                            : "作为这门课的默认提醒，已单独设置的课次不变。")
                            .microCaption()
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    .padding(18)
                    .leafyCardStyle()
                    .disabled(isSavingReminder)

                    VStack(alignment: .leading, spacing: 12) {
                        Text("课程备注")
                            .leafyHeadline()

                        Picker("备注范围", selection: Binding(get: { selectedNoteScope }, set: { scope in
                            guard scope != selectedNoteScope, commitNote(leaving: true) else { return }
                            selectedNoteScope = scope
                            syncNoteTextForSelectedScope()
                        })) {
                            ForEach(EditScope.allCases) { scope in
                                Text(scope.title).tag(scope)
                            }
                        }
                        .pickerStyle(.segmented)
                        TextField("作业、考试、分组或老师要求", text: $noteText, axis: .vertical)
                            .lineLimit(4, reservesSpace: true)
                            .padding(14)
                            .background(
                                AppTheme.fill,
                                in: RoundedRectangle(cornerRadius: AppRadius.medium, style: .continuous)
                            )

                        HStack {
                            if failed {
                                Button("重试保存") { _ = commitNote(leaving: true) }
                            } else {
                                Text(noteStatus).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if !noteText.isEmpty {
                                Button("清空", role: .destructive) { noteText = "" }
                            }
                        }
                        Text(selectedNoteScope == .occurrence ? "只会显示在本周这一次课上。" : "会显示在这门课的所有周次上。")
                            .microCaption()
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    .padding(18)
                    .leafyCardStyle()
                }
                .padding(AppSpacing.page)
            }
            .background(LeafyPageBackground())
            .navigationTitle("课程详情")
            .leafyInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { closeDetail() }.disabled(isSavingReminder)
                }
            }
            .onAppear {
                guard !loaded else { return }
                syncLocalState()
                loaded = true
            }
            .task(id: noteText) {
                guard dirty, !trimmed.isEmpty else { return }
                do { try await Task.sleep(for: .milliseconds(550)) } catch { return }
                guard !Task.isCancelled else { return }
                _ = commitNote(leaving: false)
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { _ = commitNote(leaving: false) }
            }
            .background(NoteDismissGuard(protected: dirty || isSavingReminder, attempt: closeDetail))
            .sensoryFeedback(.success, trigger: savedReminder)
            .leafyOperationAlert($operationAlert)
        }
    }

    @ViewBuilder
    private var teacherRow: some View {
        let teacherName = course.teacher.trimmingCharacters(in: .whitespacesAndNewlines)
        if teacherName.isEmpty {
            CourseDetailRow(title: "教师", value: L10n.text("未填写"), icon: "person", compact: true)
        } else {
            Button {
                guard !isSavingReminder, commitNote(leaving: true) else { return }
                dismiss()
                appNavigation.openTeacherRating(name: teacherName)
            } label: {
                CourseDetailRow(title: "教师", value: teacherName, icon: "person", compact: true, showsDisclosure: true)
            }
            .buttonStyle(.plain)
            .accessibilityHint("打开这位教师的评价")
        }
    }

    private var courseKey: String {
        course.stableCourseKey
    }

    private var occurrenceKey: String {
        course.occurrenceKey(week: context.week)
    }

    private var selectedCourseOccurrence: CourseProgressOccurrence {
        CourseProgressOccurrence(
            week: context.week,
            dayOfWeek: course.dayOfWeek,
            firstPeriod: course.firstPeriodForProgress
        )
    }

    private var aggregateOccurrences: [CourseProgressOccurrence] {
        let courseNameKey = course.normalizedCourseNameForProgress
        guard !courseNameKey.isEmpty else {
            return [selectedCourseOccurrence]
        }

        let occurrenceSet = Set(
            allCourses
                .filter { $0.normalizedCourseNameForProgress == courseNameKey }
                .flatMap { course in
                    course.weeks.map { week in
                        CourseProgressOccurrence(
                            week: week,
                            dayOfWeek: course.dayOfWeek,
                            firstPeriod: course.firstPeriodForProgress
                        )
                    }
                }
        )

        let sortedOccurrences = occurrenceSet.sorted()
        return sortedOccurrences.isEmpty ? [selectedCourseOccurrence] : sortedOccurrences
    }

    private var noteRecord: CourseNote? {
        notes.first { !$0.isUnassociated && $0.courseKey == courseKey }
    }

    private var occurrenceNoteRecord: CourseOccurrenceNote? {
        occurrenceNotes.first { !$0.isUnassociated && $0.occurrenceKey == occurrenceKey }
    }

    private var reminderRecord: CourseReminderSetting? {
        if selectedReminderScope == .occurrence {
            return CourseReminderResolver.effective(
                courseKey: courseKey,
                week: context.week,
                settings: reminderSettings
            )
        }
        return CourseReminderResolver.record(courseKey: courseKey, week: nil, settings: reminderSettings)
    }

    private var reminderAnchorPeriods: [Int] {
        Array(Set(course.duration)).sorted()
    }

    private var fallbackReminderAnchorPeriod: Int {
        reminderAnchorPeriods.first ?? 1
    }

    private var reminderAnchorBinding: Binding<Int> {
        Binding(
            get: {
                selectedReminderAnchorPeriod ?? fallbackReminderAnchorPeriod
            },
            set: { newValue in
                selectedReminderAnchorPeriod = newValue
            }
        )
    }

    private func syncLocalState() {
        if occurrenceNoteRecord != nil {
            selectedNoteScope = .occurrence
        } else if noteRecord != nil {
            selectedNoteScope = .course
        } else {
            selectedNoteScope = .occurrence
        }
        syncNoteTextForSelectedScope()
        if CourseReminderResolver.record(courseKey: courseKey, week: context.week, settings: reminderSettings) != nil {
            selectedReminderScope = .occurrence
        } else if CourseReminderResolver.record(courseKey: courseKey, week: nil, settings: reminderSettings) != nil {
            selectedReminderScope = .course
        } else { selectedReminderScope = .occurrence }
        syncReminderStateForSelectedScope()
    }

    private func syncReminderStateForSelectedScope() {
        let minutes = reminderRecord?.minutesBefore ?? 0
        selectedReminderOption = TimetableReminderOption.option(for: minutes)
        customReminderMinutes = TimetableReminderOption.customMinutes(for: minutes)
        selectedReminderAnchorPeriod = TimetableNotificationManager.resolvedAnchorPeriod(
            reminderRecord?.anchorPeriod,
            for: course
        )
    }

    private func syncNoteTextForSelectedScope() {
        switch selectedNoteScope {
        case .occurrence:
            noteText = occurrenceNoteRecord?.text ?? ""
        case .course:
            noteText = noteRecord?.text ?? ""
        }
        savedText = trimmed
        failed = false
    }

    private func requireCurrentCourse() throws {
        guard allCourses.contains(where: { $0.id == course.id }) else {
            throw NSError(domain: "leafy.timetable", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: L10n.text("课表已更新，请重试。", language: leafyLanguage)])
        }
    }

    private func persistSelectedNote(_ text: String) throws {
        try requireCurrentCourse()
        switch selectedNoteScope {
        case .course:
            try TimetableLocalEdits.setCourseNote(text, courseKey: courseKey, in: modelContext)
        case .occurrence:
            try TimetableLocalEdits.setOccurrenceNote(
                text, courseKey: courseKey, occurrenceKey: occurrenceKey,
                week: context.week, dayOfWeek: course.dayOfWeek, in: modelContext
            )
        }
    }

    private var trimmed: String { noteText.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var dirty: Bool { loaded && trimmed != savedText }
    private var noteStatus: LocalizedStringKey {
        if !dirty { return savedText.isEmpty ? "自动保存" : "已保存" }
        return trimmed.isEmpty ? "离开后删除备注" : "正在保存…"
    }

    private func closeDetail() {
        if !isSavingReminder && commitNote(leaving: true) { dismiss() }
    }

    private func commitNote(leaving: Bool) -> Bool {
        guard dirty else { failed = false; return true }
        guard NoteSavePolicy.shouldWrite(original: savedText, draft: noteText, leaving: leaving) else { return false }
        do {
            try persistSelectedNote(trimmed)
            savedText = trimmed
            failed = false
            CampusHint.used(.course)
            LeafyWidgetSnapshotBuilder.publish(
                from: modelContext,
                isAuthenticated: ActiveCampusContext.networkManager.hasCachedIdentity || ReviewDemoMode.isEnabled
            )
            return true
        } catch {
            failed = true
            operationAlert = .failure(error.localizedDescription)
            return false
        }
    }

    private func saveReminder() async {
        guard !isSavingReminder else { return }
        isSavingReminder = true
        defer { isSavingReminder = false }
        let scope = CampusOperationScope()
        let selectedWeek = selectedReminderScope == .occurrence ? context.week : nil
        let reminderMinutes = selectedReminderOption.minutes(customMinutes: customReminderMinutes)
        let anchorPeriod = TimetableNotificationManager.resolvedAnchorPeriod(selectedReminderAnchorPeriod, for: course)
        let snapshot = TimetableReminderRefreshPlan.courseSnapshot(course)
        let plan: TimetableReminderRefreshPlan
        do {
            try requireCurrentCourse()
            try TimetableLocalEdits.setReminder(
                courseKey: courseKey, minutesBefore: reminderMinutes, anchorPeriod: anchorPeriod,
                week: selectedWeek, in: modelContext
            )
            plan = try TimetableReminderRefreshPlan(
                oldIdentifiers: TimetableNotificationManager.courseReminderIdentifiers(for: snapshot),
                courses: [snapshot],
                settings: modelContext.fetch(FetchDescriptor<CourseReminderSetting>())
            )
        } catch {
            operationAlert = .failure(error.localizedDescription)
            return
        }
        LeafyWidgetSnapshotBuilder.publish(
            from: modelContext,
            isAuthenticated: ActiveCampusContext.networkManager.hasCachedIdentity || ReviewDemoMode.isEnabled
        )
        do {
            try scope.check()
            if reminderMinutes > 0 { try await TimetableNotificationManager.requestReminderAuthorization() }
            try scope.check()
            if let warning = await plan.restore(context: .settingsUpdate) {
                guard scope.isCurrent else { return }
                operationAlert = .failure(warning)
                return
            }
            try scope.check()
            CampusHint.used(.course)
            savedReminder += 1
            let disabledMessage = selectedWeek == nil
                ? L10n.text("已关闭这门课的默认提醒。", language: leafyLanguage)
                : L10n.text("已关闭本次课的提醒。", language: leafyLanguage)
            operationAlert = .success(reminderMinutes == 0 ? disabledMessage : L10n.text(
                "提醒已设置。",
                language: leafyLanguage
            ))
        } catch {
            guard !scope.wasCancelled(error) else { return }
            operationAlert = .failure(L10n.text(
                "提醒设置已保存，但系统提醒排期失败：%@",
                language: leafyLanguage,
                error.localizedDescription
            ))
        }
    }
}

struct CourseOccurrenceProgressView: View {
    @Environment(\.leafyThemeColorPreference) private var themeColorPreference

    let occurrences: [CourseProgressOccurrence]
    let selectedOccurrence: CourseProgressOccurrence

    private var sortedOccurrences: [CourseProgressOccurrence] {
        occurrences.sorted()
    }

    private var occurrenceIndex: Int? {
        sortedOccurrences.firstIndex(of: selectedOccurrence).map { $0 + 1 }
    }

    private var totalOccurrences: Int {
        sortedOccurrences.count
    }

    private var progress: Double {
        guard let occurrenceIndex, totalOccurrences > 0 else { return 0 }
        return Double(occurrenceIndex) / Double(totalOccurrences)
    }

    private var statusText: String {
        guard let occurrenceIndex, totalOccurrences > 0 else { return L10n.text("暂无课程进度") }
        return L10n.text("第 %d / %d 次课", occurrenceIndex, totalOccurrences)
    }

    private var progressText: String {
        "\(Int((progress * 100).rounded()))%"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(statusText)
                    .microCaption()
                    .foregroundStyle(AppTheme.secondaryText)
                Spacer()
                Text(progressText)
                    .microCaption()
                    .foregroundStyle(AppTheme.tertiaryText)
            }

            ProgressView(value: progress)
                .tint(AppTheme.accent(for: themeColorPreference))
                .progressViewStyle(.linear)
        }
        .padding(.top, 2)
    }
}

struct CourseDetailRow: View {
    @Environment(\.leafyLanguage) private var leafyLanguage
    let title: String
    let value: String
    let icon: String
    var compact = false
    var showsDisclosure = false

    var body: some View {
        Group {
            if compact {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label(L10n.text(title, language: leafyLanguage), systemImage: icon)
                            .microCaption().foregroundStyle(AppTheme.secondaryText)
                        Spacer(minLength: 0)
                        if showsDisclosure {
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(AppTheme.tertiaryText)
                        }
                    }
                    Text(value).leafyBody().foregroundStyle(AppTheme.primaryText)
                        .lineSpacing(4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(18)
            } else {
                HStack(alignment: .top, spacing: 14) {
                    LeafyIconBadge(systemName: icon)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L10n.text(title, language: leafyLanguage)).microCaption()
                            .foregroundStyle(AppTheme.secondaryText)
                        Text(value).leafyBody().foregroundStyle(AppTheme.primaryText)
                    }
                    Spacer()
                }.padding(18)
            }
        }
        .leafyCardStyle()
    }
}

/// All four information cards use the tallest card's natural height, including wrapped text.
nonisolated struct CourseDetailInformationLayout: Layout {
    var columns: Int
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let count = max(columns, 1)
        let idealWidth = subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        let width = proposal.width ?? idealWidth * CGFloat(count) + spacing * CGFloat(count - 1)
        let cellWidth = max((width - spacing * CGFloat(count - 1)) / CGFloat(count), 0)
        let cellHeight = subviews.map { $0.sizeThatFits(ProposedViewSize(width: cellWidth, height: nil)).height }
            .max() ?? 0
        let rows = (subviews.count + count - 1) / count
        return CGSize(width: width, height: cellHeight * CGFloat(rows) + spacing * CGFloat(rows - 1))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let count = max(columns, 1)
        let rows = (subviews.count + count - 1) / count
        let width = max((bounds.width - spacing * CGFloat(count - 1)) / CGFloat(count), 0)
        let height = max((bounds.height - spacing * CGFloat(rows - 1)) / CGFloat(rows), 0)
        for (index, subview) in subviews.enumerated() {
            subview.place(at: CGPoint(x: bounds.minX + CGFloat(index % count) * (width + spacing),
                                      y: bounds.minY + CGFloat(index / count) * (height + spacing)),
                          anchor: .topLeading, proposal: ProposedViewSize(width: width, height: height))
        }
    }
}

extension Course {
    var displayCourseName: String {
        courseName
            .replacingOccurrences(of: "（必修）", with: "")
            .replacingOccurrences(of: "(必修)", with: "")
            .replacingOccurrences(of: "（辅修）", with: "")
            .replacingOccurrences(of: "(辅修)", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var locationText: String {
        formattedLocationText
    }

    var timetableCardLocationText: String {
        let cleanLocation = location.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanRoom = room.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleanLocation.isEmpty, !cleanRoom.isEmpty else {
            return locationText
        }

        let compactLocation = cleanLocation.replacingOccurrences(of: "\\s+", with: "", options: .regularExpression)
        let compactRoom = cleanRoom.replacingOccurrences(of: "\\s+", with: "", options: .regularExpression)

        if compactLocation == compactRoom || compactLocation.hasSuffix(compactRoom) {
            return cleanLocation
        }

        if compactRoom.hasPrefix(compactLocation) {
            return cleanRoom
        }

        if compactLocation.hasPrefix("学研"), compactLocation.hasSuffix("座") {
            let seatPrefix = String(compactLocation.dropLast())
            return "\(seatPrefix)\(compactRoom)"
        }

        return "\(compactLocation)\(compactRoom)"
    }

    var durationText: String {
        guard let start = duration.min(), let end = duration.max() else { return L10n.text("未填写") }
        if start == end { return L10n.text("第 %d 节", start) }
        return L10n.text("第 %d-%d 节", start, end)
    }

    var periodTimesText: String {
        Array(Set(duration)).sorted().map { period in
            guard let slot = TimetablePeriodSchedule.slot(for: period) else {
                return "\(period): \(L10n.text("未填写"))"
            }
            return "\(period): \(slot.startText)–\(slot.endText)"
        }.joined(separator: "\n")
    }

    var durationTextWithTime: String {
        let periodLines = duration
            .sorted()
            .compactMap { period -> String? in
                guard let slot = TimetablePeriodSchedule.slot(for: period) else {
                    return nil
                }
                return "\(L10n.text("第 %d 节", period)) \(slot.startText)-\(slot.endText)"
            }

        guard !periodLines.isEmpty else {
            return durationText
        }

        return periodLines.joined(separator: "\n")
    }

    var weeksText: String {
        let sortedWeeks = weeks.sorted()
        guard let first = sortedWeeks.first, let last = sortedWeeks.last else { return L10n.text("未填写") }
        if first == last { return L10n.text("第 %d 周", first) }
        return L10n.text("第 %d-%d 周", first, last)
    }
}
