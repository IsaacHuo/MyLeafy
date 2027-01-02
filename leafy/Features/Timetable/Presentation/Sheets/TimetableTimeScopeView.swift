import SwiftData
import SwiftSoup
import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct TimetableTimeScopeSnapshot: Equatable {
    fileprivate let configuration: SemesterRuntimeConfig
    private let configurations: [SemesterRuntimeConfig]
    private let campusID: CampusID
    private let calendar: Calendar
    let referenceDate: Date
    let currentWeek: Int
    let weekStartDate: Date
    let weekEndDate: Date
    let displayedMonthDate: Date
    let monthTitle: String
    let weekdaySymbols: [String]
    let monthDays: [TimetableTimeScopeDay]
    let yearMonths: [TimetableTimeScopeMonthMark]
    let currentDateText: String
    let weekRangeText: String
    let weekInMonthText: String
    let nextHolidayTitle: String
    let nextHolidayCountdownText: String
    let semesterEndDate: Date?
    let vacationTitle: String
    let vacationStartDate: Date?
    let vacationEndDate: Date?
    let vacationStartText: String
    let vacationCountdownText: String
    let vacationCategory: SchoolCalendarEvent.AcademicCategory?

    static func make(
        currentWeek: Int,
        referenceDate: Date,
        displayedMonthDate requestedDisplayedMonthDate: Date? = nil,
        language: AppLanguagePreference,
        semesterConfig: SemesterRuntimeConfig = SemesterConfig.current,
        configurations: [SemesterRuntimeConfig]? = nil,
        campusID: CampusID = ActiveCampusContext.descriptor.id,
        calendar baseCalendar: Calendar = UserTimetableSettings.calendar
    ) -> TimetableTimeScopeSnapshot {
        var calendar = baseCalendar
        calendar.firstWeekday = 2

        let today = calendar.startOfDay(for: referenceDate)
        let semesterStart = calendar.startOfDay(for: semesterConfig.semesterStartDate)
        let campusEvents = campusID == .bjfu ? semesterConfig.calendarEvents : []
        let weekStart = calendar.startOfDay(for: calendar.date(
            byAdding: .day,
            value: max(currentWeek - 1, 0) * 7,
            to: semesterStart
        ) ?? semesterStart)
        let weekEnd = calendar.date(byAdding: .day, value: 6, to: weekStart) ?? weekStart
        let displayedMonthDate = requestedDisplayedMonthDate.map { calendar.startOfDay(for: $0) } ?? weekStart
        let monthInterval = calendar.dateInterval(of: .month, for: displayedMonthDate)
        let monthStart = monthInterval?.start ?? displayedMonthDate
        let leadingDays = (calendar.component(.weekday, from: monthStart) + 5) % 7
        let gridStart = calendar.date(byAdding: .day, value: -leadingDays, to: monthStart) ?? monthStart
        let monthDays = (0 ..< 42).compactMap { offset -> TimetableTimeScopeDay? in
            guard let date = calendar.date(byAdding: .day, value: offset, to: gridStart) else { return nil }
            let startOfDay = calendar.startOfDay(for: date)
            let event = AcademicCalendarEvents.event(
                on: startOfDay,
                campusEvents: campusEvents,
                calendar: calendar
            )
            return TimetableTimeScopeDay(
                date: startOfDay,
                dayNumber: calendar.component(.day, from: startOfDay),
                isInDisplayedMonth: calendar.isDate(startOfDay, equalTo: displayedMonthDate, toGranularity: .month),
                isToday: calendar.isDate(startOfDay, inSameDayAs: today),
                isInCurrentWeek: startOfDay >= weekStart && startOfDay <= weekEnd,
                event: event
            )
        }

        let weekMonthStart = calendar.dateInterval(of: .month, for: weekStart)?.start ?? weekStart
        let weekMonthLeadingDays = (calendar.component(.weekday, from: weekMonthStart) + 5) % 7
        let weekRow = max(1, ((calendar.component(.day, from: weekStart) + weekMonthLeadingDays - 1) / 7) + 1)
        let semesterEndEvent = campusEvents.first { $0.academicCategory == .semesterEnd }
        let semesterEnd = semesterEndEvent?.endDate.map { calendar.startOfDay(for: $0) }
        let vacationEvent = campusEvents
            .filter(\.isVacation)
            .sorted { ($0.startDate ?? .distantFuture) < ($1.startDate ?? .distantFuture) }
            .first
        let vacationStart = vacationEvent?.startDate.map { calendar.startOfDay(for: $0) }
        let vacationEnd = vacationEvent?.endDate.map { calendar.startOfDay(for: $0) }
        let yearMonths = makeYearMonths(
            displayedMonthDate: displayedMonthDate,
            semesterConfig: semesterConfig,
            configurations: configurations ?? [semesterConfig],
            calendar: calendar
        )

        let nextHoliday = AcademicCalendarEvents.nextHoliday(
            from: today,
            campusEvents: campusEvents,
            calendar: calendar
        )

        let nextHolidayTitle = nextHoliday?.title ?? L10n.text("暂无已配置假期", language: language)
        let nextHolidayCountdownText: String = {
            guard let startDate = nextHoliday?.startDate else {
                return L10n.text("校历更新后显示", language: language)
            }
            return countdownText(
                prefix: nextHolidayTitle,
                targetDate: startDate,
                today: today,
                calendar: calendar,
                language: language
            )
        }()

        return TimetableTimeScopeSnapshot(
            configuration: semesterConfig,
            configurations: configurations ?? [semesterConfig],
            campusID: campusID,
            calendar: calendar,
            referenceDate: today,
            currentWeek: currentWeek,
            weekStartDate: weekStart,
            weekEndDate: weekEnd,
            displayedMonthDate: displayedMonthDate,
            monthTitle: monthTitle(for: displayedMonthDate, calendar: calendar, language: language),
            weekdaySymbols: ["一", "二", "三", "四", "五", "六", "日"],
            monthDays: monthDays,
            yearMonths: yearMonths,
            currentDateText: currentDateText(for: today, language: language),
            weekRangeText: shortDateRange(from: weekStart, to: weekEnd, language: language),
            weekInMonthText: L10n.text("本周位于本月第 %d 周", language: language, weekRow),
            nextHolidayTitle: nextHolidayTitle,
            nextHolidayCountdownText: nextHolidayCountdownText,
            semesterEndDate: semesterEnd,
            vacationTitle: vacationEvent?.title ?? L10n.text("假期", language: language),
            vacationStartDate: vacationStart,
            vacationEndDate: vacationEnd,
            vacationStartText: vacationStart.map { shortDate(for: $0, language: language) }
                ?? L10n.text("校历更新后显示", language: language),
            vacationCountdownText: vacationStart.map {
                countdownText(
                    prefix: vacationEvent?.title ?? L10n.text("假期", language: language),
                    targetDate: $0,
                    today: today,
                    calendar: calendar,
                    language: language
                )
            } ?? L10n.text("校历更新后显示", language: language),
            vacationCategory: vacationEvent?.academicCategory
        )
    }

    func displayingMonth(_ date: Date, language: AppLanguagePreference) -> Self {
        Self.make(currentWeek: currentWeek, referenceDate: referenceDate, displayedMonthDate: date,
                  language: language, semesterConfig: configuration, configurations: configurations,
                  campusID: campusID, calendar: calendar)
    }

    private static func makeYearMonths(
        displayedMonthDate: Date,
        semesterConfig: SemesterRuntimeConfig,
        configurations: [SemesterRuntimeConfig],
        calendar: Calendar
    ) -> [TimetableTimeScopeMonthMark] {
        let semesterRanges = configurations.compactMap { config -> (start: Date, end: Date)? in
            let start = calendar.startOfDay(for: config.semesterStartDate)
            let semesterEnd = config.calendarEvents
                .first { $0.academicCategory == .semesterEnd }?
                .endDate
                .map { calendar.startOfDay(for: $0) }
            let end = semesterEnd
                ?? calendar.date(byAdding: .day, value: config.supportedWeeks * 7, to: start)
                ?? start
            return (start, end)
        }
        let vacations = configurations
            .flatMap(\.calendarEvents)
            .filter(\.isVacation)
            .compactMap { event -> (start: Date, end: Date, category: SchoolCalendarEvent.AcademicCategory?)? in
                guard let start = event.startDate, let end = event.endDate else { return nil }
                return (calendar.startOfDay(for: start), calendar.startOfDay(for: end), event.academicCategory)
            }

        let semesterStart = calendar.startOfDay(for: semesterConfig.semesterStartDate)
        let semesterComponents = calendar.dateComponents([.year, .month], from: semesterStart)
        let semesterYear = semesterComponents.year ?? calendar.component(.year, from: displayedMonthDate)
        let semesterMonth = semesterComponents.month ?? 9
        let academicYearStart = semesterMonth >= 9 ? semesterYear : semesterYear - 1

        let hasKnownVacations = !vacations.isEmpty
        return (1 ... 12).compactMap { month in
            let year = month >= 9 ? academicYearStart : academicYearStart + 1
            guard let monthStart = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
                  let monthEnd = calendar.date(byAdding: .month, value: 1, to: monthStart)
            else { return nil }
            let knownInSemester = semesterRanges.contains { intervalsOverlap(monthStart, monthEnd, $0.start, $0.end) }
            let knownVacation = vacations.first { intervalsOverlap(monthStart, monthEnd, $0.start, $0.end) }
            let fallback = hasKnownVacations ? academicYearFallback(for: month) : nil
            let isInSemester = knownInSemester
                || (fallback == .semester && knownVacation == nil)
            let isInVacation = knownVacation != nil
                || fallback == .winterBreak
                || fallback == .summerBreak
            let vacationCategory = knownVacation?.category
                ?? (fallback == .winterBreak ? .winterBreak : (fallback == .summerBreak ? .summerBreak : nil))
            return
                TimetableTimeScopeMonthMark(
                    year: year,
                    month: month,
                    label: "\(month)",
                    isDisplayedMonth: calendar.isDate(monthStart, equalTo: displayedMonthDate, toGranularity: .month),
                    isInSemester: isInSemester,
                    isInVacation: isInVacation,
                    vacationCategory: vacationCategory
                )
        }
    }

    private enum AcademicYearFallback: Equatable {
        case semester
        case winterBreak
        case summerBreak
    }

    private static func academicYearFallback(for month: Int) -> AcademicYearFallback {
        switch month {
        case 1, 2:
            return .winterBreak
        case 3, 4, 5, 6:
            return .semester
        case 7, 8:
            return .summerBreak
        default:
            return .semester
        }
    }

    private static func intervalsOverlap(_ firstStart: Date, _ firstEnd: Date, _ secondStart: Date,
                                         _ secondEnd: Date) -> Bool {
        firstStart < secondEnd && secondStart < firstEnd
    }

    private static func countdownText(
        prefix: String,
        targetDate: Date,
        today: Date,
        calendar: Calendar,
        language: AppLanguagePreference
    ) -> String {
        let target = calendar.startOfDay(for: targetDate)
        let days = calendar.dateComponents([.day], from: today, to: target).day ?? 0
        if days < 0 {
            return L10n.text("%@已开始", language: language, prefix)
        }
        if days == 0 {
            return L10n.text("%@今天开始", language: language, prefix)
        }
        return L10n.text("%@还有 %d 天", language: language, prefix, days)
    }

    private static func currentDateText(for date: Date, language: AppLanguagePreference) -> String {
        TimetableClock.formatter(DateFormatters.fullDateWithWeekday(language: language)).string(from: date)
    }

    private static func monthTitle(for date: Date, calendar: Calendar, language: AppLanguagePreference) -> String {
        let formatter = DateFormatters.monthYear(language: language)
        formatter.calendar = calendar
        return formatter.string(from: date)
    }

    private static func shortDateRange(from start: Date, to end: Date, language: AppLanguagePreference) -> String {
        "\(shortDate(for: start, language: language)) - \(shortDate(for: end, language: language))"
    }

    private static func shortDate(for date: Date, language: AppLanguagePreference) -> String {
        TimetableClock.formatter(DateFormatters.chineseDay(language: language)).string(from: date)
    }
}

