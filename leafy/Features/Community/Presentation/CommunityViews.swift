import Combine
import CryptoKit
import OSLog
import PhotosUI
import QuickLook
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct CommunityDraftImage: Identifiable, Hashable {
    let id: UUID
    let image: UIImage
    let upload: CommunityImageUpload
}

struct CommunityDraftAttachment: Identifiable, Hashable {
    let upload: CommunityAttachmentUpload

    var id: UUID { upload.id }
}

enum CommunityDraftSaveState: Equatable {
    case idle
    case saving
    case saved(Date)
    case failed(String)

    var statusText: String? {
        switch self {
        case .idle:
            return nil
        case .saving:
            return L10n.text("正在保存草稿…")
        case .saved:
            return L10n.text("草稿已保存")
        case .failed:
            return L10n.text("草稿保存失败")
        }
    }

    var isFailure: Bool {
        if case .failed = self { return true }
        return false
    }

    var failureMessage: String? {
        guard case .failed(let message) = self else { return nil }
        return message
    }
}

struct CommunityDraftAutosaveSignature: Hashable {
    let mode: CommunityComposerMode
    let title: String
    let body: String
    let category: String
    let isAnonymous: Bool
    let imageIDs: [UUID]
    let attachmentIDs: [UUID]
}

nonisolated enum CommunityComposerDraftCloseAction: Equatable {
    case dismiss
    case saveExistingDraft
    case askToSaveNewDraft
}

nonisolated enum CommunityComposerDraftPolicy {
    static func closeAction(
        draftExists: Bool,
        hasMeaningfulContent: Bool
    ) -> CommunityComposerDraftCloseAction {
        if draftExists {
            return .saveExistingDraft
        }
        if hasMeaningfulContent {
            return .askToSaveNewDraft
        }
        return .dismiss
    }

    static func shouldAutosave(draftExists: Bool) -> Bool {
        draftExists
    }
}

struct CommunityAttachmentPreview: Identifiable {
    let id = UUID()
    let url: URL
}

struct CommunityAttachmentShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

enum CommunityComposerAttachmentError: LocalizedError {
    case unsupportedType
    case unreadableFile
    case fileTooLarge

    var errorDescription: String? {
        switch self {
        case .unsupportedType:
            return "仅支持 PDF、XLSX、DOCX 和 Markdown 文件。"
        case .unreadableFile:
            return "无法读取这个文件。"
        case .fileTooLarge:
            return "单个附件不能超过 10 MB。"
        }
    }
}

enum CommunityComposerAttachmentTypes {
    static let allowed: [UTType] = [
        .pdf,
        UTType(filenameExtension: "xlsx") ?? .spreadsheet,
        UTType(filenameExtension: "docx") ?? .content,
        UTType(filenameExtension: "md") ?? .plainText
    ]

    static func stagingDirectory() throws -> URL {
        let root = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let directory = root.appendingPathComponent("CommunityComposerAttachments", isDirectory: true)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [
                .protectionKey: FileProtectionType.completeUntilFirstUserAuthentication
            ]
        )
        return directory
    }

    static func isStagedAttachment(_ url: URL) -> Bool {
        guard let staging = try? stagingDirectory() else { return false }
        return url.deletingLastPathComponent().standardizedFileURL == staging.standardizedFileURL
    }

    static func contentType(for fileExtension: String) -> String {
        switch fileExtension {
        case "pdf":
            return "application/pdf"
        case "xlsx":
            return "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
        case "docx":
            return "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
        default:
            return "text/markdown"
        }
    }

    static func systemImage(for fileExtension: String) -> String {
        switch fileExtension {
        case "pdf": return "doc.richtext"
        case "xlsx": return "tablecells"
        case "docx": return "doc.text"
        default: return "text.document"
        }
    }

    static func sanitizedDisplayName(_ value: String) -> String {
        let filteredScalars = value.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0) && $0.value != 0x2F && $0.value != 0x5C
        }
        let cleaned = String(String.UnicodeScalarView(filteredScalars))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String((cleaned.isEmpty ? "附件" : cleaned).prefix(120))
    }
}

struct CommunityFeedTaskID: Hashable {
    let refreshID: UUID
    let query: CommunityFeedQuery
}

struct CommunityFeedRealtimeTaskID: Hashable {
    let campusID: String
    let isActive: Bool
}

enum CommunityFeedScrollAnchor: Hashable {
    case top
}

struct CommunityRefreshFeedback: Identifiable, Equatable {
    enum Kind: Equatable {
        case success
        case failure
    }

    let id = UUID()
    let kind: Kind
    let message: String

    var systemImage: String {
        switch kind {
        case .success:
            return "checkmark.circle.fill"
        case .failure:
            return "exclamationmark.circle.fill"
        }
    }

    var tint: Color {
        switch kind {
        case .success:
            return .green
        case .failure:
            return AppTheme.danger
        }
    }

    var dismissDelay: Duration {
        switch kind {
        case .success:
            return .seconds(2)
        case .failure:
            return .milliseconds(3_500)
        }
    }

    static func make(
        result: CommunityFeedRefreshResult,
        language: AppLanguagePreference
    ) -> CommunityRefreshFeedback? {
        switch result {
        case .updated(let newItemCount):
            return CommunityRefreshFeedback(
                kind: .success,
                message: L10n.text("已更新 %d 条内容", language: language, newItemCount)
            )
        case .changed:
            return CommunityRefreshFeedback(
                kind: .success,
                message: L10n.text("刷新完成", language: language)
            )
        case .unchanged:
            return CommunityRefreshFeedback(
                kind: .success,
                message: L10n.text("已是最新", language: language)
            )
        case .empty:
            return CommunityRefreshFeedback(
                kind: .success,
                message: L10n.text("刷新完成，暂无内容", language: language)
            )
        case .partialFailure:
            return CommunityRefreshFeedback(
                kind: .failure,
                message: L10n.text("部分内容刷新失败，请重试", language: language)
            )
        case .failure:
            return CommunityRefreshFeedback(
                kind: .failure,
                message: L10n.text("刷新失败，请检查网络后重试", language: language)
            )
        case .cancelled:
            return nil
        }
    }
}

let communityCategories = [
    "校园",
    "社团",
    "问答",
    "闲聊",
    "二手"
]

let communityReportReasons = [
    "辱骂骚扰",
    "色情低俗",
    "隐私泄露",
    "暴力威胁",
    "其他违规"
]

enum CommunityModerationTarget: Identifiable, Equatable {
    case post(CommunityPost)
    case comment(CommunityComment)

    var id: String {
        switch self {
        case .post(let post):
            return "post-\(post.id.uuidString)"
        case .comment(let comment):
            return "comment-\(comment.id.uuidString)"
        }
    }
}

nonisolated enum CommunityCommentInteractionPolicy {
    static func canReply(to comment: CommunityComment, viewerID: UUID?) -> Bool {
        guard viewerID != nil else { return false }
        return comment.status == "published"
            && !comment.isDeletedPlaceholder
            && comment.replyTargetIsVisible
    }

    static func canLike(_ comment: CommunityComment, viewerID: UUID?) -> Bool {
        guard let viewerID else { return false }
        return comment.authorID != viewerID
            && comment.status == "published"
            && !comment.isDeletedPlaceholder
            && comment.replyTargetIsVisible
    }
}

