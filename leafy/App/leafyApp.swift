//
//  leafyApp.swift
//  leafy
//
//  Created by IsaacHuo on 2026/4/21.
//

import TipKit
import OSLog
import BackgroundTasks
import SwiftData
import SwiftUI
import StoreKit
import UIKit
import UserNotifications

@main
struct LeafyApp: App {
    @UIApplicationDelegateAdaptor(LeafyBackgroundSessionAppDelegate.self)
    private var backgroundSessionAppDelegate

    private let logger = Logger(subsystem: "com.isaachuo.leafy", category: "SemesterRollover")
    @StateObject private var networkManager = ActiveCampusContext.networkManager
    @StateObject private var appNavigation = AppNavigationCoordinator()
    @StateObject private var communityNotificationBadgeViewModel = CommunityNotificationBadgeViewModel()
    @StateObject private var externalImportCoordinator = ExternalLearningMaterialImportCoordinator()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview
    @AppStorage("appFontSizePreference") private var appDisplaySizePreferenceRaw = AppDisplaySizePreference.standard
        .rawValue
    @AppStorage(AppThemeColorPreference.storageKey) private var appThemeColorPreferenceRaw = AppThemeColorPreference
        .green.rawValue
    @AppStorage(AppThemeColorPreference.customColorHexKey) private var appThemeCustomColorHex = AppThemeColorPreference
        .defaultCustomColorHex
    @AppStorage(LeafyAppIconAppearancePreference.storageKey) private var appIconAppearancePreferenceRaw =
        LeafyAppIconAppearancePreference.green.rawValue
    @AppStorage(AppAppearancePreference.storageKey) private var appAppearancePreferenceRaw = AppAppearancePreference
        .light.rawValue
    @AppStorage(AppLanguagePreference.storageKey) private var appLanguagePreferenceRaw = AppLanguagePreference.system
        .rawValue
    @State private var demoDataFailure: String?
    @State private var modelContainerSetup: AppModelContainerSetup?
    @State private var storageFailure: String?
    @State private var fileCleanupFailure: String?
    @State private var confirmsRebuild = false
    @State private var modelContainerRevision = UUID()
    @State private var modelRecoveryMessage: String?
    @State private var authCallbackMessage: String?
    @State private var reviewRequestTask: Task<Void, Never>?
    @State private var semesterConfigRefreshTask: Task<Void, Never>?
    @State private var lastSharedTimetableSettings: UserTimetableSettings?
    @State private var scheduleReportRefreshTask: Task<Void, Never>?
    @State private var timetableNotificationRefreshTask: Task<Void, Never>?

    private var sharedModelContainer: ModelContainer {
        guard let setup = modelContainerSetup
        else { preconditionFailure("Database is unavailable outside recovery UI") }
        return setup.container
    }

    private var isAuthenticatedForExternalImport: Bool {
        networkManager.hasCachedIdentity || ReviewDemoMode.isEnabled
    }

    private var displaySizePreference: AppDisplaySizePreference {
        AppDisplaySizePreference(rawValue: appDisplaySizePreferenceRaw) ?? .standard
    }

    private var themeColorPreference: AppThemeColorPreference {
        AppThemeColorPreference.storedValue(appThemeColorPreferenceRaw)
    }

    private var appearancePreference: AppAppearancePreference {
        AppAppearancePreference.storedValue(appAppearancePreferenceRaw)
    }

    private var languagePreference: AppLanguagePreference {
        AppLanguagePreference.storedValue(appLanguagePreferenceRaw)
    }

    private var appearanceAnimation: Animation {
        .easeInOut(duration: 0.55)
    }

    @AppStorage("introduction330") private var introduced = false
    @State private var showsUpdate = false
    @State private var externalLaunch = false

    private var introduction: IntroductionRoute {
        IntroductionRoute.resolve(
            completed: introduced,
            knownUser: returningUser,
            external: externalLaunch || AppRuntimeEnvironment.isRunningUnitTests
        )
    }

    private var returningUser: Bool {
        networkManager.hasCachedIdentity || UserDefaults.standard.bool(forKey: "hasSeenTimetableOnboarding")
    }