struct TimetableTimeScopeDay: Identifiable, Equatable {
    let date: Date
    let dayNumber: Int
    let isInDisplayedMonth: Bool
    let isToday: Bool
    let isInCurrentWeek: Bool
    let event: SchoolCalendarEvent?

    var id: TimeInterval {
        date.timeIntervalSince1970
    }
}

struct TimetableTimeScopeMonthMark: Identifiable, Equatable {
    let year: Int
    let month: Int
    let label: String
    let isDisplayedMonth: Bool
    let isInSemester: Bool
    let isInVacation: Bool
    let vacationCategory: SchoolCalendarEvent.AcademicCategory?

    var id: String { String(format: "%04d-%02d", year, month) }
}

nonisolated enum TimetableTimeScopeConfigurationResolver {
    static func configuration(
        for referenceDate: Date,
        configurations: [SemesterRuntimeConfig],
        calendar: Calendar = UserTimetableSettings.calendar
    ) -> SemesterRuntimeConfig? {
        let day = calendar.startOfDay(for: referenceDate)
        let sorted = configurations.sorted { $0.semesterStartDate < $1.semesterStartDate }
        if let teaching = sorted.first(where: { configuration in
            let start = calendar.startOfDay(for: configuration.semesterStartDate)
            let end = configuration.calendarEvents
                .first { $0.academicCategory == .semesterEnd }?
                .endDate
                .map { calendar.startOfDay(for: $0) }
            return day >= start && end.map { day <= $0 } == true
        }) {
            return teaching
        }
        return sorted.first { calendar.startOfDay(for: $0.semesterStartDate) > day }
            ?? sorted.last
    }
}