nonisolated enum CommunityCommentComposerPolicy {
    static func mentionPrefix(for target: CommunityComment) -> String {
        "@\(target.displayAuthorName) "
    }

    static func draft(
        bySelecting target: CommunityComment,
        currentBody: String,
        previousTarget: CommunityComment?
    ) -> String {
        var body = currentBody
        if let previousTarget {
            let previousPrefix = mentionPrefix(for: previousTarget)
            if body.hasPrefix(previousPrefix) {
                body.removeFirst(previousPrefix.count)
            }
        }
        return mentionPrefix(for: target) + body
    }

    static func retainsReplyTarget(_ target: CommunityComment, in body: String) -> Bool {
        body.hasPrefix(mentionPrefix(for: target))
    }

    static func bodyAfterEditingReplyMention(
        previousBody: String,
        newBody: String,
        target: CommunityComment
    ) -> String {
        let prefix = mentionPrefix(for: target)
        guard previousBody.hasPrefix(prefix), !newBody.hasPrefix(prefix) else {
            return newBody
        }

        let previousCharacters = Array(previousBody)
        let newCharacters = Array(newBody)
        guard previousCharacters.count == newCharacters.count + 1 else {
            return newBody
        }

        let firstDifference = zip(previousCharacters, newCharacters)
            .enumerated()
            .first { $0.element.0 != $0.element.1 }?
            .offset ?? newCharacters.count
        guard firstDifference < prefix.count else {
            return newBody
        }

        return String(previousBody.dropFirst(prefix.count))
    }

    static func submissionBody(from body: String, replyingTo target: CommunityComment?) -> String {
        var content = body
        if let target {
            let prefix = mentionPrefix(for: target)
            if content.hasPrefix(prefix) {
                content.removeFirst(prefix.count)
            }
        }
        return content.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct CommunityCommentRequestTracker {
    private struct PendingRequest: Codable {
        let bodyFingerprint: String
        let parentID: UUID?
        let replyID: UUID?
        let requestID: UUID
    }

    private var pending: PendingRequest?
    private let userDefaults: UserDefaults?
    private let storageKey: String?

    init(postID: UUID? = nil, userDefaults: UserDefaults = .standard) {
        guard let postID else {
            self.userDefaults = nil
            storageKey = nil
            pending = nil
            return
        }
        self.userDefaults = userDefaults
        let key = CampusScopedDefaults.key("community.commentRequest.\(postID.uuidString)", defaults: userDefaults)
        storageKey = key
        pending = userDefaults.data(forKey: key).flatMap {
            try? JSONDecoder().decode(PendingRequest.self, from: $0)
        }
    }

    mutating func requestID(body: String, parentID: UUID?, replyID: UUID?) -> UUID {
        let bodyFingerprint = Self.fingerprint(body)
        if let pending,
           pending.bodyFingerprint == bodyFingerprint,
           pending.parentID == parentID,
           pending.replyID == replyID {
            return pending.requestID
        }
        let requestID = UUID()
        pending = PendingRequest(
            bodyFingerprint: bodyFingerprint,
            parentID: parentID,
            replyID: replyID,
            requestID: requestID
        )
        persistPendingRequest()
        return requestID
    }

    mutating func complete(requestID: UUID) {
        if pending?.requestID == requestID {
            pending = nil
            if let storageKey {
                userDefaults?.removeObject(forKey: storageKey)
            }
        }
    }

    private mutating func persistPendingRequest() {
        guard let pending, let storageKey else { return }
        if let data = try? JSONEncoder().encode(pending) {
            userDefaults?.set(data, forKey: storageKey)
        }
    }

    private static func fingerprint(_ body: String) -> String {
        SHA256.hash(data: Data(body.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

@MainActor
final class CommunityPostDetailViewModel: ObservableObject {
    @Published private(set) var post: CommunityPost
    @Published private(set) var commentThreads: [CommunityCommentThread] = []
    @Published private(set) var nextCommentCursor: CommunityCommentCursor?
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMoreComments = false
    @Published private(set) var isLikeLoading = false
    @Published private(set) var isFavoriteLoading = false
    @Published private(set) var isSubmitting = false
    @Published private(set) var activeCommentLikeIDs: Set<UUID> = []
    @Published var errorMessage: String?

    private var activeLoadID: UUID?
    private let postID: UUID
    private let repository: any CommunityPostDetailRepository
    private var commentRequestTracker: CommunityCommentRequestTracker

    init(post: CommunityPost, repository: any CommunityPostDetailRepository = CommunityBackendFactory.repository) {
        self.post = post
        postID = post.id
        self.repository = repository
        commentRequestTracker = CommunityCommentRequestTracker(postID: post.id)
    }

    var comments: [CommunityComment] {
        commentThreads.flatMap { [$0.root] + $0.replies }
    }

    func load() async {
        let scope = CampusOperationScope()
        let loadID = UUID()
        activeLoadID = loadID
        isLoading = true
        defer { if activeLoadID == loadID { isLoading = false } }

        do {
            if let refreshedPost = try await repository.fetchPost(postID: postID) {
                try scope.check()
                guard activeLoadID == loadID else { return }
                post = refreshedPost
            }
            try scope.check()
            guard activeLoadID == loadID else { return }
            let page = try await repository.fetchCommentThreads(postID: postID, cursor: nil, limit: 20)
            try scope.check()
            guard activeLoadID == loadID else { return }
            commentThreads = page.threads
            nextCommentCursor = page.nextCursor
            errorMessage = nil
        } catch {
            guard !scope.wasCancelled(error), activeLoadID == loadID else { return }
            errorMessage = error.localizedDescription
        }
    }

    func loadMoreComments() async {
        let scope = CampusOperationScope()
        let loadID = activeLoadID
        guard !isLoading, !isLoadingMoreComments, let nextCommentCursor else { return }
        isLoadingMoreComments = true
        defer { isLoadingMoreComments = false }

        do {
            let page = try await repository.fetchCommentThreads(
                postID: postID,
                cursor: nextCommentCursor,
                limit: 20
            )
            try scope.check()
            guard activeLoadID == loadID else { return }
            let existingIDs = Set(commentThreads.map(\.id))
            commentThreads.append(contentsOf: page.threads.filter { !existingIDs.contains($0.id) })
            self.nextCommentCursor = page.nextCursor
            errorMessage = nil
        } catch {
            guard !scope.wasCancelled(error), activeLoadID == loadID else { return }
            errorMessage = error.localizedDescription
        }
    }

    func submitComment(body: String, replyingTo target: CommunityComment? = nil) async -> Bool {
        let scope = CampusOperationScope()
        guard !isSubmitting else { return false }

        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = L10n.text("评论内容不能为空。")
            return false
        }

        isSubmitting = true
        defer { isSubmitting = false }
        let requestID = commentRequestTracker.requestID(
            body: trimmed,
            parentID: target?.threadRootID,
            replyID: target?.id
        )

        do {
            _ = try await repository.createComment(
                postID: postID,
                body: trimmed,
                parentCommentID: target?.threadRootID,
                replyToCommentID: target?.id,
                requestID: requestID
            )
            try scope.check()
            let page = try await repository.fetchCommentThreads(postID: postID, cursor: nil, limit: 20)
            try scope.check()
            commentThreads = page.threads
            nextCommentCursor = page.nextCursor
            commentRequestTracker.complete(requestID: requestID)
            errorMessage = nil
            return true
        } catch {
            guard !scope.wasCancelled(error) else { return false }
            errorMessage = error.localizedDescription
            return false
        }
    }

    func toggleCommentLike(_ comment: CommunityComment) async {
        let scope = CampusOperationScope()
        guard !activeCommentLikeIDs.contains(comment.id) else { return }
        activeCommentLikeIDs.insert(comment.id)

        let original = comment
        replaceComment(
            comment.replacingLikeState(
                CommunityCommentLikeState(
                    commentID: comment.id,
                    likeCount: max(0, comment.likeCount + (comment.viewerHasLiked ? -1 : 1)),
                    viewerHasLiked: !comment.viewerHasLiked
                )
            )
        )

        defer { activeCommentLikeIDs.remove(comment.id) }
        do {
            let state = try await repository.toggleCommentLike(commentID: comment.id)
            try scope.check()
            replaceComment(
                currentComment(id: comment.id)?.replacingLikeState(
                    state
                ) ?? original
            )
            errorMessage = nil
        } catch {
            guard !scope.wasCancelled(error) else { return }
            replaceComment(original)
            errorMessage = error.localizedDescription
        }
    }

    func toggleLike() async -> CommunityPost? {
        let scope = CampusOperationScope()
        guard !isLikeLoading else { return nil }
        isLikeLoading = true
        defer { isLikeLoading = false }

        do {
            let updatedPost = try await repository.togglePostLike(postID: postID)
            try scope.check()
            post = updatedPost
            errorMessage = nil
            return updatedPost
        } catch {
            guard !scope.wasCancelled(error) else { return nil }
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func toggleFavorite() async -> CommunityPost? {
        let scope = CampusOperationScope()
        guard !isFavoriteLoading else { return nil }
        isFavoriteLoading = true
        defer { isFavoriteLoading = false }

        do {
            let updatedPost = try await repository.togglePostFavorite(postID: postID)
            try scope.check()
            post = updatedPost
            errorMessage = nil
            return updatedPost
        } catch {
            guard !scope.wasCancelled(error) else { return nil }
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func reportPost(reason: String) async -> Bool {
        let scope = CampusOperationScope()
        do {
            try await repository.reportPost(postID: postID, reason: reason)
            try scope.check()
            errorMessage = nil
            return true
        } catch {
            guard !scope.wasCancelled(error) else { return false }
            errorMessage = error.localizedDescription
            return false
        }
    }

    func deletePost() async -> Bool {
        let scope = CampusOperationScope()
        do {
            try await repository.deletePost(postID: postID)
            try scope.check()
            errorMessage = nil
            return true
        } catch {
            guard !scope.wasCancelled(error) else { return false }
            errorMessage = error.localizedDescription
            return false
        }
    }

    func blockPostAuthor() async -> Bool {
        let scope = CampusOperationScope()
        do {
            try await repository.blockUser(userID: post.authorID, reason: "用户主动屏蔽")
            try scope.check()
            errorMessage = nil
            return true
        } catch {
            guard !scope.wasCancelled(error) else { return false }
            errorMessage = error.localizedDescription
            return false
        }
    }

    func reportComment(_ comment: CommunityComment, reason: String) async {
        let scope = CampusOperationScope()
        do {
            try await repository.reportComment(commentID: comment.id, reason: reason)
            try scope.check()
            removeComment(id: comment.id)
            errorMessage = nil
        } catch {
            guard !scope.wasCancelled(error) else { return }
            errorMessage = error.localizedDescription
        }
    }

    func blockCommentAuthor(_ comment: CommunityComment) async {
        let scope = CampusOperationScope()
        do {
            try await repository.blockUser(userID: comment.authorID, reason: "用户主动屏蔽")
            try scope.check()
            commentThreads = commentThreads.compactMap { thread in
                guard thread.root.authorID != comment.authorID else { return nil }
                return CommunityCommentThread(
                    root: thread.root,
                    replies: thread.replies.filter { $0.authorID != comment.authorID }
                )
            }
            errorMessage = nil
        } catch {
            guard !scope.wasCancelled(error) else { return }
            errorMessage = error.localizedDescription
        }
    }

    private func currentComment(id: UUID) -> CommunityComment? {
        comments.first { $0.id == id }
    }

    private func replaceComment(_ comment: CommunityComment) {
        guard let threadIndex = commentThreads.firstIndex(where: {
            $0.root.id == comment.id || $0.replies.contains(where: { $0.id == comment.id })
        }) else { return }

        var thread = commentThreads[threadIndex]
        if thread.root.id == comment.id {
            thread = CommunityCommentThread(root: comment, replies: thread.replies)
        } else if let replyIndex = thread.replies.firstIndex(where: { $0.id == comment.id }) {
            var replies = thread.replies
            replies[replyIndex] = comment
            thread = CommunityCommentThread(root: thread.root, replies: replies)
        }
        commentThreads[threadIndex] = thread
    }

    private func removeComment(id: UUID) {
        if let rootIndex = commentThreads.firstIndex(where: { $0.root.id == id }) {
            commentThreads.remove(at: rootIndex)
            return
        }
        commentThreads = commentThreads.map { thread in
            CommunityCommentThread(
                root: thread.root,
                replies: thread.replies.filter { $0.id != id }
            )
        }
    }
}

struct RealCommunitySectionView: View {
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(\.leafyControlScale) private var leafyControlScale
    @Environment(\.leafyLanguage) private var leafyLanguage
    @Environment(\.leafyDependencies) private var dependencies
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var appNavigation: AppNavigationCoordinator
    @Binding var selectedCategory: String?
    @Binding var isShowingHotPosts: Bool
    @Binding var contentFilter: CommunityFeedContentFilter
    @Binding var isFeedAtTop: Bool
    @Binding var selectedPost: CommunityPost?
    @Binding var hasAcceptedTerms: Bool?
    let requestProfileCompletion: () -> Void
    let refreshID: UUID

    @ObservedObject var viewModel: CommunityFeedViewModel
    var topContentInset: CGFloat = 0
    var onVerticalScroll: ((LeafyVerticalScrollSample) -> Void)? = nil
    @ObservedObject private var sessionManager = CommunitySessionManager.shared
    @ObservedObject private var publishCoordinator = CommunityPublishCoordinator.shared
    @State private var showingTermsSheet = false
    @State private var hasPresentedTermsGate = false
    @State private var selectedPoll: CommunityPoll?
    @State private var reportTarget: CommunityModerationTarget?
    @State private var blockTargetPost: CommunityPost?
    @State private var deleteTargetPost: CommunityPost?
    @State private var operationAlert: LeafyOperationAlert?
    @State private var bannerRefreshID = UUID()
    @State private var isBannerVisible = false
    @State private var refreshFeedback: CommunityRefreshFeedback?

    private var feedQuery: CommunityFeedQuery {
        if isShowingHotPosts {
            return .hot
        }
        return CommunityFeedQuery(
            category: selectedCategory,
            contentFilter: contentFilter
        )
    }

    private var feedTaskID: CommunityFeedTaskID {
        CommunityFeedTaskID(refreshID: refreshID, query: feedQuery)
    }

    private var feedRealtimeTaskID: CommunityFeedRealtimeTaskID {
        CommunityFeedRealtimeTaskID(
            campusID: ActiveCampusContext.descriptor.id.rawValue,
            isActive: scenePhase == .active
                && appNavigation.isCampusCommunityActive
                && hasAcceptedTerms == true
        )
    }

    private var communityAccessGate: CommunityAccessGate {
        CommunityAccessGate(
            sessionManager: sessionManager,
            termsChecker: dependencies.communityRepository
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.card) {
            if hasAcceptedTerms == false {
                CommunityTermsPromptCard {
                    showingTermsSheet = true
                }
            } else {
                ScrollViewReader { scrollProxy in
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 0) {
                            GeometryReader { geometry in
                                Color.clear.preference(
                                    key: CommunityFeedTopPreferenceKey.self,
                                    value: geometry.frame(in: .named("community-feed-scroll")).minY
                                )
                            }
                            .frame(height: 0)
                            .id(CommunityFeedScrollAnchor.top)

                            LazyVStack(alignment: .leading, spacing: 0) {
                                CommunityBannerSlot(
                                    repository: dependencies.communityBannerRepository,
                                    refreshID: bannerRefreshID,
                                    campusID: ActiveCampusContext.descriptor.id.rawValue,
                                    isVisible: $isBannerVisible
                                )
                                if let message = publishCoordinator.storageError {
                                    VStack(alignment: .leading, spacing: AppSpacing.compact) {
                                        Text("发布队列暂不可用").font(.headline)
                                        Text(message).font(.footnote).foregroundStyle(.secondary)
                                        Button("重试", action: publishCoordinator.retryStorage)
                                    }
                                    .padding(AppSpacing.card)
                                    .leafyCardStyle()
                                }
                                if !publishCoordinator.visibleTasks.isEmpty {
                                    CommunityPublishTaskStrip(tasks: publishCoordinator.visibleTasks)
                                        .padding(.top, isBannerVisible ? AppSpacing.card : 0)
                                }
                                VStack(alignment: .leading, spacing: AppSpacing.card) {
                                    feedContent
                                }
                                .padding(
                                    .top,
                                    isBannerVisible || !publishCoordinator.visibleTasks.isEmpty
                                        ? AppSpacing.card
                                        : 0
                                )

                                if !viewModel.items.isEmpty {
                                    loadMoreFooter
                                        .padding(.top, AppSpacing.card)
                                }
                            }
                            .padding(.top, topContentInset + 8 * leafyControlScale)
                            .padding(.bottom, 40)
                        }
                    }
                    .leafyCampusScrollEdges()
                    .leafyVerticalScrollObserver(enabled: !viewModel.items.isEmpty, onChange: onVerticalScroll)
                    .coordinateSpace(name: "community-feed-scroll")
                    .onPreferenceChange(CommunityFeedTopPreferenceKey.self) { minY in
                        let newValue = minY >= -(8 * leafyControlScale)
                        guard isFeedAtTop != newValue else { return }
                        withAnimation(accessibilityReduceMotion ? nil : .easeOut(duration: 0.18)) {
                            isFeedAtTop = newValue
                        }
                    }
                    .refreshable {
                        guard !CommunityDiagnosticsOptions.disablesFeedLoad else {
                            CommunityDiagnostics.log.info("Community feed refresh skipped by diagnostics")
                            return
                        }
                        let result = await viewModel.load(mode: .refresh, query: feedQuery)
                        bannerRefreshID = UUID()
                        presentRefreshFeedback(for: result)
                    }
                    .overlay(alignment: .top) {
                        communityFeedStatusOverlay(scrollProxy: scrollProxy)
                            .padding(.top, topContentInset + 8 * leafyControlScale)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task(id: refreshID) {
            CommunityDiagnostics.log.info("Community terms task began")
            await refreshTermsState()
        }
        .task(id: feedTaskID) {
            CommunityDiagnostics.log.info("Community feed task began for query \(feedQuery.cacheKey, privacy: .public)")
            await loadFeedForCurrentQuery()
        }
        .task(id: feedRealtimeTaskID) {
            guard feedRealtimeTaskID.isActive else { return }
            await viewModel.observeFeedChanges(campusID: feedRealtimeTaskID.campusID)
        }
        .task(id: refreshFeedback?.id) {
            guard let feedback = refreshFeedback else { return }
            do {
                try await Task.sleep(for: feedback.dismissDelay)
            } catch {
                return
            }
            guard refreshFeedback?.id == feedback.id else { return }
            withAnimation(accessibilityReduceMotion ? nil : .easeOut(duration: 0.18)) {
                refreshFeedback = nil
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .communityPublishTaskDidFinish)) { notification in
            guard (notification.userInfo?["succeeded"] as? Bool) == true else { return }
            Task {
                await viewModel.load(mode: .refresh, query: feedQuery)
            }
        }
        .leafySheet(isPresented: $showingTermsSheet) {
            CommunityTermsAgreementSheet {
                hasAcceptedTerms = true
                operationAlert = .success(L10n.text("设置已保存。", language: leafyLanguage))
            }
            .presentationDetents([.large])
        }
        .leafySheet(item: $selectedPoll) { poll in
            CommunityPollDetailSheet(
                poll: poll,
                isLoading: viewModel.activePollIDs.contains(poll.id),
                canDelete: false,
                onVote: { option in
                    await vote(poll: poll, option: option)
                },
                onDelete: {}
            )
            .presentationDetents([.medium, .large])
        }
        .leafyOperationAlert($operationAlert)
        .confirmationDialog("举报内容", isPresented: Binding(
            get: { reportTarget != nil },
            set: { if !$0 { reportTarget = nil } }
        ), titleVisibility: .visible) {
            ForEach(communityReportReasons, id: \.self) { reason in
                Button(reason) {
                    submitReport(reason: reason)
                }
            }
            Button("取消", role: .cancel) {
                reportTarget = nil
            }
        } message: {
            Text("举报后该内容会立即从你的页面移除，并进入 24 小时审核队列。")
        }
        .confirmationDialog("屏蔽该用户？", isPresented: Binding(
            get: { blockTargetPost != nil },
            set: { if !$0 { blockTargetPost = nil } }
        ), titleVisibility: .visible) {
            Button("屏蔽", role: .destructive) {
                blockSelectedPostAuthor()
            }
            Button("取消", role: .cancel) {
                blockTargetPost = nil
            }
        } message: {
            Text("屏蔽后将不再看到该用户的帖子、评论和通知。")
        }
        .confirmationDialog("删除这条帖子？", isPresented: Binding(
            get: { deleteTargetPost != nil },
            set: { if !$0 { deleteTargetPost = nil } }
        ), titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                deleteSelectedPost()
            }
            Button("取消", role: .cancel) {
                deleteTargetPost = nil
            }
        }
    }

    @ViewBuilder
    private func communityFeedStatusOverlay(scrollProxy: ScrollViewProxy) -> some View {
        VStack(spacing: 8) {
            if viewModel.hasPendingRefresh {
                Button {
                    guard viewModel.applyPendingSnapshot() else { return }
                    if accessibilityReduceMotion {
                        scrollProxy.scrollTo(CommunityFeedScrollAnchor.top, anchor: .top)
                    } else {
                        withAnimation(.snappy) {
                            scrollProxy.scrollTo(CommunityFeedScrollAnchor.top, anchor: .top)
                        }
                    }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 14, weight: .semibold))
                        Text(L10n.text("有新内容", language: leafyLanguage))
                            .leafyBody()
                            .fontWeight(.semibold)
                    }
                    .foregroundStyle(AppTheme.accentEmphasis)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .leafyGlassSurface(
                        in: Capsule(),
                        tint: AppTheme.accent.opacity(0.12),
                        fallbackFill: AppTheme.cardElevated.opacity(0.96),
                        isInteractive: true
                    )
                }
                .buttonStyle(.plain)
                .accessibilityHint(L10n.text("显示最新内容并回到顶部", language: leafyLanguage))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if let refreshFeedback {
                HStack(spacing: 7) {
                    Image(systemName: refreshFeedback.systemImage)
                        .font(.system(size: 14, weight: .semibold))
                    Text(refreshFeedback.message)
                        .leafyBody()
                        .fontWeight(.semibold)
                        .multilineTextAlignment(.center)
                }
                .foregroundStyle(refreshFeedback.tint)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .leafyGlassSurface(
                    in: Capsule(),
                    tint: refreshFeedback.tint.opacity(0.1),
                    fallbackFill: AppTheme.cardElevated.opacity(0.96)
                )
                .accessibilityElement(children: .combine)
                .accessibilityLabel(refreshFeedback.message)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .frame(maxWidth: .infinity)
        .animation(
            accessibilityReduceMotion ? nil : .easeOut(duration: 0.2),
            value: viewModel.hasPendingRefresh
        )
        .animation(
            accessibilityReduceMotion ? nil : .easeOut(duration: 0.2),
            value: refreshFeedback?.id
        )
    }

    private func presentRefreshFeedback(for result: CommunityFeedRefreshResult) {
        guard let feedback = CommunityRefreshFeedback.make(result: result, language: leafyLanguage) else {
            return
        }
        withAnimation(accessibilityReduceMotion ? nil : .easeOut(duration: 0.2)) {
            refreshFeedback = feedback
        }
        UIAccessibility.post(notification: .announcement, argument: feedback.message)
    }

    @ViewBuilder
    private var feedContent: some View {
        if (viewModel.isLoading || viewModel.isLoadingPolls) && viewModel.items.isEmpty {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
        } else if let errorMessage = viewModel.errorMessage, viewModel.items.isEmpty {
            CommunityErrorCard(message: errorMessage) {
                Task { await viewModel.load(mode: .refresh, query: feedQuery) }
            }
        } else if let pollErrorMessage = viewModel.pollErrorMessage, viewModel.items.isEmpty {
            CommunityErrorCard(message: pollErrorMessage) {
                Task { await viewModel.retryPolls() }
            }
        } else if viewModel.items.isEmpty && feedQuery.contentFilter == .polls {
            ContentUnavailableView {
                LeafyEmptyLabel(title: "暂无投票", systemImage: "chart.bar.xaxis")
            } description: {
                Text("有同学发起新投票后会显示在这里。")
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
        } else if viewModel.items.isEmpty && feedQuery.category == nil && !feedQuery.hasSearch {
            if feedQuery.mode.isHot {
                ContentUnavailableView {
                    LeafyEmptyLabel(title: "暂无热门帖子", systemImage: "flame")
                } description: {
                    Text("近 30 天有新互动后会显示在这里。")
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            } else {
                ContentUnavailableView("请下拉刷新", systemImage: "text.bubble", description: Text("以获取社区最新内容"))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
            }
        } else if viewModel.items.isEmpty {
            ContentUnavailableView {
                LeafyEmptyLabel(title: "没有匹配的帖子", systemImage: "magnifyingglass")
            } description: {
                Text("换个分类或关键词试试。")
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
        } else {
            if feedQuery.mode.isHot {
                VStack(alignment: .leading, spacing: 4) {
                    Text("近 30 天热门")
                        .leafyHeadline()
                        .foregroundStyle(AppTheme.primaryText)
                    Text("按评论和点赞互动热度排序")
                        .microCaption()
                        .foregroundStyle(AppTheme.secondaryText)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            CommunityMasonryGrid(items: viewModel.items, spacing: 10) { item in
                masonryItem(item)
            }

            if let pollErrorMessage = viewModel.pollErrorMessage {
                CommunityErrorCard(message: pollErrorMessage) {
                    Task { await viewModel.retryPolls() }
                }
            }
        }
    }

    @ViewBuilder
    private func masonryItem(_ item: CommunityFeedItem) -> some View {
        switch item {
        case .post(let post):
            CommunityMasonryPostCard(
                post: post,
                onOpen: {
                    selectedPost = post
                }
            )
            .contextMenu {
                ShareLink(item: post.shareURL, subject: Text(post.title), message: Text(post.shareText)) {
                    Label("分享链接", systemImage: "link")
                }

                Button(role: .destructive) {
                    reportTarget = .post(post)
                } label: {
                    Label("举报", systemImage: "exclamationmark.bubble")
                }

                if post.authorID != sessionManager.currentUserID {
                    Button(role: .destructive) {
                        blockTargetPost = post
                    } label: {
                        Label("屏蔽该用户", systemImage: "person.crop.circle.badge.xmark")
                    }
                }

                if post.authorID == sessionManager.currentUserID {
                    Button(role: .destructive) {
                        deleteTargetPost = post
                    } label: {
                        Label("删除", systemImage: "trash")
                    }
                }
            }
        case .poll(let poll):
            CommunityMasonryPollCard(poll: poll) {
                selectedPoll = poll
            }
        }
    }

    @ViewBuilder
    private var loadMoreFooter: some View {
        Group {
            if viewModel.isLoadingMore {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("正在加载更多")
                        .microCaption()
                        .foregroundStyle(AppTheme.secondaryText)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
            } else if viewModel.hasMoreItems {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.down.circle")
                        .font(.system(size: 13, weight: .medium))
                    Text("继续滑动加载更多")
                        .microCaption()
                }
                .foregroundStyle(AppTheme.tertiaryText)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
            } else if !feedQuery.mode.isHot {
                Text("已经到底了")
                    .microCaption()
                    .foregroundStyle(AppTheme.tertiaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
        }
        .task(id: viewModel.feedGeneration) {
            guard viewModel.hasMoreItems, !viewModel.isLoading, !viewModel.isLoadingMore else { return }
            await viewModel.loadMoreIfNeeded()
        }
    }

    @MainActor
    private func refreshTermsState() async {
        guard !CommunityDiagnosticsOptions.disablesTermsGate else {
            CommunityDiagnostics.log.info("Community terms task skipped by diagnostics")
            hasAcceptedTerms = true
            return
        }
        switch await communityAccessGate.evaluate(.communityEntry) {
        case .allowed:
            hasAcceptedTerms = true
        case .requiresTermsAcceptance:
            hasAcceptedTerms = false
            if !hasPresentedTermsGate {
                hasPresentedTermsGate = true
                showingTermsSheet = true
            }
        case .requiresProfileCompletion, .failed:
            hasAcceptedTerms = nil
        }
    }

    private func loadFeedForCurrentQuery() async {
        guard !CommunityDiagnosticsOptions.disablesFeedLoad else {
            CommunityDiagnostics.log.info("Community feed load skipped by diagnostics")
            return
        }
        guard await CommunityFeedSearchDebounce.waitIfNeeded(for: feedQuery) else { return }
        await viewModel.load(query: feedQuery)
    }

    private func submitReport(reason: String) {
        guard let target = reportTarget else { return }
        reportTarget = nil
        Task {
            switch target {
            case .post(let post):
                if let error = await viewModel.report(post: post, reason: reason) {
                    viewModel.errorMessage = error
                } else {
                    operationAlert = .success(L10n.text("举报已提交。", language: leafyLanguage))
                }
            case .comment:
                break
            }
        }
    }

    private func blockSelectedPostAuthor() {
        guard let post = blockTargetPost else { return }
        blockTargetPost = nil
        Task {
            if let error = await viewModel.blockAuthor(of: post) {
                viewModel.errorMessage = error
            } else {
                operationAlert = .success(L10n.text("已屏蔽该用户。", language: leafyLanguage))
            }
        }
    }

    private func deleteSelectedPost() {
        guard let post = deleteTargetPost else { return }
        deleteTargetPost = nil
        Task {
            if let error = await viewModel.delete(post: post) {
                viewModel.errorMessage = error
            } else {
                operationAlert = .success(L10n.text("帖子已删除。", language: leafyLanguage))
            }
        }
    }

    private func vote(poll: CommunityPoll, option: CommunityPollOption) async {
        switch await communityAccessGate.evaluate(.postCreation, forceBootstrap: true) {
        case .allowed:
            break
        case .requiresProfileCompletion:
            selectedPoll = nil
            viewModel.errorMessage = L10n.text("投票前需要先完善社区资料。", language: leafyLanguage)
            requestProfileCompletion()
            return
        case .requiresTermsAcceptance:
            selectedPoll = nil
            showingTermsSheet = true
            viewModel.errorMessage = L10n.text("投票前需要先同意社区条款。", language: leafyLanguage)
            return
        case .failed(let message):
            viewModel.errorMessage = message
            return
        }

        if let updatedPoll = await viewModel.votePoll(pollID: poll.id, optionID: option.id) {
            selectedPoll = updatedPoll
            operationAlert = .success(L10n.text("已记录你的选择。", language: leafyLanguage))
        }
    }
}

struct CommunityPollFeedCard: View {
    @AppStorage("appThemeColorPreference") private var appThemeColorPreferenceRaw = AppThemeColorPreference.green
        .rawValue

    let poll: CommunityPoll
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(themeColor.opacity(0.14))
                    Image(systemName: "chart.bar.xaxis")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(AppTheme.accentEmphasis)
                }
                .frame(width: 42, height: 42)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text("投票")
                            .microCaption()
                            .fontWeight(.semibold)
                            .foregroundStyle(AppTheme.accentEmphasis)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(AppTheme.accentSoft, in: Capsule())

                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(AppTheme.secondaryText)
                    }

                    Text(poll.question)
                        .leafyHeadline()
                        .foregroundStyle(AppTheme.primaryText)
                        .multilineTextAlignment(.leading)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 10) {
                        Label(poll.statusText, systemImage: poll.isClosed ? "clock" : "chart.bar.xaxis")
                        Label("\(poll.totalVoteCount) 人参与", systemImage: "person.2")
                        if let closesAtText = poll.closesAtText {
                            Label(poll.isClosed ? "已截止" : "\(closesAtText) 截止", systemImage: "calendar")
                        }
                        if poll.isDeletionPending {
                            Label("删除审核中", systemImage: "hourglass")
                        }
                    }
                    .microCaption()
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: AppRadius.medium, style: .continuous))
        }
        .buttonStyle(.plain)
        .leafyCardStyle()
    }

    private var themeColor: Color {
        AppThemeColorPreference.storedValue(appThemeColorPreferenceRaw).swatchColor
    }
}

struct CommunityPollDetailSheet: View {
    @Environment(\.dismiss) private var dismiss

    let poll: CommunityPoll
    let isLoading: Bool
    let canDelete: Bool
    let onVote: (CommunityPollOption) async -> Void
    let onDelete: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                CommunityPollCard(
                    poll: poll,
                    isLoading: isLoading,
                    canDelete: canDelete,
                    onVote: onVote,
                    onDelete: onDelete
                )
                .padding(AppSpacing.page)
            }
            .background(LeafyPageBackground())
            .navigationTitle("投票")
            .leafyInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .leafyLeading) {
                    Button("关闭") {
                        dismiss()
                    }
                }
            }
        }
    }
}

struct CommunityTopicFilterBar: View {
    @Binding var selectedCategory: String?
    @Binding var isShowingHotPosts: Bool
    @Binding var contentFilter: CommunityFeedContentFilter

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                CommunityCategoryPill(
                    title: "热门",
                    isSelected: isShowingHotPosts
                ) {
                    selectHot()
                }

                CommunityCategoryPill(
                    title: "全部",
                    isSelected: selectedCategory == nil && !isShowingHotPosts && contentFilter == .all
                ) {
                    selectCategory(nil)
                }

                CommunityCategoryPill(
                    title: "投票",
                    isSelected: contentFilter == .polls
                ) {
                    selectPolls()
                }

                ForEach(communityCategories, id: \.self) { category in
                    CommunityCategoryPill(
                        title: category,
                        isSelected: selectedCategory == category && !isShowingHotPosts
                    ) {
                        selectCategory(category)
                    }
                }
            }
            .padding(.vertical, 2)
        }
        .leafyTransparentHorizontalScrollRail()
    }

    private func selectCategory(_ category: String?) {
        withAnimation(.snappy) {
            isShowingHotPosts = false
            selectedCategory = category
            contentFilter = category == nil ? .all : .posts
        }
    }

    private func selectHot() {
        withAnimation(.snappy) {
            selectedCategory = nil
            isShowingHotPosts = true
            contentFilter = .posts
        }
    }

    private func selectPolls() {
        withAnimation(.snappy) {
            selectedCategory = nil
            isShowingHotPosts = false
            contentFilter = .polls
        }
    }
}

struct CommunityFeedTopPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

struct CommunitySearchSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.leafyLanguage) private var leafyLanguage
    @StateObject private var viewModel = CommunityFeedViewModel()
    @State private var searchText = ""
    @State private var searchRefreshID = UUID()
    @State private var selectedPost: CommunityPost?
    @FocusState private var isSearchFieldFocused: Bool

    private var searchQuery: CommunityFeedQuery {
        CommunityFeedQuery(search: searchText)
    }

    private var searchTaskID: CommunityFeedTaskID {
        CommunityFeedTaskID(refreshID: searchRefreshID, query: searchQuery)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: AppSpacing.card) {
                searchField
                    .padding(.horizontal, AppSpacing.page)

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: AppSpacing.card) {
                        searchContent
                    }
                    .padding(.horizontal, AppSpacing.page)
                    .padding(.bottom, AppSpacing.page)
                }
                .refreshable {
                    guard searchQuery.hasSearch else { return }
                    await viewModel.load(mode: .refresh, query: searchQuery)
                }
            }
            .padding(.top, AppSpacing.micro)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(LeafyPageBackground())
            .navigationTitle("搜索帖子")
            .leafyInlineNavigationTitle()
            .onAppear {
                isSearchFieldFocused = true
            }
            .toolbar {
                ToolbarItem(placement: .leafyLeading) {
                    Button("关闭") {
                        dismiss()
                    }
                }
            }
            .task(id: searchTaskID) {
                await loadSearchResults()
            }
            .leafySheet(item: $selectedPost) { post in
                RealCommunityPostDetailSheet(post: post) { _ in
                    searchRefreshID = UUID()
                } onPostRemoved: {
                    selectedPost = nil
                    searchRefreshID = UUID()
                }
                .presentationDetents([.medium, .large])
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.primary)

            TextField("搜索帖子", text: $searchText)
                .focused($isSearchFieldFocused)
                .leafyDisableAutocapitalization()
                .autocorrectionDisabled()
                .leafyBody()

            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(AppTheme.tertiaryText)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清空搜索")
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
        .leafyGlassSurface(
            in: Capsule(),
            isInteractive: true
        )
    }

    @ViewBuilder
    private var searchContent: some View {
        if !searchQuery.hasSearch {
            ContentUnavailableView("搜索社区帖子", systemImage: "magnifyingglass", description: Text("输入关键词查找标题、正文或话题。"))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
        } else if viewModel.isLoading && viewModel.posts.isEmpty {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
        } else if let errorMessage = viewModel.errorMessage, viewModel.posts.isEmpty {
            CommunityErrorCard(message: errorMessage) {
                searchRefreshID = UUID()
            }
        } else if viewModel.posts.isEmpty {
            ContentUnavailableView {
                LeafyEmptyLabel(title: "没有匹配的帖子", systemImage: "magnifyingglass")
            } description: {
                Text("换个关键词试试。")
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
        } else {
            ForEach(viewModel.posts) { post in
                RealCommunityPostCard(
                    post: post,
                    allowsImagePreview: false,
                    onOpen: {
                        selectedPost = post
                    }
                )
            }
        }
    }

    private func loadSearchResults() async {
        guard searchQuery.hasSearch else { return }
        guard await CommunityFeedSearchDebounce.waitIfNeeded(for: searchQuery) else { return }
        await viewModel.load(query: searchQuery)
    }
}

