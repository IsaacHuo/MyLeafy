import XCTest
import SwiftData
@testable import Leafy

final class SchoolDataRefreshTests: XCTestCase {
    override func tearDown() {
        SchoolDataCache.clearDiscoverCaches()
        TimetableCacheMetadata.clear()
        CampusIdentityStore.clear()
        super.tearDown()
    }

    @MainActor
    func testGradePageReplacesOldMetricsAndPersistsArithmeticAverage() throws {
        activateTemporaryIdentity()
        SchoolDataCache.saveGradeCreditSummary(sampleCreditSummary())
        let fresh = try HTMLParser.parseGradeCreditSummary(html: "<p>算术平均分87.25</p>")
        SchoolDataCache.saveGradeCreditSummary(fresh, fromGradePage: true)
        let restored = try XCTUnwrap(SchoolDataCache.loadGradeCreditSummary())
        XCTAssertEqual(restored.officialArithmeticAverage, 87.25)
        XCTAssertNil(restored.officialGPA)
        XCTAssertNil(restored.officialEarnedCredits)
        XCTAssertNil(restored.officialCreditPoint)
    }

    func testRefreshEventMatchesExplicitAndAllScopes() {
        let event = SchoolDataRefreshEvent([.grades, .exams])

        XCTAssertTrue(event.contains(.grades))
        XCTAssertTrue(event.contains(.exams))
        XCTAssertFalse(event.contains(.teachingPlan))
        XCTAssertTrue(SchoolDataRefreshEvent(.all).contains(.trainingProgram))
    }

    @MainActor
    func testRefreshNotifierIgnoresEmptyScopes() {
        activateTemporaryIdentity()
        let events = observeSchoolDataRefreshEvents {
            SchoolDataRefreshNotifier.post([])
        }

        XCTAssertTrue(events.isEmpty)
    }

    @MainActor
    func testCacheSavesPublishUnifiedRefreshEventsAndUpdateCaches() throws {
        activateTemporaryIdentity()
        let events = try observeSchoolDataRefreshEvents {
            try SchoolDataCache.saveExamSchedule([sampleExam()])
            SchoolDataCache.saveTeachingPlan([sampleTeachingPlan()])
            SchoolDataCache.saveGradeRankings([sampleGradeRanking()])
            SchoolDataCache.saveGradeCreditSummary(sampleCreditSummary())
            SchoolDataCache.saveTrainingProgram(sampleTrainingProgram())
        }

        XCTAssertEqual(events.count, 5)
        XCTAssertTrue(events[0].contains(.exams))
        XCTAssertTrue(events[1].contains(.teachingPlan))
        XCTAssertTrue(events[2].contains(.gradeSupplemental))
        XCTAssertTrue(events[3].contains(.gradeSupplemental))
        XCTAssertTrue(events[4].contains(.trainingProgram))
        XCTAssertEqual(SchoolDataCache.loadExamSchedule().map(\.name), ["高等数学期末"])
        XCTAssertEqual(SchoolDataCache.loadTeachingPlan().map(\.term), ["2025-2026-2"])
        XCTAssertEqual(SchoolDataCache.loadGradeRankings().map(\.term), ["全部学期"])
        XCTAssertEqual(SchoolDataCache.loadGradeCreditSummary()?.totalCredits, 42)
        XCTAssertEqual(SchoolDataCache.loadTrainingProgram()?.title, "培养方案")
        XCTAssertEqual(SchoolDataCache.loadGraduationRequirements().map(\.category), ["总学分"])
    }

    @MainActor
    func testSilentCacheSavesUpdateCachesWithoutPublishingRefreshEvents() throws {
        activateTemporaryIdentity()
        let events = try observeSchoolDataRefreshEvents {
            try SchoolDataCache.saveExamSchedule([sampleExam()], notifies: false)
            SchoolDataCache.saveTeachingPlan([sampleTeachingPlan()], notifies: false)
            SchoolDataCache.saveGradeRankings([sampleGradeRanking()], notifies: false)
            SchoolDataCache.saveGradeCreditSummary(sampleCreditSummary(), notifies: false)
            SchoolDataCache.saveTrainingProgram(sampleTrainingProgram(), notifies: false)
            SchoolDataCache.markGradeDetailsSynced(at: Date(timeIntervalSince1970: 42))
        }

        XCTAssertTrue(events.isEmpty)
        XCTAssertEqual(SchoolDataCache.loadExamSchedule().count, 1)
        XCTAssertEqual(SchoolDataCache.loadTeachingPlan().count, 1)
        XCTAssertEqual(SchoolDataCache.loadGradeRankings().count, 1)
        XCTAssertNotNil(SchoolDataCache.loadGradeCreditSummary())
        XCTAssertNotNil(SchoolDataCache.loadTrainingProgram())
        XCTAssertEqual(SchoolDataCache.lastSyncDate(for: .gradeDetails), Date(timeIntervalSince1970: 42))
    }