enum TimetableTimeScopePresentation: Equatable {
    case standalone
    case embedded
}

struct TimetableTimeScopeView: View {
    @Query private var courses: [Course]
    @Environment(\.leafyControlScale) private var leafyControlScale
    @Environment(\.leafyThemeColorPreference) private var themeColorPreference
    @Environment(\.leafyLanguage) private var leafyLanguage

    let snapshot: TimetableTimeScopeSnapshot
    let presentation: TimetableTimeScopePresentation

    @State private var hasAppeared = false
    @State private var isGatherOverlayVisible = true
    @State private var displayedSnapshot: TimetableTimeScopeSnapshot
    @State private var monthTransitionDirection = 1
    @State private var fixedYearMonths: [TimetableTimeScopeMonthMark]

    init(
        snapshot: TimetableTimeScopeSnapshot,
        presentation: TimetableTimeScopePresentation = .standalone
    ) {
        self.snapshot = snapshot
        self.presentation = presentation
        _displayedSnapshot = State(initialValue: snapshot)
        _fixedYearMonths = State(initialValue: snapshot.yearMonths)
    }

    var body: some View {
        Group {
            switch presentation {
            case .standalone:
                standaloneContent
            case .embedded:
                embeddedContent
            }
        }
        .onChange(of: leafyLanguage) { _, newLanguage in
            displayedSnapshot = makeDisplayedSnapshot(
                displayedMonthDate: displayedSnapshot.displayedMonthDate,
                language: newLanguage
            )
        }
        .onChange(of: snapshot) { _, newSnapshot in
            fixedYearMonths = newSnapshot.yearMonths
            displayedSnapshot = makeDisplayedSnapshot(
                displayedMonthDate: displayedSnapshot.displayedMonthDate,
                language: leafyLanguage,
                baseSnapshot: newSnapshot
            )
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 0.42)) {
                hasAppeared = true
            }
            guard presentation == .standalone else {
                isGatherOverlayVisible = false
                return
            }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(520))
                withAnimation(.easeOut(duration: 0.16)) {
                    isGatherOverlayVisible = false
                }
            }
        }
    }

    private var standaloneContent: some View {
        ZStack {
            LeafyPageBackground()
                .ignoresSafeArea()

            AppTheme.background.opacity(0.82)
                .ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                timeScopeContent
                    .padding(.horizontal, AppSpacing.page)
                    .padding(.top, 28 * leafyControlScale)
                    .padding(.bottom, 48 * leafyControlScale)
            }

            if isGatherOverlayVisible {
                TimetableTimeScopeCornerGatherOverlay(isGathered: hasAppeared)
                    .transition(.opacity)
            }
        }
        .navigationTitle("年度视图")
        .leafyInlineNavigationTitle()
    }

    private var embeddedContent: some View {
        timeScopeContent
    }

    private var timeScopeContent: some View {
        VStack(spacing: AppSpacing.card) {
            if presentation == .standalone { header }
            monthCalendar
            yearStrip
            summaryCards
            if let end = displayedSnapshot.semesterEndDate,
               let count = SemesterRecap.days(
                   courses: courses,
                   configuration: displayedSnapshot.configuration,
                   end: end,
                   now: Date()
               ) {
                HStack(spacing: 16) {
                    ForestSprout().frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("学期回顾").font(.headline)
                        Text("这个学期，课表里有 \(count) 天安排了课程。").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                }.padding().leafyCardStyle()
            }
        }
    }

    private var header: some View {
        Text(displayedSnapshot.currentDateText)
            .font(.system(size: 13 * leafyControlScale, weight: .medium))
            .foregroundStyle(AppTheme.secondaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var summaryCards: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: AppSpacing.compact) {
                scopeMetricCard(
                    icon: "calendar.day.timeline.left",
                    title: "第 \(displayedSnapshot.currentWeek) 周",
                    value: displayedSnapshot.weekInMonthText,
                    detail: displayedSnapshot.weekRangeText,
                    tint: AppTheme.accent(for: themeColorPreference)
                )
                scopeMetricCard(
                    icon: "sparkles",
                    title: displayedSnapshot.nextHolidayTitle,
                    value: displayedSnapshot.nextHolidayCountdownText,
                    detail: "下一个假期",
                    tint: AppTheme.warning
                )
                scopeMetricCard(
                    icon: vacationIcon,
                    title: displayedSnapshot.vacationTitle,
                    value: displayedSnapshot.vacationCountdownText,
                    detail: vacationDetail,
                    tint: vacationTint
                )
            }

            VStack(spacing: AppSpacing.compact) {
                scopeMetricCard(
                    icon: "calendar.day.timeline.left",
                    title: "第 \(displayedSnapshot.currentWeek) 周",
                    value: displayedSnapshot.weekInMonthText,
                    detail: displayedSnapshot.weekRangeText,
                    tint: AppTheme.accent(for: themeColorPreference)
                )
                scopeMetricCard(
                    icon: "sparkles",
                    title: displayedSnapshot.nextHolidayTitle,
                    value: displayedSnapshot.nextHolidayCountdownText,
                    detail: "下一个假期",
                    tint: AppTheme.warning
                )
                scopeMetricCard(
                    icon: vacationIcon,
                    title: displayedSnapshot.vacationTitle,
                    value: displayedSnapshot.vacationCountdownText,
                    detail: vacationDetail,
                    tint: vacationTint
                )
            }
        }
    }

    private var vacationIcon: String {
        displayedSnapshot.vacationCategory == .winterBreak ? "snowflake" : "sun.max.fill"
    }

    private var vacationTint: Color {
        displayedSnapshot.vacationCategory == .winterBreak ? Color.cyan : Color.yellow
    }

    private var vacationDetail: String {
        guard displayedSnapshot.vacationStartDate != nil else {
            return L10n.text("等待学校校历", language: leafyLanguage)
        }
        return L10n.text("%@ 开始", language: leafyLanguage, displayedSnapshot.vacationStartText)
    }

    private var showsWinterBreakLegend: Bool {
        fixedYearMonths.contains { $0.isInVacation && $0.vacationCategory == .winterBreak }
    }

    private var showsSummerBreakLegend: Bool {
        fixedYearMonths.contains { $0.isInVacation && $0.vacationCategory == .summerBreak }
    }

    private func scopeMetricCard(icon: String, title: String, value: String, detail: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 8 * leafyControlScale) {
            HStack(spacing: 7 * leafyControlScale) {
                Image(systemName: icon)
                    .font(.system(size: 13 * leafyControlScale, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 23 * leafyControlScale, height: 23 * leafyControlScale)
                    .background(tint.opacity(0.14), in: Circle())

                Text(title)
                    .font(.system(size: 12 * leafyControlScale, weight: .semibold))
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }

            Text(value)
                .font(.system(size: 17 * leafyControlScale, weight: .bold))
                .foregroundStyle(AppTheme.primaryText)
                .lineLimit(2)
                .minimumScaleFactor(0.78)

            Text(detail)
                .font(.system(size: 11 * leafyControlScale, weight: .medium))
                .foregroundStyle(AppTheme.tertiaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(13 * leafyControlScale)
        .background(AppTheme.cardBackground, in: RoundedRectangle(cornerRadius: AppRadius.medium, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: AppRadius.medium, style: .continuous)
                .stroke(AppTheme.separator, lineWidth: 1)
        )
        .opacity(hasAppeared ? 1 : 0)
        .offset(y: hasAppeared ? 0 : 10 * leafyControlScale)
    }

    private var monthCalendar: some View {
        TimetableTimeScopeMonthCalendar(
            snapshot: displayedSnapshot,
            hasAppeared: hasAppeared,
            monthTransitionDirection: monthTransitionDirection,
            onChangeMonth: changeDisplayedMonth
        )
    }

    private var yearStrip: some View {
        VStack(alignment: .leading, spacing: AppSpacing.compact) {
            HStack {
                Text("年份缩略")
                    .font(.system(size: 17 * leafyControlScale, weight: .bold))
                    .foregroundStyle(AppTheme.primaryText)
                Spacer()
                HStack(spacing: 10 * leafyControlScale) {
                    legendDot(color: AppTheme.accent(for: themeColorPreference), title: "学期")
                    if showsWinterBreakLegend {
                        legendDot(color: Color.cyan, title: "寒假")
                    }
                    if showsSummerBreakLegend {
                        legendDot(color: Color.yellow, title: "暑假")
                    }
                }
            }

            HStack(spacing: 4 * leafyControlScale) {
                ForEach(fixedYearMonths) { mark in
                    TimetableTimeScopeMonthMarkView(
                        mark: mark,
                        displayedMonthDate: displayedSnapshot.displayedMonthDate
                    )
                }
            }
            .frame(height: 52 * leafyControlScale)
        }
        .padding(16 * leafyControlScale)
        .background(AppTheme.cardBackground, in: RoundedRectangle(cornerRadius: AppRadius.large, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: AppRadius.large, style: .continuous)
                .stroke(AppTheme.separator, lineWidth: 1)
        )
        .opacity(hasAppeared ? 1 : 0)
        .offset(y: hasAppeared ? 0 : 16 * leafyControlScale)
        .animation(.spring(response: 0.42, dampingFraction: 0.9).delay(0.18), value: hasAppeared)
    }

    private func legendDot(color: Color, title: String) -> some View {
        HStack(spacing: 4 * leafyControlScale) {
            Circle()
                .fill(color)
                .frame(width: 7 * leafyControlScale, height: 7 * leafyControlScale)
            Text(title)
                .font(.system(size: 10 * leafyControlScale, weight: .medium))
                .foregroundStyle(AppTheme.secondaryText)
        }
    }

    private func changeDisplayedMonth(by delta: Int) {
        guard let nextMonth = UserTimetableSettings.calendar.date(
            byAdding: .month,
            value: delta,
            to: displayedSnapshot.displayedMonthDate
        ) else {
            return
        }

        monthTransitionDirection = delta > 0 ? 1 : -1
        let nextSnapshot = makeDisplayedSnapshot(displayedMonthDate: nextMonth, language: leafyLanguage)
        withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) {
            displayedSnapshot = nextSnapshot
        }
    }

    private func makeDisplayedSnapshot(
        displayedMonthDate: Date,
        language: AppLanguagePreference,
        baseSnapshot: TimetableTimeScopeSnapshot? = nil
    ) -> TimetableTimeScopeSnapshot {
        let sourceSnapshot = baseSnapshot ?? snapshot
        return sourceSnapshot.displayingMonth(displayedMonthDate, language: language)
    }
}