struct CommunityPollsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.leafyLanguage) private var leafyLanguage
    @Environment(\.leafyDependencies) private var dependencies
    @ObservedObject private var sessionManager = CommunitySessionManager.shared
    @StateObject private var viewModel = CommunityPollsViewModel()
    @State private var showingComposer = false
    @State private var showingProfileEditor = false
    @State private var showingTermsSheet = false
    @State private var deletionTarget: CommunityPoll?
    @State private var operationAlert: LeafyOperationAlert?

    private var communityAccessGate: CommunityAccessGate {
        CommunityAccessGate(
            sessionManager: sessionManager,
            termsChecker: dependencies.communityRepository
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: AppSpacing.card) {
                    pollsContent
                }
                .padding(AppSpacing.page)
            }
            .background(LeafyPageBackground())
            .navigationTitle("投票")
            .leafyInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .leafyLeading) {
                    Button("关闭") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .leafyTrailing) {
                    Button {
                        Task { await handleComposerTapped() }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("发布投票")
                }
            }
            .refreshable {
                await viewModel.load()
            }
            .task {
                await viewModel.load()
            }
            .leafySheet(isPresented: $showingComposer) {
                CommunityPollComposerSheet(viewModel: viewModel) {
                    operationAlert = .success(L10n.text("投票已提交审核。", language: leafyLanguage))
                }
                .presentationDetents([.medium, .large])
            }
            .leafySheet(isPresented: $showingProfileEditor) {
                CommunityProfileEditorSheet()
                    .presentationDetents([.medium, .large])
            }
            .leafySheet(isPresented: $showingTermsSheet) {
                CommunityTermsAgreementSheet {
                    operationAlert = .success(L10n.text("设置已保存。", language: leafyLanguage))
                }
                .presentationDetents([.large])
            }
            .confirmationDialog("申请删除这个投票？", isPresented: Binding(
                get: { deletionTarget != nil },
                set: { if !$0 { deletionTarget = nil } }
            ), titleVisibility: .visible) {
                Button("提交申请", role: .destructive) {
                    requestSelectedPollDeletion()
                }
                Button("取消", role: .cancel) {
                    deletionTarget = nil
                }
            } message: {
                Text("提交后需后台审核。审核前投票会继续公开展示。")
            }
            .leafyOperationAlert($operationAlert)
        }
    }

    @ViewBuilder
    private var pollsContent: some View {
        if viewModel.isLoading && viewModel.polls.isEmpty {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
        } else if let errorMessage = viewModel.errorMessage, viewModel.polls.isEmpty {
            CommunityErrorCard(message: errorMessage) {
                Task { await viewModel.load() }
            }
        } else if viewModel.polls.isEmpty {
            ContentUnavailableView {
                LeafyEmptyLabel(title: "暂无投票", systemImage: "chart.bar.xaxis")
            } description: {
                Text("发布一个单选投票，大家投完后就能看到统计。")
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
        } else {
            ForEach(viewModel.polls) { poll in
                CommunityPollCard(
                    poll: poll,
                    isLoading: viewModel.activePollIDs.contains(poll.id),
                    canDelete: poll.authorID == sessionManager.currentUserID && poll.canRequestDeletion,
                    onVote: { option in
                        await vote(poll: poll, option: option)
                    },
                    onDelete: {
                        deletionTarget = poll
                    }
                )
            }
        }
    }

    @MainActor
    private func handleComposerTapped() async {
        switch await communityAccessGate.evaluate(.postCreation, forceBootstrap: true) {
        case .allowed:
            showingComposer = true
        case .requiresProfileCompletion:
            showingProfileEditor = true
            viewModel.errorMessage = L10n.text("发布投票前需要先完善社区资料。", language: leafyLanguage)
        case .requiresTermsAcceptance:
            showingTermsSheet = true
            viewModel.errorMessage = L10n.text("发布投票前需要先同意社区条款。", language: leafyLanguage)
        case .failed(let message):
            viewModel.errorMessage = message
        }
    }

    @MainActor
    private func vote(poll: CommunityPoll, option: CommunityPollOption) async {
        switch await communityAccessGate.evaluate(.postCreation, forceBootstrap: true) {
        case .allowed:
            break
        case .requiresProfileCompletion:
            showingProfileEditor = true
            viewModel.errorMessage = L10n.text("投票前需要先完善社区资料。", language: leafyLanguage)
            return
        case .requiresTermsAcceptance:
            showingTermsSheet = true
            viewModel.errorMessage = L10n.text("投票前需要先同意社区条款。", language: leafyLanguage)
            return
        case .failed(let message):
            viewModel.errorMessage = message
            return
        }

        if await viewModel.vote(pollID: poll.id, optionID: option.id) {
            operationAlert = .success(L10n.text("已记录你的选择。", language: leafyLanguage))
        }
    }

    private func requestSelectedPollDeletion() {
        guard let poll = deletionTarget else { return }
        deletionTarget = nil
        Task {
            if await viewModel.requestDeletion(poll: poll, reason: nil) {
                operationAlert = .success(L10n.text("删除申请已提交。", language: leafyLanguage))
            }
        }
    }
}

