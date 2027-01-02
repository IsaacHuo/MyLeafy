import XCTest
import SwiftData
import SwiftUI
@testable import Leafy

@MainActor
final class DesignPolishTests: XCTestCase {
    func testIntroductionAndDeepLinkPriority() {
        XCTAssertEqual(IntroductionRoute.resolve(completed: false, knownUser: false, external: false), .welcome)
        XCTAssertEqual(IntroductionRoute.resolve(completed: false, knownUser: true, external: false), .update)
        for known in [true, false] {
            XCTAssertEqual(IntroductionRoute.resolve(completed: true, knownUser: known, external: false), .normal)
            XCTAssertEqual(IntroductionRoute.resolve(completed: false, knownUser: known, external: true), .normal)
        }
    }

    func testClearingWaitsForExit() {
        XCTAssertFalse(NoteSavePolicy.shouldWrite(original: "原备注", draft: " \n ", leaving: false))
        XCTAssertTrue(NoteSavePolicy.shouldWrite(original: "原备注", draft: " \n ", leaving: true))
        XCTAssertFalse(NoteSavePolicy.shouldWrite(original: "", draft: "   ", leaving: true))
        XCTAssertFalse(NoteSavePolicy.shouldWrite(original: "原备注", draft: " 原备注 ", leaving: false))
        XCTAssertTrue(NoteSavePolicy.shouldWrite(original: "原备注", draft: "新备注", leaving: false))
    }

    func testRecapCountsScheduledDaysOnlyAfterTermEnds() throws {
        let config = SemesterRuntimeConfig.builtIn
        let start = config.semesterStartDate
        let calendar = UserTimetableSettings.calendar
        let end = try XCTUnwrap(calendar.date(byAdding: .day, value: 8, to: start))
        let later = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: end))
        func course(_ semester: String) -> Course {
            Course(
                courseName: "测试",
                teacher: "",
                room: "",
                dayOfWeek: 1,
                weeks: [1, 2, 3],
                duration: [1, 2],
                sourceSemesterID: semester
            )
        }
        let courses = [course(config.semesterID), course(config.semesterID)]
        XCTAssertNil(SemesterRecap.days(courses: courses, configuration: config, end: end, now: end))
        XCTAssertNil(SemesterRecap.days(courses: [course("other")], configuration: config, end: end, now: later))
        XCTAssertEqual(SemesterRecap.days(courses: courses, configuration: config, end: end, now: later), 2)
    }

    func testSaveFailureRestoresOriginalAndPreservesSeparateScopes() throws {
        let container = try ModelContainer(
            for: CourseNote.self,
            CourseOccurrenceNote.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        try TimetableLocalEdits.setCourseNote("所有周", courseKey: "a", in: context)
        try TimetableLocalEdits.setOccurrenceNote(
            "本次",
            courseKey: "a",
            occurrenceKey: "a-1",
            week: 1,
            dayOfWeek: 1,
            in: context
        )
        XCTAssertThrowsError(try TimetableLocalEdits.setCourseNote("修改", courseKey: "a", in: context) { _ in
            throw CocoaError(.fileWriteUnknown) })
        XCTAssertEqual(try context.fetch(FetchDescriptor<CourseNote>()).first?.text, "所有周")
        try TimetableLocalEdits.setCourseNote("", courseKey: "a", in: context)
        XCTAssertTrue(try context.fetch(FetchDescriptor<CourseNote>()).isEmpty)
        XCTAssertEqual(try context.fetch(FetchDescriptor<CourseOccurrenceNote>()).first?.text, "本次")
    }

    func testIntroductionRendering() async throws {
        for update in [false, true] {
            for dark in [false, true] {
                let view = LeafyIntroduction(update: update) {}
                    .environment(\.colorScheme, dark ? .dark : .light)
                    .background(dark ? Color.black : Color.white)
                try await capture(
                    view,
                    name: (update ? "update" : "welcome") + (dark ? "-dark" : "-light"),
                    delay: update ? 1600 : 1200
                )
            }
        }
    }

    func testCourseAndCampusRendering() async throws {
        let container = try ModelContainer(
            for: Course.self,
            CourseNote.self,
            CourseOccurrenceNote.self,
            CourseReminderSetting.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let course = Course(
            courseName: "森林生态学",
            teacher: "示例教师",
            room: "学研中心 A0302",
            dayOfWeek: 1,
            weeks: Array(1 ... 16),
            duration: [3, 4]
        )
        container.mainContext.insert(course)
        try container.mainContext.save()
        let detail = CourseDetailSheet(context: .init(course: course, week: 3, day: 1, date: Date()))
            .modelContainer(container).environmentObject(AppNavigationCoordinator())
        try await capture(detail, name: "course-detail")
        let campus = ScrollView {
            VStack(spacing: 16) {
                TeachingCultivationSectionView { _ in }
                ClassroomsSectionView { _ in }
            }.padding()
        }.background(AppTheme.background)
        try await capture(campus, name: "campus-icons")
    }

    private func capture(_ view: some View, name: String, delay: Int = 650) async throws {
        let host = UIHostingController(rootView: view)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        try await Task.sleep(for: .milliseconds(delay))
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            XCTAssertTrue(window.drawHierarchy(in: window.bounds, afterScreenUpdates: true))
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