struct TimetableTimeScopeMonthCalendar: View {
    @Environment(\.leafyControlScale) private var leafyControlScale
    @Environment(\.leafyThemeColorPreference) private var themeColorPreference
    @Environment(\.leafyLanguage) private var leafyLanguage

    let snapshot: TimetableTimeScopeSnapshot
    let hasAppeared: Bool
    let monthTransitionDirection: Int
    let onChangeMonth: (Int) -> Void

    @State private var monthDragTranslation: CGFloat = 0

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(minimum: 28), spacing: 6 * leafyControlScale), count: 7)
    }

    var body: some View {
        monthCalendarContent
            .overlay {
                TimetableHorizontalPanGesture(
                    onChanged: { monthDragTranslation = $0 },
                    onEnded: finishMonthSwipe
                )
            }
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment:
                    onChangeMonth(1)
                case .decrement:
                    onChangeMonth(-1)
                @unknown default:
                    break
                }
            }
    }

    private var monthCalendarContent: some View {
        VStack(alignment: .leading, spacing: AppSpacing.compact) {
            monthCalendarHeader
            monthWeekdayGrid
            monthDayGrid
        }
        .padding(16 * leafyControlScale)
        .background(AppTheme.cardBackground, in: RoundedRectangle(cornerRadius: AppRadius.large, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: AppRadius.large, style: .continuous)
                .stroke(AppTheme.separator, lineWidth: 1)
        )
    }

    private var monthCalendarHeader: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4 * leafyControlScale) {
                Text(snapshot.monthTitle)
                    .font(.system(size: 22 * leafyControlScale, weight: .bold))
                    .foregroundStyle(AppTheme.primaryText)
                Text(L10n.text("本周范围 %@", language: leafyLanguage, snapshot.weekRangeText))
                    .font(.system(size: 12 * leafyControlScale, weight: .medium))
                    .foregroundStyle(AppTheme.secondaryText)
            }

            Spacer(minLength: AppSpacing.compact)

            Label(L10n.text("滑动切换", language: leafyLanguage), systemImage: "arrow.left.and.right")
                .font(.system(size: 12 * leafyControlScale, weight: .semibold))
                .foregroundStyle(AppTheme.accentEmphasis(for: themeColorPreference))
                .padding(.horizontal, 10 * leafyControlScale)
                .padding(.vertical, 6 * leafyControlScale)
                .background(AppTheme.accentSoft(for: themeColorPreference), in: Capsule())
                .labelStyle(.titleAndIcon)
        }
    }

    private var monthWeekdayGrid: some View {
        LazyVGrid(columns: columns, spacing: 6 * leafyControlScale) {
            ForEach(snapshot.weekdaySymbols, id: \.self) { symbol in
                Text(symbol)
                    .font(.system(size: 11 * leafyControlScale, weight: .semibold))
                    .foregroundStyle(AppTheme.tertiaryText)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var monthDayGrid: some View {
        ZStack {
            LazyVGrid(columns: columns, spacing: 6 * leafyControlScale) {
                ForEach(Array(snapshot.monthDays.enumerated()), id: \.element.id) { index, day in
                    TimetableTimeScopeDayCell(day: day)
                        .frame(minHeight: 42 * leafyControlScale)
                        .opacity(hasAppeared ? 1 : 0)
                        .scaleEffect(hasAppeared ? 1 : 0.9)
                        .animation(
                            .spring(response: 0.36, dampingFraction: 0.9).delay(Double(index) * 0.012),
                            value: hasAppeared
                        )
                }
            }
            .id(snapshot.displayedMonthDate)
            .transition(monthGridTransition)
        }
        .clipped()
        .offset(x: limitedMonthDragOffset)
    }

    private var limitedMonthDragOffset: CGFloat {
        let maxOffset = 92 * leafyControlScale
        return min(max(monthDragTranslation * 0.58, -maxOffset), maxOffset)
    }

    private var monthGridTransition: AnyTransition {
        let insertionEdge: Edge = monthTransitionDirection > 0 ? .trailing : .leading
        let removalEdge: Edge = monthTransitionDirection > 0 ? .leading : .trailing
        return .asymmetric(
            insertion: .move(edge: insertionEdge).combined(with: .opacity),
            removal: .move(edge: removalEdge).combined(with: .opacity)
        )
    }

    private func finishMonthSwipe(translation: CGFloat, velocity: CGFloat) {
        let projectedDistance = translation + velocity * 0.15
        let effectiveDistance = abs(projectedDistance) > abs(translation) ? projectedDistance : translation

        withAnimation(.easeOut(duration: 0.18)) {
            monthDragTranslation = 0
        }

        guard abs(effectiveDistance) > 34 * leafyControlScale else { return }
        onChangeMonth(effectiveDistance < 0 ? 1 : -1)
    }
}

private struct TimetableHorizontalPanGesture: UIViewRepresentable {
    let onChanged: (CGFloat) -> Void
    let onEnded: (_ translation: CGFloat, _ velocity: CGFloat) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onChanged: onChanged, onEnded: onEnded)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isAccessibilityElement = false

        let panGesture = UIPanGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handlePan(_:))
        )
        panGesture.cancelsTouchesInView = false
        panGesture.delegate = context.coordinator
        view.addGestureRecognizer(panGesture)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onChanged = onChanged
        context.coordinator.onEnded = onEnded
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onChanged: (CGFloat) -> Void
        var onEnded: (_ translation: CGFloat, _ velocity: CGFloat) -> Void

        init(
            onChanged: @escaping (CGFloat) -> Void,
            onEnded: @escaping (_ translation: CGFloat, _ velocity: CGFloat) -> Void
        ) {
            self.onChanged = onChanged
            self.onEnded = onEnded
        }

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            let translation = gesture.translation(in: gesture.view).x
            switch gesture.state {
            case .changed:
                onChanged(translation)
            case .ended:
                onEnded(translation, gesture.velocity(in: gesture.view).x)
            case .cancelled, .failed:
                onEnded(0, 0)
            default:
                break
            }
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let panGesture = gestureRecognizer as? UIPanGestureRecognizer else { return true }
            let velocity = panGesture.velocity(in: panGesture.view)
            return abs(velocity.x) > abs(velocity.y)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}