struct CommunityPollCard: View {
    let poll: CommunityPoll
    let isLoading: Bool
    let canDelete: Bool
    let onVote: (CommunityPollOption) async -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header

            VStack(alignment: .leading, spacing: 8) {
                Text(poll.question)
                    .leafyHeadline()
                    .foregroundStyle(AppTheme.primaryText)
                    .fixedSize(horizontal: false, vertical: true)

                if let detail = poll.detail?.trimmingCharacters(in: .whitespacesAndNewlines), !detail.isEmpty {
                    Text(detail)
                        .leafyBody()
                        .foregroundStyle(AppTheme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(spacing: 10) {
                ForEach(poll.options) { option in
                    optionRow(option)
                }
            }

            footer
        }
        .padding(18)
        .leafyCardStyle()
    }

    private var header: some View {
        HStack(spacing: 9) {
            CommunityAvatarView(profile: poll.author, size: 34)

            VStack(alignment: .leading, spacing: 2) {
                Text(poll.displayAuthorName)
                    .leafySubheadline()
                    .fontWeight(.semibold)
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Text(poll.relativeTimestamp)
                    .microCaption()
                    .foregroundStyle(AppTheme.secondaryText)
            }

            Spacer()

            Text(poll.statusText)
                .microCaption()
                .foregroundStyle(poll.isClosed ? AppTheme.secondaryText : AppTheme.accentEmphasis)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(poll.isClosed ? AppTheme.softFill : AppTheme.accentSoft, in: Capsule())

            if canDelete {
                Menu {
                    Button(role: .destructive, action: onDelete) {
                        Label("申请删除", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(AppTheme.secondaryText)
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Label("\(poll.totalVoteCount) 票", systemImage: "person.2")
            if poll.isPendingReview {
                Text("·")
                Label("通过审核后公开", systemImage: "hourglass")
            }
            if poll.isDeletionPending {
                Text("·")
                Label("删除申请审核中", systemImage: "hourglass")
            }
            if let closesAtText = poll.closesAtText {
                Text("·")
                Label(poll.isClosed ? "截止于 \(closesAtText)" : "\(closesAtText) 截止", systemImage: "clock")
            }
        }
        .microCaption()
        .foregroundStyle(AppTheme.secondaryText)
    }

    private func optionRow(_ option: CommunityPollOption) -> some View {
        let isSelected = poll.viewerOptionID == option.id

        return Button {
            guard poll.canVote, !isLoading else { return }
            Task { await onVote(option) }
        } label: {
            CommunityPollOptionProgressRow(
                option: option,
                totalVotes: poll.totalVoteCount,
                isSelected: isSelected,
                isCompact: false,
                isLoading: isLoading && isSelected
            )
            .padding(12)
            .background(
                isSelected ? AppTheme.accentSoft.opacity(0.72) : AppTheme.softFill,
                in: RoundedRectangle(cornerRadius: AppRadius.medium, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: AppRadius.medium, style: .continuous)
                    .stroke(isSelected ? AppTheme.accent.opacity(0.32) : AppTheme.separator, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: AppRadius.medium, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!poll.canVote || isLoading)
    }
}

struct CommunityPollOptionProgressRow: View {
    let option: CommunityPollOption
    let totalVotes: Int
    let isSelected: Bool
    let isCompact: Bool
    var isLoading = false

    private var share: Double {
        option.voteShare(totalVotes: totalVotes)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: isCompact ? 5 : 8) {
            HStack(spacing: isCompact ? 6 : 10) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: isCompact ? 13 : 17, weight: .semibold))
                    .foregroundStyle(isSelected ? AppTheme.accentEmphasis : AppTheme.tertiaryText)
                    .frame(width: isCompact ? 16 : 22)

                Text(option.text)
                    .font(isCompact ? .caption : .subheadline)
                    .fontWeight(isCompact ? .medium : .regular)
                    .foregroundStyle(AppTheme.primaryText)
                    .multilineTextAlignment(.leading)
                    .lineLimit(isCompact ? 2 : nil)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Text(option.percentageText(totalVotes: totalVotes))
                        .microCaption()
                        .foregroundStyle(AppTheme.secondaryText)
                        .monospacedDigit()
                }
            }

            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(AppTheme.fill)
                    if share > 0 {
                        Capsule()
                            .fill(isSelected ? AppTheme.accent : AppTheme.accentSoft)
                            .frame(width: geometry.size.width * share)
                    }
                }
            }
            .frame(height: isCompact ? 5 : 6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(option.text)
        .accessibilityValue("\(option.percentageText(totalVotes: totalVotes))，\(option.voteCount) 票")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct CommunityPollComposerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.leafyLanguage) private var leafyLanguage
    @ObservedObject var viewModel: CommunityPollsViewModel
    let onPosted: () -> Void

    @State private var question = ""
    @State private var detail = ""
    @State private var options = ["", ""]
    @State private var hasDeadline = false
    @State private var closesAt = Calendar.current.date(byAdding: .day, value: 3, to: Date()) ?? Date()
    @State private var isSubmitting = false

    private var input: CreatePollInput {
        CreatePollInput(
            question: question,
            detail: detail,
            options: options,
            closesAt: hasDeadline ? ISO8601DateFormatter().string(from: closesAt) : nil
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.card) {
                    LeafySectionTitle("发布投票", subtitle: "每人只能选择一个选项，提交后可以在截止前改票。")

                    if let errorMessage = viewModel.errorMessage {
                        CommunityInlineError(message: errorMessage)
                    }

                    CommunityPollDraftFields(
                        question: $question,
                        detail: $detail,
                        options: $options,
                        hasDeadline: $hasDeadline,
                        closesAt: $closesAt
                    )
                }
                .padding(AppSpacing.page)
            }
            .background(LeafyPageBackground())
            .navigationTitle("发布投票")
            .leafyInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .leafyLeading) {
                    Button("取消") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .leafyTrailing) {
                    Button(isSubmitting ? L10n.text("发布中", language: leafyLanguage) : L10n.text(
                        "发布",
                        language: leafyLanguage
                    )) {
                        Task { await submit() }
                    }
                    .disabled(isSubmitting || input.validationError != nil)
                }
            }
        }
    }

    private func submit() async {
        isSubmitting = true
        defer { isSubmitting = false }

        if await viewModel.createPoll(input: input) {
            onPosted()
            dismiss()
        }
    }
}