    init() {
        let startupLog = Logger(subsystem: "com.isaachuo.leafy", category: "Startup")
        if !AppRuntimeEnvironment.isRunningUnitTests {
            startupLog.info("App initialization started")
            do { try Tips.configure([.displayFrequency(.daily)]) }
            catch { startupLog.error("TipKit configuration failed: \(error.localizedDescription, privacy: .private)") }
        }
        if !AppRuntimeEnvironment.isRunningUnitTests {
            CommunityPostCardGenerator.cleanupStaleRenderedFiles()
        }
        let result = Result { try AppModelContainerFactory.make() }
        self._modelContainerSetup = State(initialValue: try? result.get())
        if case .failure(let error) = result {
            self._storageFailure = State(initialValue: error.localizedDescription)
            if !AppRuntimeEnvironment.isRunningUnitTests {
                startupLog.error("Model container setup failed: \(error.localizedDescription, privacy: .private)")
            }
        } else if !AppRuntimeEnvironment.isRunningUnitTests {
            startupLog.info("Model container ready")
        }
        for key in UserDefaults.standard.dictionaryRepresentation().keys
            where key.hasPrefix("leafy.foreground-activity.") {
            UserDefaults.standard.removeObject(forKey: key)
        }
        guard !AppRuntimeEnvironment.isRunningUnitTests, case .success = result else { return }
        ScheduleReportBackgroundRefreshCoordinator.shared.register()

        #if DEBUG
            DebugNetworkDiagnostics.runStartupProbe()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            if AppRuntimeEnvironment.isRunningUnitTests {
                Color.clear
            } else if modelContainerSetup == nil {
                recoveryRoot
            } else {
                productionRoot
            }
        }
    }

    private var presentedRoot: some View {
        Group {
            if introduction == .welcome {
                LeafyIntroduction { introduced = true }
            } else if !appNavigation.requiresLoginAfterAccountDeletion,
                      networkManager.hasCachedIdentity || ReviewDemoMode.isEnabled {
                ContentView(
                    appNavigation: appNavigation,
                    communityNotificationBadgeViewModel: communityNotificationBadgeViewModel
                )
            } else {
                LoginView()
            }
        }
        .id(modelContainerRevision)
        .task {
            guard introduction == .update else { return }
            do { try await Task.sleep(for: .milliseconds(550)) } catch { return }
            guard introduction == .update, externalImportCoordinator.activeBatch == nil else { return }
            showsUpdate = true
        }
        .sheet(isPresented: $showsUpdate) {
            LeafyIntroduction(update: true) { showsUpdate = false }.onAppear { introduced = true } }
        .onOpenURL { url in
            externalLaunch = true
            showsUpdate = false
            if externalImportCoordinator.handle(url: url, isAuthenticated: isAuthenticatedForExternalImport) {
                return
            }

            if CustomCampusAuthCallback.isCallback(url) {
                Task { await handleCustomCampusAuthCallback(url) }
                return
            }

            appNavigation.handle(url: url)
        }
        .leafySheet(item: $externalImportCoordinator.activeBatch) { batch in
            ExternalLearningMaterialImportSheet(
                batch: batch,
                coordinator: externalImportCoordinator,
                appNavigation: appNavigation
            )
        }
        .alert(L10n.text("本地数据库已重建", language: languagePreference), isPresented: Binding(
            get: { modelRecoveryMessage != nil },
            set: { if !$0 { modelRecoveryMessage = nil } }
        )) {
            Button(L10n.text("知道了", language: languagePreference), role: .cancel) {}
        } message: {
            Text(modelRecoveryMessage ?? "")
        }
        .alert(L10n.text("邮箱验证", language: languagePreference), isPresented: Binding(
            get: { authCallbackMessage != nil },
            set: { if !$0 { authCallbackMessage = nil } }
        )) {
            Button(L10n.text("知道了", language: languagePreference), role: .cancel) {}
        } message: {
            Text(authCallbackMessage ?? "")
        }
        .alert(L10n.text("操作失败", language: languagePreference), isPresented: Binding(
            get: { demoDataFailure != nil }, set: { if !$0 { demoDataFailure = nil } }
        )) { Button(L10n.text("知道了", language: languagePreference), role: .cancel) {} }
        message: { Text(demoDataFailure ?? "") }
        .leafyAccountDeletionOutcomeAlert(outcome: $appNavigation.accountDeletionOutcome)
        .alert("本地文件清理未完成", isPresented: Binding(
            get: { fileCleanupFailure != nil }, set: { if !$0 { fileCleanupFailure = nil } }
        )) {
            Button("重试") { retryPendingFileCleanup() }
            Button("稍后", role: .cancel) {}
        } message: { Text(fileCleanupFailure ?? "") }
        .alert("学习资料", isPresented: Binding(
            get: { externalImportCoordinator.alertMessage != nil },
            set: { if !$0 { externalImportCoordinator.alertMessage = nil } }
        )) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text(externalImportCoordinator.alertMessage ?? "")
        }
        .tint(themeColorPreference.swatchColor)
        .preferredColorScheme(appearancePreference.preferredColorScheme)
        .animation(appearanceAnimation, value: appAppearancePreferenceRaw)
        .animation(appearanceAnimation, value: appThemeCustomColorHex)
    }

    private var lifecycleRoot: some View {
        presentedRoot
            .onAppear {
                ICloudSyncCoordinator.shared.configure(context: sharedModelContainer.mainContext)
                retryPendingFileCleanup()
                ScheduleReportBackgroundRefreshCoordinator.shared.register()
                languagePreference.syncToAppGroup()
                syncThemeAppearance()
                LeafyNotificationCoordinator.shared.configure(appNavigation: appNavigation)
                if ActiveCampusContext.descriptor.supports(.community) {
                    CommunityPublishCoordinator.shared.configureAndResume()
                }
                if ReviewDemoMode.isEnabled {
                    do { try ReviewDemoDataSeeder.seedIfNeeded(using: sharedModelContainer.mainContext) }
                    catch { demoDataFailure = error.localizedDescription }
                }
                refreshSemesterRuntimeConfig(force: true, prefetchTrigger: .foreground)
                refreshWidgetSnapshot()
                refreshLocalizedNotifications()
                ScheduleReportBackgroundRefreshCoordinator.shared.schedule()
                externalImportCoordinator.presentPendingIfPossible(
                    isAuthenticated: isAuthenticatedForExternalImport,
                    modelContext: modelContainerSetup?.container.mainContext
                )
            }
            .onChange(of: networkManager.hasCachedIdentity) { _, _ in
                externalImportCoordinator.presentPendingIfPossible(
                    isAuthenticated: isAuthenticatedForExternalImport,
                    modelContext: modelContainerSetup?.container.mainContext
                )
            }
            .onChange(of: networkManager.authenticatedEduID) { _, eduID in
                if eduID?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
                    appNavigation.authenticationDidResume()
                }
            }
            .onChange(of: appThemeColorPreferenceRaw) { _, _ in
                syncThemeAppearance()
            }
            .onChange(of: appThemeCustomColorHex) { _, _ in
                syncThemeAppearance()
            }
            .onChange(of: appIconAppearancePreferenceRaw) { _, _ in
                syncThemeAppearance()
            }
            .onChange(of: appLanguagePreferenceRaw) { _, _ in
                languagePreference.syncToAppGroup()
                refreshWidgetSnapshot()
                refreshLocalizedNotifications()
            }
            .onChange(of: scenePhase) { _, newPhase in
                AppLifecycleCoordinator.handleScenePhase(newPhase)
                if newPhase == .active || newPhase == .background {
                    refreshWidgetSnapshot()
                }
                if newPhase == .background {
                    ICloudSyncCoordinator.shared.prepareForBackground()
                }
                if newPhase == .active {
                    ICloudSyncCoordinator.shared.configure(context: sharedModelContainer.mainContext)
                    ICloudSyncCoordinator.shared.resume()
                    retryPendingFileCleanup()
                    if ActiveCampusContext.descriptor.supports(.community) {
                        CommunityPublishCoordinator.shared.configureAndResume()
                    }
                    refreshSemesterRuntimeConfig(prefetchTrigger: .foreground)
                    refreshLocalizedNotifications()
                    ScheduleReportBackgroundRefreshCoordinator.shared.schedule()
                    externalImportCoordinator.presentPendingIfPossible(
                        isAuthenticated: isAuthenticatedForExternalImport,
                        modelContext: modelContainerSetup?.container.mainContext
                    )
                }
                if newPhase != .active {
                    reviewRequestTask?.cancel()
                    reviewRequestTask = nil
                }
            }
            .onReceive(NotificationCenter.default
                .publisher(for: AppStoreReviewCoordinator.successfulSyncRecordedNotification)) { _ in
                    scheduleReviewRequestIfEligible()
            }
    }

    private var productionRoot: some View {
        lifecycleRoot
            .onReceive(NotificationCenter.default.publisher(for: .campusIdentityDidChange)) { notification in
                guard !AppRuntimeEnvironment.isRunningUnitTests else { return }
                networkManager.cancelInFlightRequests()
                CommunityPublishCoordinator.shared.handleIdentityChange()
                reloadModelContainerForCampusIdentity(
                    prefetchTrigger: notification.object == nil ? .foreground : .login
                )
                if let setup = modelContainerSetup {
                    ICloudSyncCoordinator.shared.configure(context: setup.container.mainContext) }
            }
            .onReceive(NotificationCenter.default.publisher(for: .schoolDataDidRefresh)) { _ in
                refreshScheduleReportNotifications()
            }
            .onReceive(NotificationCenter.default.publisher(for: .schoolExamScheduleDidChange)) { _ in
                refreshScheduleReportNotifications()
                refreshWidgetSnapshot()
            }
            .onReceive(NotificationCenter.default.publisher(for: .customScheduleEventsDidChange)) { _ in
                refreshScheduleReportNotifications()
                refreshWidgetSnapshot()
            }
            .onReceive(NotificationCenter.default.publisher(for: .semesterRuntimeConfigDidChange)) { _ in
                refreshLocalizedNotifications()
                refreshScheduleReportNotifications()
                refreshWidgetSnapshot()
                let settings = UserTimetableSettingsStore.load()
                if lastSharedTimetableSettings != settings, ActiveCampusContext.descriptor.supports(.community),
                   !ReviewDemoMode.isEnabled {
                    lastSharedTimetableSettings = settings
                    let scope = CampusOperationScope()
                    Task { @MainActor in
                        guard scope.isCurrent else { return }
                        do {
                            let sharedCourses = try sharedModelContainer.mainContext.fetch(FetchDescriptor<Course>())
                                .map(SharedTimetableCourse.init(course:))
                            _ = await TimetableSharingService.shared
                                .publishExistingSnapshotIfNeeded(courses: sharedCourses)
                        } catch {
                            logger
                                .error(
                                    "Shared timetable projection failed: \(error.localizedDescription, privacy: .private)"
                                )
                        }
                    }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .campusWeatherDidChange)) { _ in
                refreshWidgetSnapshot()
            }
            .onReceive(NotificationCenter.default.publisher(for: .nationalCalendarRuntimeConfigDidChange)) { _ in
                refreshScheduleReportNotifications()
            }
            .environment(\.leafyFontScale, displaySizePreference.fontScale)
            .environment(\.leafyControlScale, displaySizePreference.controlScale)
            .environment(\.leafyThemeColorPreference, themeColorPreference)
            .environment(\.leafyLanguage, languagePreference)
            .environment(\.locale, languagePreference.locale)
            .environment(\.defaultMinListRowHeight, displaySizePreference.listRowMinHeight)
            .modelContainer(sharedModelContainer)
    }

    private var recoveryRoot: some View {
        NavigationStack {
            VStack(spacing: AppSpacing.page) {
                ContentUnavailableView(
                    "无法打开本地数据",
                    systemImage: "externaldrive.badge.exclamationmark",
                    description: Text("原数据库已保留。随记、备注和个人资料尚未读取，请先重试。")
                )
                Text(storageFailure ?? "本地数据库暂时不可用。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                Button("重试") { recoverStorage(rebuild: false) }
                    .buttonStyle(.borderedProminent)
                Button("备份并创建新数据库", role: .destructive) { confirmsRebuild = true }
                    .buttonStyle(.bordered)
            }
            .padding(AppSpacing.page)
            .background(LeafyPageBackground())
            .navigationTitle("本地数据恢复")
            .confirmationDialog("备份并创建新的空数据库？", isPresented: $confirmsRebuild, titleVisibility: .visible) {
                Button("验证备份并重建", role: .destructive) { recoverStorage(rebuild: true) }
            } message: {
                Text("原数据库包含随记、备注和个人资料。完整备份验证成功后才会重建，个人数据不会自动恢复。")
            }
        }
    }

    private func retryPendingFileCleanup() {
        guard let setup = modelContainerSetup else { return }
        do {
            try LocalFileCleanup().retry(in: setup.container.mainContext)
            fileCleanupFailure = nil
        } catch { fileCleanupFailure = error.localizedDescription }
    }

    private func recoverStorage(rebuild: Bool) {
        do {
            let setup: AppModelContainerSetup
            if rebuild { setup = try AppModelContainerFactory.rebuild() }
            else { setup = try AppModelContainerFactory.make() }
            modelContainerSetup = setup
            storageFailure = nil
            modelRecoveryMessage = setup.recoveryMessage
            modelContainerRevision = UUID()
        } catch {
            storageFailure = error.localizedDescription
        }
    }

    @MainActor
    private func reloadModelContainerForCampusIdentity(
        prefetchTrigger: SchoolDataPrefetchTrigger
    ) {
        reviewRequestTask?.cancel()
        semesterConfigRefreshTask?.cancel()
        scheduleReportRefreshTask?.cancel()
        timetableNotificationRefreshTask?.cancel()
        timetableNotificationRefreshTask = nil
        SchoolDataPrefetchCoordinator.shared.cancel()
        do {
            let setup = try AppModelContainerFactory.make()
            modelContainerSetup = setup
            storageFailure = nil
        } catch {
            modelContainerSetup = nil
            storageFailure = error.localizedDescription
            LeafyWidgetSnapshotBuilder.publishNeedsLogin()
            return
        }
        modelContainerRevision = UUID()
        refreshSemesterRuntimeConfig(force: true, prefetchTrigger: prefetchTrigger)
        refreshWidgetSnapshot()
        refreshScheduleReportNotifications()
    }

    @MainActor
    private func handleCustomCampusAuthCallback(_ url: URL) async {
        let scope = CampusOperationScope()
        do {
            guard let session = try await CustomCampusAuthService().restoreSession(from: url) else {
                return
            }
            try scope.check()
            if networkManager.hasCachedIdentity, ActiveCampusContext.identity?.isCustom != true {
                authCallbackMessage = L10n.text(
                    "邮箱绑定请回到 App 输入邮件验证码完成。",
                    language: languagePreference
                )
                return
            }
            networkManager.persistCustomCampusAuthSession(session)
            externalImportCoordinator.presentPendingIfPossible(
                isAuthenticated: isAuthenticatedForExternalImport,
                modelContext: modelContainerSetup?.container.mainContext
            )
            authCallbackMessage = L10n.text(
                "邮箱验证已完成，已登录通用入口账号 %@。",
                language: languagePreference,
                session.email
            )
        } catch {
            guard scope.isCurrent, !Task.isCancelled, !(error is CancellationError) else { return }
            authCallbackMessage = L10n.text(
                "邮箱验证链接无法自动完成。%@",
                language: languagePreference,
                error.localizedDescription
            )
        }
    }

    @MainActor
    private func refreshWidgetSnapshot() {
        guard modelContainerSetup != nil else {
            LeafyWidgetSnapshotBuilder.publishNeedsLogin()
            return
        }
        let isAuthenticated = networkManager.hasCachedIdentity || ReviewDemoMode.isEnabled
        guard isAuthenticated else {
            LeafyWidgetSnapshotBuilder.publishNeedsLogin()
            return
        }

        LeafyWidgetSnapshotBuilder.publish(from: ModelContext(sharedModelContainer), isAuthenticated: isAuthenticated)
    }

    @MainActor
    private func refreshScheduleReportNotifications() {
        let settings = ScheduleReportSettingsStore.load()
        guard settings.isEnabled else { return }

        guard modelContainerSetup != nil else { return }
        let container = sharedModelContainer
        let scope = CampusOperationScope()
        scheduleReportRefreshTask?.cancel()
        scheduleReportRefreshTask = Task { @MainActor in
            do {
                let service = LeafyDependencies.live.timetableWeatherService
                let weather: TimetableWeatherSnapshot?
                if let cached = service.cachedWeather(maxAge: 30 * 60) {
                    weather = cached
                } else if service.authorizationState() == .authorized {
                    weather = try? await service.fetchCurrentWeather(requestsPermissionIfNeeded: false)
                } else {
                    weather = nil
                }
                try scope.check()
                try await ScheduleReportNotificationManager.refreshIfEnabled(
                    modelContext: container.mainContext,
                    weather: weather
                )
                guard !Task.isCancelled else { return }
            } catch {
                guard !Task.isCancelled else { return }
                logger
                    .error(
                        "Schedule report notification refresh failed: \(error.localizedDescription, privacy: .public)"
                    )
            }
            scheduleReportRefreshTask = nil
        }
    }

    @MainActor
    private func refreshLocalizedNotifications() {
        guard modelContainerSetup != nil else { return }
        let scope = CampusOperationScope()
        timetableNotificationRefreshTask?.cancel()
        timetableNotificationRefreshTask = Task { @MainActor in
            let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            guard scope.isCurrent, !Task.isCancelled,
                  status == .authorized || status == .provisional || status == .ephemeral else { return }
            await refreshTimetableNotificationsForCurrentLanguage()
            guard scope.isCurrent, !Task.isCancelled else { return }
            await refreshSunshineRunNotificationsForCurrentLanguage()
        }
        refreshScheduleReportNotifications()
    }

    @MainActor
    private func refreshTimetableNotificationsForCurrentLanguage() async {
        guard modelContainerSetup != nil, !Task.isCancelled else { return }
        let scope = CampusOperationScope()
        let context = ModelContext(sharedModelContainer)
        do {
            let courses = try context.fetch(FetchDescriptor<Course>()).map(TimetableReminderRefreshPlan.courseSnapshot)
            let courseSettings = try context.fetch(FetchDescriptor<CourseReminderSetting>())
                .map { SyncedCourseReminderSetting($0).make() }
            let cellReminders = try context.fetch(FetchDescriptor<TimetableCellReminder>())
                .map { SyncedTimetableCellReminder($0).make() }
            let events = try CustomScheduleStore.loadForSync()
            let coursePlan = try TimetableReminderRefreshPlan(
                oldIdentifiers: Array(Set(courses
                        .flatMap { TimetableNotificationManager.courseReminderIdentifiers(for: $0) })),
                courses: courses, settings: courseSettings
            )
            if let warning = await coursePlan.restore(context: .settingsUpdate), scope.isCurrent {
                TimetableCacheMetadata.lastFailureMessage = warning
                logger.error("Localized course reminder refresh failed: \(warning, privacy: .public)")
            }
            for reminder in cellReminders where reminder.minutesBefore > 0 {
                try scope.check()
                _ = try await TimetableNotificationManager.applyReminder(for: reminder)
            }
            for event in events where event.minutesBefore > 0 {
                try scope.check()
                _ = try await TimetableNotificationManager.applyReminder(for: event)
            }
        } catch is CancellationError {
            return
        } catch {
            logger
                .error(
                    "Localized timetable notification refresh failed: \(error.localizedDescription, privacy: .public)"
                )
        }
    }

    @MainActor
    private func refreshSunshineRunNotificationsForCurrentLanguage() async {
        let scope = CampusOperationScope()
        let settings = SunshineRunStore.loadReminderSettings()
        guard settings.isEnabled else { return }

        do {
            try Task.checkCancellation()
            let updatedSettings = try await SunshineRunNotificationManager.updateNotifications(
                settings: settings,
                records: SunshineRunStore.loadRecords(),
                rules: SunshineRunStore.loadRuleSettings()
            )
            try scope.check()
            SunshineRunStore.saveReminderSettings(updatedSettings)
        } catch is CancellationError {
            return
        } catch {
            logger
                .error(
                    "Localized sunshine run notification refresh failed: \(error.localizedDescription, privacy: .public)"
                )
        }
    }

    @MainActor
    private func refreshSemesterRuntimeConfig(
        force: Bool = false,
        prefetchTrigger: SchoolDataPrefetchTrigger? = nil
    ) {
        semesterConfigRefreshTask?.cancel()
        semesterConfigRefreshTask = Task { @MainActor in
            let previousConfig = SemesterConfig.current
            let refreshedConfig = await SemesterConfig.refreshRemoteIfAvailable(force: force)
            guard !Task.isCancelled else { return }
            let semesterChanged = previousConfig.semesterID != refreshedConfig.semesterID
            let cachedTimetableIsFromAnotherSemester = TimetableCacheMetadata.lastSyncedSemesterID
                .map { $0 != refreshedConfig.semesterID } ?? false
            let timetableNeedsSemesterRefresh = semesterChanged || cachedTimetableIsFromAnotherSemester
            if timetableNeedsSemesterRefresh {
                resetTimetableForSemesterTransition()
            }
            refreshWidgetSnapshot()
            if let prefetchTrigger {
                prefetchSchoolData(trigger: timetableNeedsSemesterRefresh ? .semesterChanged : prefetchTrigger)
            }
            semesterConfigRefreshTask = nil
        }
    }

    @MainActor
    private func resetTimetableForSemesterTransition() {
        guard !ReviewDemoMode.isEnabled,
              ActiveCampusContext.descriptor.id == .bjfu,
              ActiveCampusContext.identity?.isCustom != true else {
            return
        }

        TimetableCacheMetadata.clear()
        SchoolDataRefreshNotifier.post(.timetable)
    }

    @MainActor
    private func prefetchSchoolData(trigger: SchoolDataPrefetchTrigger) {
        guard !AppRuntimeEnvironment.isRunningUnitTests, modelContainerSetup != nil else { return }
        SchoolDataPrefetchCoordinator.shared.prefetchIfNeeded(
            modelContext: sharedModelContainer.mainContext,
            language: languagePreference,
            trigger: trigger
        )
    }

    @MainActor
    private func syncThemeAppearance() {
        LeafyAppIconManager.syncTheme(
            preferenceRaw: appThemeColorPreferenceRaw,
            customColorHex: appThemeCustomColorHex,
            iconPreferenceRaw: appIconAppearancePreferenceRaw
        )
    }

    @MainActor
    private func scheduleReviewRequestIfEligible() {
        reviewRequestTask?.cancel()

        guard networkManager.hasCachedIdentity,
              modelRecoveryMessage == nil,
              AppStoreReviewCoordinator.shouldRequestReview(
                  now: Date(),
                  appVersion: currentAppVersion,
                  isDemoMode: ReviewDemoMode.isEnabled,
                  isSceneActive: scenePhase == .active
              ) else {
            reviewRequestTask = nil
            return
        }

        reviewRequestTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled,
                  networkManager.hasCachedIdentity,
                  modelRecoveryMessage == nil,
                  AppStoreReviewCoordinator.shouldRequestReview(
                      now: Date(),
                      appVersion: currentAppVersion,
                      isDemoMode: ReviewDemoMode.isEnabled,
                      isSceneActive: scenePhase == .active
                  ) else {
                return
            }

            AppStoreReviewCoordinator.markReviewRequestAttempted(
                now: Date(),
                appVersion: currentAppVersion
            )
            requestReview()
            reviewRequestTask = nil
        }
    }

    private var currentAppVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
            ?? "unknown"
    }
}

private struct AccountDeletionOutcomeAlertModifier: ViewModifier {
    @Binding var outcome: AppAccountDeletionOutcome?

    func body(content: Content) -> some View {
        content.alert(item: $outcome) { outcome in
            Alert(
                title: Text(outcome.title),
                message: Text(outcome.message),
                dismissButton: .cancel(Text("知道了"))
            )
        }
    }
}

private extension View {
    func leafyAccountDeletionOutcomeAlert(
        outcome: Binding<AppAccountDeletionOutcome?>
    ) -> some View {
        modifier(AccountDeletionOutcomeAlertModifier(outcome: outcome))
    }
}