struct TimetableTimeScopeCornerGatherOverlay: View {
    @Environment(\.leafyControlScale) private var leafyControlScale
    @Environment(\.colorScheme) private var colorScheme

    let isGathered: Bool

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let target = CGPoint(
                x: size.width * 0.5,
                y: min(max(size.height * 0.34, 220 * leafyControlScale), size.height * 0.5)
            )
            let panelSize = CGSize(width: size.width * 0.5 + 2, height: size.height * 0.5 + 2)

            ZStack {
                cornerPanel(
                    from: CGPoint(x: panelSize.width * 0.5, y: panelSize.height * 0.5),
                    target: target,
                    panelSize: panelSize
                )
                cornerPanel(
                    from: CGPoint(x: size.width - panelSize.width * 0.5, y: panelSize.height * 0.5),
                    target: target,
                    panelSize: panelSize
                )
                cornerPanel(
                    from: CGPoint(x: panelSize.width * 0.5, y: size.height - panelSize.height * 0.5),
                    target: target,
                    panelSize: panelSize
                )
                cornerPanel(
                    from: CGPoint(x: size.width - panelSize.width * 0.5, y: size.height - panelSize.height * 0.5),
                    target: target,
                    panelSize: panelSize
                )
            }
            .frame(width: size.width, height: size.height)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private func cornerPanel(from start: CGPoint, target: CGPoint, panelSize: CGSize) -> some View {
        RoundedRectangle(cornerRadius: isGathered ? AppRadius.large : 0, style: .continuous)
            .fill(panelFill)
            .frame(
                width: isGathered ? 34 * leafyControlScale : panelSize.width,
                height: isGathered ? 34 * leafyControlScale : panelSize.height
            )
            .position(isGathered ? target : start)
            .opacity(isGathered ? 0 : 1)
            .scaleEffect(isGathered ? 0.36 : 1)
    }