struct CommunityPollDraftFields: View {
    @Binding var question: String
    @Binding var detail: String
    @Binding var options: [String]
    @Binding var hasDeadline: Bool
    @Binding var closesAt: Date

    private var input: CreatePollInput {
        CreatePollInput(
            question: question,
            detail: detail,
            options: options,
            closesAt: hasDeadline ? ISO8601DateFormatter().string(from: closesAt) : nil
        )
    }

    var body: some View {
        pollFields
        optionsFields
        deadlineFields
    }

    private var pollFields: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("问题")
                .leafyHeadline()
            TextField("例如：期末周图书馆开放到几点更合适？", text: $question, axis: .vertical)
                .lineLimit(3, reservesSpace: true)
                .leafyDisableAutocapitalization()
                .autocorrectionDisabled()
                .padding(14)
                .background(AppTheme.fill, in: RoundedRectangle(cornerRadius: AppRadius.medium, style: .continuous))
                .onChange(of: question) { _, newValue in
                    if newValue.count > CommunityPollRules.maxQuestionLength {
                        question = String(newValue.prefix(CommunityPollRules.maxQuestionLength))
                    }
                }

            Text("补充说明")
                .leafyHeadline()
            TextField("可选：说明投票背景或限制条件。", text: $detail, axis: .vertical)
                .lineLimit(5, reservesSpace: true)
                .padding(14)
                .background(AppTheme.fill, in: RoundedRectangle(cornerRadius: AppRadius.medium, style: .continuous))
                .onChange(of: detail) { _, newValue in
                    if newValue.count > CommunityPollRules.maxDetailLength {
                        detail = String(newValue.prefix(CommunityPollRules.maxDetailLength))
                    }
                }
        }
        .padding(18)
        .leafyCardStyle()
    }

    private var optionsFields: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("选项")
                    .leafyHeadline()
                Spacer()
                Text("\(input.normalizedOptions.count)/\(CommunityPollRules.maxOptions)")
                    .microCaption()
                    .foregroundStyle(AppTheme.tertiaryText)
            }

            ForEach(options.indices, id: \.self) { index in
                HStack(spacing: 10) {
                    TextField("选项 \(index + 1)", text: optionBinding(at: index))
                        .leafyDisableAutocapitalization()
                        .autocorrectionDisabled()
                        .padding(14)
                        .background(
                            AppTheme.fill,
                            in: RoundedRectangle(cornerRadius: AppRadius.medium, style: .continuous)
                        )

                    if options.count > CommunityPollRules.minOptions {
                        Button {
                            options.remove(at: index)
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(AppTheme.danger)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("删除选项")
                    }
                }
            }

            if options.count < CommunityPollRules.maxOptions {
                Button {
                    options.append("")
                } label: {
                    Label("添加选项", systemImage: "plus.circle")
                        .leafyBody()
                }
                .buttonStyle(.plain)
                .foregroundStyle(AppTheme.accentEmphasis)
            }
        }
        .padding(18)
        .leafyCardStyle()
    }

    private var deadlineFields: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle("设置截止时间", isOn: $hasDeadline)
                .tint(AppTheme.accent)

            if hasDeadline {
                DatePicker(
                    "截止时间",
                    selection: $closesAt,
                    in: Date().addingTimeInterval(60 * 5)...,
                    displayedComponents: [.date, .hourAndMinute]
                )
            }
        }
        .padding(18)
        .leafyCardStyle()
    }

    private func optionBinding(at index: Int) -> Binding<String> {
        Binding(
            get: { options[index] },
            set: { newValue in
                options[index] = String(newValue.prefix(CommunityPollRules.maxOptionLength))
            }
        )
    }
}