    func testRemoteExamMergeRetainsOnlyMissingCompletedCurrentSemesterExams() throws {
        let semesterStart = Calendar.current.startOfDay(for: SemesterConfig.startOfSemesterDate)
        let now = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 10, to: semesterStart))
        let completedMissing = exam(id: 1, courseID: "OLD", name: "已结束考试", dayOffset: 5)
        let futureMissing = exam(id: 2, courseID: "FUTURE", name: "未来考试", dayOffset: 15)
        let previousSemester = exam(id: 3, courseID: "PREVIOUS", name: "上学期考试", dayOffset: -2)
        let cachedDuplicate = exam(
            id: 4,
            courseID: "REMOTE",
            name: "远端考试",
            dayOffset: 6,
            location: "旧地点"
        )
        let remoteReplacement = exam(
            id: 40,
            courseID: "REMOTE",
            name: "远端考试",
            dayOffset: 6,
            location: "新地点"
        )
        let remoteFuture = exam(id: 5, courseID: "NEW", name: "新增考试", dayOffset: 18)

        let merged = SchoolExamScheduleMerger.merge(
            remote: [remoteReplacement, remoteFuture],
            cached: [completedMissing, futureMissing, previousSemester, cachedDuplicate],
            now: now
        )

        XCTAssertEqual(Set(merged.map(\.courseID)), ["OLD", "REMOTE", "NEW"])
        XCTAssertEqual(merged.first { $0.courseID == "REMOTE" }?.id, 40)
        XCTAssertEqual(merged.first { $0.courseID == "REMOTE" }?.location, "新地点")
        XCTAssertFalse(merged.contains { $0.courseID == "FUTURE" })
        XCTAssertFalse(merged.contains { $0.courseID == "PREVIOUS" })
    }

    func testExamProjectionCarriesCompletionTime() throws {
        let exam = exam(id: 9, courseID: "DONE", name: "结课考试", dayOffset: 2)
        let projection = try XCTUnwrap(exam.timetableProjection)
        let afterExam = try XCTUnwrap(Calendar.current.date(byAdding: .hour, value: 1, to: projection.endsAt))

        XCTAssertEqual(projection.endsAt, exam.endsAt)
        XCTAssertTrue(projection.isCompleted(at: afterExam))
        XCTAssertFalse(projection.isCompleted(at: projection.startsAt))
    }

    @MainActor
    func testLiveTimetableRepositoryResolvesActiveCampusContextManager() {
        activateTemporaryIdentity()
        XCTAssertTrue(LiveSchoolTimetableRepository.activeManagerForRefresh() === ActiveCampusContext.networkManager)
    }

    @MainActor
    func testTimetableCacheTracksSyncedSemester() {
        activateTemporaryIdentity()

        TimetableCacheMetadata.lastSyncedSemesterID = "2026-2027-1"
        XCTAssertEqual(TimetableCacheMetadata.lastSyncedSemesterID, "2026-2027-1")

        TimetableCacheMetadata.clear()
        XCTAssertNil(TimetableCacheMetadata.lastSyncedSemesterID)
    }

    @MainActor
    func testVerifiedEmptyGradesClearPreviouslyCachedGrades() throws {
        let schema = Schema([Grade.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let context = container.mainContext
        context.insert(Grade(
            term: "2025-2026-2",
            courseName: "森林生态学",
            credit: "2.0",
            score: "92",
            type: "必修"
        ))
        try context.save()

        try SchoolDataSyncService.persistGrades([], modelContext: context)

        XCTAssertTrue(try context.fetch(FetchDescriptor<Grade>()).isEmpty)
    }

    private func observeSchoolDataRefreshEvents(_ action: () throws -> Void) rethrows -> [SchoolDataRefreshEvent] {
        var events: [SchoolDataRefreshEvent] = []
        let observer = NotificationCenter.default.addObserver(
            forName: .schoolDataDidRefresh,
            object: nil,
            queue: nil
        ) { notification in
            guard let event = notification.object as? SchoolDataRefreshEvent else { return }
            events.append(event)
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        try action()
        return events
    }

    private func activateTemporaryIdentity() {
        CampusIdentityStore.activate(
            CampusIdentity(
                campusID: .bjfu,
                eduID: "refresh-test-\(UUID().uuidString)",
                displayName: "Refresh Test",
                portal: .undergraduate
            )
        )
    }

    private func sampleExam() -> ExamArrangement {
        ExamArrangement(
            id: 1001,
            courseID: "MATH101",
            name: "高等数学期末",
            date: futureDateString(),
            start: "08:00",
            end: "10:00",
            location: "二教 101"
        )
    }

    private func exam(
        id: Int,
        courseID: String,
        name: String,
        dayOffset: Int,
        location: String = "二教 101"
    ) -> ExamArrangement {
        let date = Calendar.current.date(
            byAdding: .day,
            value: dayOffset,
            to: SemesterConfig.startOfSemesterDate
        ) ?? SemesterConfig.startOfSemesterDate
        return ExamArrangement(
            id: id,
            courseID: courseID,
            name: name,
            date: DateFormatters.queryDate.string(from: date),
            start: "08:00",
            end: "10:00",
            location: location
        )
    }

    private func sampleTeachingPlan() -> TeachingPlanSection {
        TeachingPlanSection(
            term: "2025-2026-2",
            courses: [
                TeachingPlanCourse(
                    id: 1,
                    period: "2025-2026-2",
                    name: "高等数学",
                    unit: "理学院",
                    credit: 4,
                    duration: "64",
                    type: "必修",
                    exam: "考试"
                )
            ]
        )
    }

    private func sampleGradeRanking() -> GradeRankingRecord {
        GradeRankingRecord(
            term: "全部学期",
            rankingRange: "专业",
            rank: 3,
            totalCount: 120,
            percentile: 0.025,
            metricText: "平均学分绩点",
            rawFields: ["记录类型": "总排名"]
        )
    }

    private func sampleCreditSummary() -> GradeCreditSummary {
        GradeCreditSummary(
            totalCredits: 42,
            requiredCredits: 36,
            professionalElectiveCredits: 4,
            professionalMajorElectiveCredits: 4,
            professionalCrossMajorElectiveCredits: 0,
            publicElectiveCredits: 2,
            officialGPA: 3.8,
            officialWeightedAverage: 91,
            officialCreditPoint: 159.6,
            publicElectiveBuckets: [GradeCreditBucket(name: "艺术审美", credits: 2)],
            rawFields: ["来源": "测试"]
        )
    }

    private func sampleTrainingProgram() -> TrainingProgramDocument {
        TrainingProgramDocument(
            title: "培养方案",
            sections: [
                TrainingProgramSection(
                    id: "overview",
                    title: "培养目标",
                    body: "测试培养目标"
                )
            ],
            creditRequirements: [
                GraduationCreditRequirement(
                    id: "total",
                    category: "总学分",
                    courseName: "",
                    requiredCredits: 160,
                    plannedCredits: 160,
                    isAggregate: true
                )
            ]
        )
    }

    private func futureDateString() -> String {
        let date = Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date()
        return DateFormatters.queryDate.string(from: date)
    }
}

extension SchoolDataRefreshTests {
    @MainActor
    func testFailedGradeReplacementRetainsBothGradesAndUnrelatedPendingValues() throws {
        let schema = Schema([Grade.self, CourseNote.self])
        let container = try ModelContainer(
            for: schema,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        let context = container.mainContext
        context.autosaveEnabled = false
        let old = Grade(term: "old", courseName: "old grade", credit: "2", score: "80", type: "必修")
        let note = CourseNote(courseKey: "other", text: "saved")
        context.insert(old); context.insert(note); try context.save()
        note.text = "unsaved editor"
        old.score = "unsaved grade"
        let incoming = Grade(term: "new", courseName: "incoming", credit: "3", score: "90", type: "必修")
        XCTAssertThrowsError(try SchoolDataSyncService.persistGrades([incoming], modelContext: context,
                                                                     save: { _ in
                                                                         throw CocoaError(.fileWriteOutOfSpace) }))
        XCTAssertEqual(try context.fetch(FetchDescriptor<Grade>()).map(\.id), [old.id])
        XCTAssertEqual(old.score, "unsaved grade")
        XCTAssertEqual(note.text, "unsaved editor")
    }
}