    private var panelFill: Color {
        colorScheme == .dark ? AppTheme.background.opacity(0.96) : AppTheme.cardBackground.opacity(0.96)
    }
}

struct TimetableTimeScopeDayCell: View {
    @Environment(\.leafyControlScale) private var leafyControlScale
    @Environment(\.leafyThemeColorPreference) private var themeColorPreference

    let day: TimetableTimeScopeDay

    var body: some View {
        VStack(spacing: 3 * leafyControlScale) {
            Text("\(day.dayNumber)")
                .font(.system(
                    size: 14 * leafyControlScale,
                    weight: day.isToday || day.isInCurrentWeek ? .bold : .medium
                ))
                .foregroundStyle(foreground)
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Circle()
                .fill(eventDotColor)
                .frame(width: 4 * leafyControlScale, height: 4 * leafyControlScale)
                .opacity(day.event == nil ? 0 : 1)
        }
        .frame(maxWidth: .infinity, minHeight: 42 * leafyControlScale)
        .background(background, in: RoundedRectangle(cornerRadius: AppRadius.small, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: AppRadius.small, style: .continuous)
                .stroke(strokeColor, lineWidth: day.isToday ? 1.2 : 1)
        )
        .opacity(day.isInDisplayedMonth ? 1 : 0.34)
    }