struct CommunityCategoryPill: View {
    @Environment(\.leafyLanguage) private var leafyLanguage
    @Environment(\.leafyThemeColorPreference) private var themeColorPreference

    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(L10n.text(title, language: leafyLanguage))
                .leafyBody()
                .foregroundStyle(isSelected ? AppTheme.accentEmphasis(for: themeColorPreference) : AppTheme.primaryText)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .communityTopicGlassSurface(isSelected: isSelected, themeColorPreference: themeColorPreference)
        }
        .buttonStyle(.plain)
    }
}

private extension View {
    @ViewBuilder
    func communityTopicGlassSurface(
        isSelected: Bool,
        themeColorPreference: AppThemeColorPreference
    ) -> some View {
        let shape = Capsule()

        if #available(iOS 26.0, *) {
            let base = isSelected
                ? Glass.regular.tint(AppTheme.accent(for: themeColorPreference).opacity(0.18))
                : Glass.regular
            self.glassEffect(base.interactive(), in: shape)
        } else {
            communityTopicFallbackSurface(
                isSelected: isSelected,
                themeColorPreference: themeColorPreference,
                shape: shape
            )
        }
    }

    private func communityTopicFallbackSurface(
        isSelected: Bool,
        themeColorPreference: AppThemeColorPreference,
        shape: Capsule
    ) -> some View {
        background(
            isSelected
                ? AppTheme.accent(for: themeColorPreference).opacity(0.16)
                : Color(uiColor: .systemBackground).opacity(0.12),
            in: shape
        )
        .overlay(
            shape.stroke(
                isSelected
                    ? AppTheme.accent(for: themeColorPreference).opacity(0.35)
                    : AppTheme.separator.opacity(0.75),
                lineWidth: 1
            )
        )
    }
}

struct CommunityPublishTaskStrip: View {
    let tasks: [CommunityPublishTask]

    @State private var isExpanded = true
    @ObservedObject private var coordinator = CommunityPublishCoordinator.shared

    private var primaryTask: CommunityPublishTask? {
        tasks.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 12) {
                    statusIcon

                    VStack(alignment: .leading, spacing: 4) {
                        Text(headerTitle)
                            .leafyHeadline()
                            .foregroundStyle(AppTheme.primaryText)
                        Text(headerDetail)
                            .microCaption()
                            .foregroundStyle(AppTheme.secondaryText)
                    }

                    Spacer()

                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppTheme.tertiaryText)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if let primaryTask {
                ProgressView(value: primaryTask.progress)
                    .tint(primaryTask.state == .failed ? .red : AppTheme.accent)
            }

            if isExpanded {
                ForEach(tasks) { task in
                    CommunityPublishTaskRow(task: task, coordinator: coordinator)
                }
            }
        }
        .padding(16)
        .leafyGlassSurface(
            in: RoundedRectangle(cornerRadius: AppRadius.large, style: .continuous),
            isInteractive: true
        )
        .clipShape(
            RoundedRectangle(cornerRadius: AppRadius.large, style: .continuous)
        )
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var statusIcon: some View {
        if primaryTask?.state == .published {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 24))
                .foregroundStyle(.green)
        } else if primaryTask?.state == .failed {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 24))
                .foregroundStyle(.red)
        } else {
            ProgressView()
                .controlSize(.small)
                .frame(width: 24, height: 24)
        }
    }

    private var headerTitle: String {
        guard let primaryTask else { return "发布任务" }
        if tasks.count > 1 {
            return "\(primaryTask.progressDetail) · 共 \(tasks.count) 个任务"
        }
        return primaryTask.progressDetail
    }

    private var headerDetail: String {
        primaryTask?.input.title ?? ""
    }
}