    private var foreground: Color {
        if day.isToday {
            return AppTheme.textOnAccent(for: themeColorPreference)
        }
        if day.isInCurrentWeek {
            return AppTheme.accentEmphasis(for: themeColorPreference)
        }
        return AppTheme.primaryText
    }

    private var background: Color {
        if day.isToday {
            return AppTheme.accent(for: themeColorPreference)
        }
        if day.isInCurrentWeek {
            return AppTheme.accentSoft(for: themeColorPreference).opacity(0.9)
        }
        switch day.event?.academicCategory {
        case .winterBreak:
            return Color.cyan.opacity(0.16)
        case .summerBreak:
            return Color.yellow.opacity(0.18)
        case .importantDate, .semesterEnd:
            return AppTheme.fill.opacity(0.72)
        case .publicHoliday, nil:
            break
        }
        if day.event?.kind == .holiday {
            return AppTheme.accentSoft(for: themeColorPreference).opacity(0.64)
        }
        if day.event?.kind == .closure {
            return AppTheme.warning.opacity(0.15)
        }
        if day.event?.kind == .solarTerm {
            return solarTermFill
        }
        return AppTheme.fill.opacity(0.55)
    }

    private var strokeColor: Color {
        if day.isToday {
            return AppTheme.accentEmphasis(for: themeColorPreference).opacity(0.45)
        }
        if day.isInCurrentWeek {
            return AppTheme.accent(for: themeColorPreference).opacity(0.24)
        }
        return AppTheme.separator
    }

    private var eventDotColor: Color {
        if day.isToday {
            return AppTheme.textOnAccent(for: themeColorPreference)
        }
        switch day.event?.academicCategory {
        case .winterBreak:
            return Color.cyan.opacity(0.82)
        case .summerBreak:
            return Color.yellow.opacity(0.86)
        case .importantDate, .semesterEnd:
            return AppTheme.secondaryText
        case .publicHoliday, nil:
            break
        }
        switch day.event?.kind {
        case .holiday:
            return AppTheme.accentEmphasis(for: themeColorPreference)
        case .closure:
            return AppTheme.warning
        case .solarTerm:
            return solarTermAccent
        case nil:
            return AppTheme.warning
        }
    }

    private var solarTermFill: Color {
        switch day.event?.solarTermSeason {
        case .spring:
            return Color.green.opacity(0.18)
        case .summer:
            return Color.yellow.opacity(0.22)
        case .autumn:
            return Color.orange.opacity(0.20)
        case .winter:
            return Color.cyan.opacity(0.18)
        case nil:
            return AppTheme.fill.opacity(0.82)
        }
    }

    private var solarTermAccent: Color {
        switch day.event?.solarTermSeason {
        case .spring:
            return Color.green.opacity(0.82)
        case .summer:
            return Color.yellow.opacity(0.86)
        case .autumn:
            return Color.orange.opacity(0.86)
        case .winter:
            return Color.cyan.opacity(0.82)
        case nil:
            return AppTheme.secondaryText
        }
    }
}

struct TimetableTimeScopeMonthMarkView: View {
    @Environment(\.leafyControlScale) private var leafyControlScale
    @Environment(\.leafyThemeColorPreference) private var themeColorPreference

    let mark: TimetableTimeScopeMonthMark
    let displayedMonthDate: Date

    private var isDisplayed: Bool {
        guard let monthDate = UserTimetableSettings.calendar.date(
            from: DateComponents(year: mark.year, month: mark.month, day: 1)
        ) else { return mark.isDisplayedMonth }
        return UserTimetableSettings.calendar.isDate(monthDate, equalTo: displayedMonthDate, toGranularity: .month)
    }

    var body: some View {
        VStack(spacing: 5 * leafyControlScale) {
            RoundedRectangle(cornerRadius: 5 * leafyControlScale, style: .continuous)
                .fill(fill)
                .overlay(
                    RoundedRectangle(cornerRadius: 5 * leafyControlScale, style: .continuous)
                        .stroke(stroke, lineWidth: isDisplayed ? 1.4 : 1)
                )
                .frame(height: 25 * leafyControlScale)

            Text(mark.label)
                .font(.system(size: 9 * leafyControlScale, weight: isDisplayed ? .bold : .medium))
                .foregroundStyle(isDisplayed ? AppTheme.accentEmphasis(for: themeColorPreference) : AppTheme
                    .tertiaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.68)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var fill: Color {
        if mark.isInSemester {
            return AppTheme.accentSoft(for: themeColorPreference).opacity(0.82)
        }
        if mark.isInVacation {
            return mark.vacationCategory == .winterBreak
                ? Color.cyan.opacity(0.42)
                : Color.yellow.opacity(0.44)
        }
        return AppTheme.fill.opacity(0.62)
    }

    private var stroke: Color {
        isDisplayed ? AppTheme.accentEmphasis(for: themeColorPreference) : AppTheme.separator
    }

    private var accessibilityText: String {
        let state: String
        if mark.isInSemester {
            state = "学期"
        } else if mark.isInVacation {
            state = mark.vacationCategory == .winterBreak ? "寒假" : "暑假"
        } else {
            state = "普通月份"
        }
        let displayed = isDisplayed ? "，当前显示" : ""
        return "\(mark.month) 月，\(state)\(displayed)"
    }
}

enum SemesterRecap {
    static func days(courses: [Course], configuration: SemesterRuntimeConfig, end: Date, now: Date) -> Int? {
        let calendar = UserTimetableSettings.calendar
        let start = calendar.startOfDay(for: configuration.semesterStartDate)
        guard configuration.isUsable, calendar.startOfDay(for: now) > end, end >= start else { return nil }
        var days = Set<Date>()
        for course in courses
            where course.sourceSemesterID == configuration.semesterID && (1 ... 7).contains(course.dayOfWeek) {
            for week in course.weeks where (1 ... SemesterConfig.timetableWeekCapacity).contains(week) {
                if let day = calendar.date(byAdding: .day, value: (week - 1) * 7 + course.dayOfWeek - 1, to: start),
                   day <= end { days.insert(day) }
            }
        }
        return days.isEmpty ? nil : days.count
    }
}