struct CommunityPostAttachmentsSection: View {
    let attachments: [CommunityPostAttachment]
    let downloadingIDs: Set<UUID>
    let errorMessage: String?
    let onOpen: (CommunityPostAttachment) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("附件")
                    .leafyHeadline()
                Spacer()
                Text("\(attachments.count) 个")
                    .microCaption()
                    .foregroundStyle(AppTheme.tertiaryText)
            }

            ForEach(attachments) { attachment in
                Button {
                    onOpen(attachment)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: attachment.systemImage)
                            .font(.system(size: 21, weight: .semibold))
                            .foregroundStyle(AppTheme.accentEmphasis)
                            .frame(width: 38, height: 38)
                            .background(AppTheme.softFill, in: RoundedRectangle(cornerRadius: 10))

                        VStack(alignment: .leading, spacing: 3) {
                            Text(attachment.displayName)
                                .leafyBody()
                                .foregroundStyle(AppTheme.primaryText)
                                .lineLimit(1)
                            Text(attachment.formattedByteSize)
                                .microCaption()
                                .foregroundStyle(AppTheme.tertiaryText)
                        }

                        Spacer()

                        if downloadingIDs.contains(attachment.id) {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "eye")
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(downloadingIDs.contains(attachment.id))
            }

            if let errorMessage {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.circle")
                    Text(errorMessage)
                        .microCaption()
                    Spacer()
                }
                .foregroundStyle(.red)
            }
        }
        .padding(16)
        .leafyCardStyle()
    }
}

struct CommunityAttachmentPreviewSheet: View {
    @Environment(\.dismiss) private var dismiss

    let url: URL

    @State private var shareItem: CommunityAttachmentShareItem?
    @State private var alertMessage: String?

    var body: some View {
        NavigationStack {
            CommunityQuickLookPreview(url: url)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(url.deletingPathExtension().lastPathComponent)
                .leafyInlineNavigationTitle()
                .toolbar {
                    ToolbarItem(placement: .leafyLeading) {
                        Button("关闭") {
                            dismiss()
                        }
                    }

                    ToolbarItem(placement: .leafyTrailing) {
                        Button(action: share) {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .accessibilityLabel("分享或用其他 App 打开")
                    }
                }
                .sheet(item: $shareItem) { item in
                    ShareSheet(activityItems: [item.url])
                }
                .alert("附件操作失败", isPresented: Binding(
                    get: { alertMessage != nil },
                    set: { if !$0 { alertMessage = nil } }
                )) {
                    Button("知道了", role: .cancel) {}
                } message: {
                    Text(alertMessage ?? "")
                }
        }
    }

    private func share() {
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
            alertMessage = "无法找到已下载的附件，请返回后重新下载。"
            return
        }
        shareItem = CommunityAttachmentShareItem(url: url)
    }
}

struct CommunityQuickLookPreview: UIViewControllerRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator {
        Coordinator(url: url)
    }

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: QLPreviewController, context: Context) {
        context.coordinator.url = url
        controller.reloadData()
    }

    @MainActor
    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        var url: URL

        init(url: URL) {
            self.url = url
        }

        func numberOfPreviewItems(in _: QLPreviewController) -> Int {
            1
        }

        func previewController(_: QLPreviewController, previewItemAt _: Int) -> QLPreviewItem {
            url as NSURL
        }
    }
}

struct CommunityPublishTaskRow: View {
    let task: CommunityPublishTask
    @ObservedObject var coordinator: CommunityPublishCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(task.input.title)
                        .leafyBody()
                        .lineLimit(1)
                    if let errorMessage = task.errorMessage {
                        Text(errorMessage)
                            .microCaption()
                            .foregroundStyle(.red)
                            .lineLimit(2)
                    } else {
                        Text(task.progressDetail)
                            .microCaption()
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                }

                Spacer()

                if task.state == .failed {
                    Button("重试") {
                        coordinator.retry(taskID: task.id)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                if task.state == .cancelling, task.errorMessage != nil {
                    Button("重试取消") { coordinator.cancel(taskID: task.id) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }

                if task.state != .published && task.state != .cancelled && task.state != .cancelling {
                    Button(role: .destructive) {
                        coordinator.cancel(taskID: task.id)
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityLabel("取消发布")
                }
            }

            ForEach(task.media) { media in
                HStack(spacing: 8) {
                    Image(systemName: media.kind == .image ? "photo" : CommunityComposerAttachmentTypes
                        .systemImage(for: media.fileExtension))
                        .foregroundStyle(AppTheme.secondaryText)
                    Text(media.displayName)
                        .microCaption()
                        .lineLimit(1)
                    Spacer()
                    Text(mediaStatus(media))
                        .microCaption()
                        .foregroundStyle(media.errorMessage == nil ? AppTheme.tertiaryText : .red)
                }
            }
        }
        .padding(.top, 2)
    }

    private func mediaStatus(_ media: CommunityPublishMediaItem) -> String {
        if let errorMessage = media.errorMessage {
            return errorMessage
        }
        if media.validated {
            return "已校验"
        }
        if media.fullUploaded && media.thumbnailUploaded {
            return "待校验"
        }
        if media.progress > 0 {
            return "\(Int(media.progress * 100))%"
        }
        return "排队中"
    }
}

struct CommunityPinBadge: View {
    let pin: CommunityPostPin

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "pin.fill")
                .font(.system(size: 9, weight: .bold))
            Text(pin.labelText)
                .microCaption()
                .lineLimit(1)
        }
        .foregroundStyle(AppTheme.warning)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(AppTheme.warning.opacity(0.12), in: Capsule())
        .accessibilityLabel(pin.labelText)
    }
}

enum CommunityComposerMode: String, CaseIterable, Identifiable, Hashable {
    case post
    case poll

    var id: Self { self }

    var title: String {
        switch self {
        case .post: return "帖子"
        case .poll: return "投票"
        }
    }

    var sectionTitle: String {
        switch self {
        case .post: return "发布帖子"
        case .poll: return "发布投票"
        }
    }

    var subtitle: String {
        switch self {
        case .post:
            return "会自动使用当前教务账号建立社区身份。"
        case .poll:
            return "每人只能选择一个选项，提交后可以在截止前改票。"
        }
    }
}
