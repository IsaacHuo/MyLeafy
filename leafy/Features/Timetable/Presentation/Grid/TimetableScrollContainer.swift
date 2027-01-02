import SwiftData
import SwiftSoup
import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct TimetableScrollContainer<Corner: View, Header: View, Axis: View, GridBody: View>: UIViewRepresentable {
    let axisWidth: CGFloat
    let headerHeight: CGFloat
    let totalWeeks: Int
    let weekStride: CGFloat
    let dayColumnWidth: CGFloat
    let rowHeight: CGFloat
    let rowSpacing: CGFloat
    let allowsVerticalScroll: Bool
    let isRefreshEnabled: Bool
    let onRefresh: (@MainActor () async -> Void)?
    @Binding var currentWeek: Int
    @Binding var scrollToWeek: Int?
    @Binding var animatesNextWeekScroll: Bool
    @Binding var isAwayFromCurrentWeek: Bool
    @Binding var verticalOffset: CGFloat
    let containerID: String
    let corner: Corner
    let header: Header
    let axis: Axis
    let gridBody: GridBody
    let returnTransition: TimetableReturnTransition?
    let returnContentReadyID: UUID?
    let onFirstInteractiveLayout: () -> Void
    let onTargetLayoutReady: (Int) -> Void
    let currentWeekProvider: () -> Int

    init(
        axisWidth: CGFloat,
        headerHeight: CGFloat,
        totalWeeks: Int,
        weekStride: CGFloat,
        dayColumnWidth: CGFloat,
        rowHeight: CGFloat,
        rowSpacing: CGFloat,
        allowsVerticalScroll: Bool,
        currentWeek: Binding<Int>,
        scrollToWeek: Binding<Int?>,
        animatesNextWeekScroll: Binding<Bool> = .constant(false),
        isAwayFromCurrentWeek: Binding<Bool>,
        verticalOffset: Binding<CGFloat> = .constant(0),
        containerID: String,
        isRefreshEnabled: Bool = true,
        onRefresh: (@MainActor () async -> Void)? = nil,
        returnTransition: TimetableReturnTransition? = nil,
        returnContentReadyID: UUID? = nil,
        onFirstInteractiveLayout: @escaping () -> Void = {},
        onTargetLayoutReady: @escaping (Int) -> Void = { _ in },
        currentWeekProvider: @escaping () -> Int = { SemesterConfig.currentWeek() },
        @ViewBuilder corner: () -> Corner,
        @ViewBuilder header: () -> Header,
        @ViewBuilder axis: () -> Axis,
        @ViewBuilder body: () -> GridBody
    ) {
        self.axisWidth = axisWidth
        self.headerHeight = headerHeight
        self.totalWeeks = totalWeeks
        self.weekStride = weekStride
        self.dayColumnWidth = dayColumnWidth
        self.rowHeight = rowHeight
        self.rowSpacing = rowSpacing
        self.allowsVerticalScroll = allowsVerticalScroll
        _currentWeek = currentWeek
        _scrollToWeek = scrollToWeek
        _animatesNextWeekScroll = animatesNextWeekScroll
        _isAwayFromCurrentWeek = isAwayFromCurrentWeek
        _verticalOffset = verticalOffset
        self.containerID = containerID
        self.isRefreshEnabled = isRefreshEnabled
        self.onRefresh = onRefresh
        self.corner = corner()
        self.header = header()
        self.axis = axis()
        self.gridBody = body()
        self.returnTransition = returnTransition
        self.returnContentReadyID = returnContentReadyID
        self.onFirstInteractiveLayout = onFirstInteractiveLayout
        self.onTargetLayoutReady = onTargetLayoutReady
        self.currentWeekProvider = currentWeekProvider
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> UIView {
        context.coordinator.makeContainer()
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.syncStateFromParent()
        context.coordinator.updateContent()
        context.coordinator.scheduleLayoutUpdate()
        context.coordinator.animateReturnIfReady()
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.isDismantled = true
        coordinator.cancelRefresh()
        coordinator.cancelReturnAnimation()
        coordinator.parent.returnTransition?.prepare = nil
        coordinator.parent.returnTransition?.cancelPresentation = nil
        coordinator.bodyScrollView.delegate = nil
        coordinator.deferredScrollRetryScheduled = false
        coordinator.layoutUpdateScheduled = false
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var parent: TimetableScrollContainer
        var isDismantled = false
        let cornerHost: UIHostingController<Corner>
        let headerHost: UIHostingController<Header>
        let axisHost: UIHostingController<Axis>
        let bodyHost: UIHostingController<GridBody>

        let rootView: TimetableScrollRootView
        let cornerContainer = UIView()
        let headerScrollView = UIScrollView()
        let axisScrollView = UIScrollView()
        let bodyScrollView = UIScrollView()
        private var refreshTask: Task<Void, Never>?
        private var refreshID: UUID?
        private var needsRefreshReset = false
        private var isResettingRefreshOffset = false

        private var cornerWidthConstraint: NSLayoutConstraint?
        private var cornerHeightConstraint: NSLayoutConstraint?
        private var headerHeightConstraint: NSLayoutConstraint?
        private var axisWidthConstraint: NSLayoutConstraint?
        private var lastReportedAwayFromCurrentWeek = false
        private var isAnimatingToTarget = false
        var deferredScrollRetryScheduled = false
        var layoutUpdateScheduled = false
        private var hasAppliedInitialScrollRequest = false
        private var hasReportedInteractiveLayout = false
        private var lastLayoutSignature: LayoutSignature?
        private var pendingLayoutRealignmentWeek: Int?
        private var pendingLayoutRealignmentPasses = 0
        private var dragStartWeek = 1
        private var returnSnapshots: [(container: UIView, snapshot: UIView)] = []
        private var returnAnimator: UIViewPropertyAnimator?
        private var returnDirection = 0
        private var returnRequestID: UUID?

        init(_ parent: TimetableScrollContainer) {
            self.parent = parent
            rootView = TimetableScrollRootView()
            cornerHost = UIHostingController(rootView: parent.corner)
            headerHost = UIHostingController(rootView: parent.header)
            axisHost = UIHostingController(rootView: parent.axis)
            bodyHost = UIHostingController(rootView: parent.gridBody)
            super.init()
            parent.returnTransition?.prepare = { [weak self] direction in
                self?.prepareReturnAnimation(direction: direction) ?? false
            }
            parent.returnTransition?.cancelPresentation = { [weak self] in self?.cancelReturnAnimation() }
            rootView.onBoundsChange = { [weak self] in
                guard let self, !self.isDismantled else { return }
                self.cancelReturnAnimation()
                self.scheduleLayoutUpdate()
            }
        }

        @inline(never)
        deinit {
            bodyScrollView.delegate = nil
        }

        func syncStateFromParent() {
            configureRefreshControl()
            if lastReportedAwayFromCurrentWeek != parent.isAwayFromCurrentWeek {
                lastReportedAwayFromCurrentWeek = parent.isAwayFromCurrentWeek
            }
        }

        private func configureRefreshControl() {
            if parent.onRefresh != nil {
                if bodyScrollView.refreshControl == nil {
                    let control = UIRefreshControl()
                    control.addTarget(self, action: #selector(refreshRequested), for: .valueChanged)
                    bodyScrollView.refreshControl = control
                }
                // Keep the active control alive until its async action has finished.
                bodyScrollView.refreshControl?.isEnabled = parent.isRefreshEnabled || refreshTask != nil
            } else {
                cancelRefresh()
                bodyScrollView.refreshControl = nil
            }
            bodyScrollView.bounces = parent.onRefresh != nil
            bodyScrollView.alwaysBounceVertical = parent.allowsVerticalScroll || parent.onRefresh != nil
        }

        @objc func refreshRequested() {
            guard !isDismantled, refreshTask == nil else { return }
            guard !isResettingRefreshOffset else {
                finishRefresh()
                return
            }
            guard parent.isRefreshEnabled, let onRefresh = parent.onRefresh else {
                finishRefresh()
                return
            }
            let id = UUID()
            refreshID = id
            refreshTask = Task { @MainActor [weak self] in
                defer {
                    if self?.refreshID == id {
                        self?.finishRefresh()
                    }
                }
                guard !Task.isCancelled else { return }
                await onRefresh()
            }
        }

        func cancelRefresh() {
            guard refreshTask != nil || bodyScrollView.refreshControl?.isRefreshing == true else { return }
            refreshTask?.cancel()
            finishRefresh()
        }

        private func finishRefresh() {
            refreshID = nil
            refreshTask = nil
            bodyScrollView.refreshControl?.endRefreshing()
            guard !isDismantled else { return }
            needsRefreshReset = true
            resetRefreshOffsetIfPossible()
        }

        private func resetRefreshOffsetIfPossible() {
            guard needsRefreshReset, !isDismantled,
                  !bodyScrollView.isTracking, !bodyScrollView.isDragging,
                  !isResettingRefreshOffset else { return }
            needsRefreshReset = false
            isResettingRefreshOffset = true
            let changes = {
                self.bodyScrollView.setContentOffset(
                    CGPoint(x: self.bodyScrollView.contentOffset.x, y: 0), animated: false
                )
                self.syncFromBody()
            }
            UIView.animate(
                withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.25,
                delay: 0,
                options: [.beginFromCurrentState, .allowUserInteraction],
                animations: changes
            ) { [weak self] _ in
                guard let self, !self.isDismantled else { return }
                self.isResettingRefreshOffset = false
                // UIKit may finish removing its refresh inset after our layout pass.
                // Reconcile the actual offset without taking over a new gesture.
                if !self.bodyScrollView.isTracking && !self.bodyScrollView.isDragging {
                    self.clampBodyOffsetIfNeeded()
                    self.syncFromBody()
                }
                self.resetRefreshOffsetIfPossible()
            }
        }

        private var allowsRefreshOverscroll: Bool {
            parent.onRefresh != nil && (
                refreshTask != nil || bodyScrollView.refreshControl?.isRefreshing == true
                    || bodyScrollView.isTracking || bodyScrollView.isDragging
                    || bodyScrollView.isDecelerating || isResettingRefreshOffset
            )
        }

        func makeContainer() -> UIView {
            rootView.backgroundColor = .clear

            [cornerContainer, headerScrollView, axisScrollView, bodyScrollView].forEach {
                $0.translatesAutoresizingMaskIntoConstraints = false
                $0.backgroundColor = .clear
            }

            headerScrollView.showsHorizontalScrollIndicator = false
            headerScrollView.showsVerticalScrollIndicator = false
            headerScrollView.isScrollEnabled = false
            headerScrollView.contentInsetAdjustmentBehavior = .never

            axisScrollView.showsHorizontalScrollIndicator = false
            axisScrollView.showsVerticalScrollIndicator = false
            axisScrollView.isScrollEnabled = false
            axisScrollView.contentInsetAdjustmentBehavior = .never

            bodyScrollView.showsHorizontalScrollIndicator = false
            bodyScrollView.showsVerticalScrollIndicator = false
            bodyScrollView.alwaysBounceHorizontal = false
            bodyScrollView.alwaysBounceVertical = false
            bodyScrollView.bounces = false
            bodyScrollView.decelerationRate = .fast
            bodyScrollView.isDirectionalLockEnabled = true
            bodyScrollView.contentInsetAdjustmentBehavior = .never
            bodyScrollView.delegate = self
            configureRefreshControl()

            rootView.addSubview(cornerContainer)
            rootView.addSubview(headerScrollView)
            rootView.addSubview(axisScrollView)
            rootView.addSubview(bodyScrollView)

            cornerWidthConstraint = cornerContainer.widthAnchor.constraint(equalToConstant: parent.axisWidth)
            cornerHeightConstraint = cornerContainer.heightAnchor.constraint(equalToConstant: parent.headerHeight)
            headerHeightConstraint = headerScrollView.heightAnchor.constraint(equalToConstant: parent.headerHeight)
            axisWidthConstraint = axisScrollView.widthAnchor.constraint(equalToConstant: parent.axisWidth)

            NSLayoutConstraint.activate([
                cornerContainer.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
                cornerContainer.topAnchor.constraint(equalTo: rootView.topAnchor),
                cornerWidthConstraint!,
                cornerHeightConstraint!,

                headerScrollView.leadingAnchor.constraint(
                    equalTo: cornerContainer.trailingAnchor,
                    constant: AppSpacing.micro
                ),
                headerScrollView.topAnchor.constraint(equalTo: rootView.topAnchor),
                headerScrollView.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
                headerHeightConstraint!,

                axisScrollView.leadingAnchor.constraint(equalTo: rootView.leadingAnchor),
                axisScrollView.topAnchor.constraint(equalTo: cornerContainer.bottomAnchor, constant: AppSpacing.micro),
                axisScrollView.bottomAnchor.constraint(equalTo: rootView.bottomAnchor),
                axisWidthConstraint!,

                bodyScrollView.leadingAnchor.constraint(
                    equalTo: axisScrollView.trailingAnchor,
                    constant: AppSpacing.micro
                ),
                bodyScrollView.topAnchor.constraint(equalTo: headerScrollView.bottomAnchor, constant: AppSpacing.micro),
                bodyScrollView.trailingAnchor.constraint(equalTo: rootView.trailingAnchor),
                bodyScrollView.bottomAnchor.constraint(equalTo: rootView.bottomAnchor)
            ])

            embed(host: cornerHost, in: cornerContainer)
            embed(host: headerHost, in: headerScrollView, pinToContentGuide: true)
            embed(host: axisHost, in: axisScrollView, pinToContentGuide: true)
            embed(host: bodyHost, in: bodyScrollView, pinToContentGuide: true)

            headerHost.view.heightAnchor.constraint(equalTo: headerScrollView.frameLayoutGuide.heightAnchor)
                .isActive = true
            axisHost.view.widthAnchor.constraint(equalTo: axisScrollView.frameLayoutGuide.widthAnchor).isActive = true

            rootView.bringSubviewToFront(bodyScrollView)
            rootView.bringSubviewToFront(headerScrollView)
            rootView.bringSubviewToFront(axisScrollView)
            rootView.bringSubviewToFront(cornerContainer)
            for item in returnSnapshots { rootView.bringSubviewToFront(item.container) }

            return rootView
        }

        func updateContent() {
            cornerHost.rootView = parent.corner
            headerHost.rootView = parent.header
            axisHost.rootView = parent.axis
            bodyHost.rootView = parent.gridBody
            let hosts: [UIViewController] = [cornerHost, headerHost, axisHost, bodyHost]
            hosts.forEach { host in
                host.view.invalidateIntrinsicContentSize()
                host.view.setNeedsLayout()
            }
        }

        private func prepareReturnAnimation(direction: Int) -> Bool {
            guard !isDismantled, rootView.window != nil, hasStableContainerBounds,
                  let requestID = parent.returnTransition?.requestID else { return false }
            rootView.layoutIfNeeded()
            var snapshots: [(UIView, UIView)] = []
            for view in [headerScrollView, bodyScrollView] {
                guard let snapshot = view.snapshotView(afterScreenUpdates: false) else { return false }
                let overlay = UIView(frame: view.convert(view.bounds, to: rootView))
                overlay.clipsToBounds = true
                overlay.isUserInteractionEnabled = false
                overlay.accessibilityElementsHidden = true
                snapshot.frame = overlay.bounds
                overlay.addSubview(snapshot)
                snapshots.append((overlay, snapshot))
            }
            returnRequestID = requestID
            returnDirection = direction
            returnSnapshots = snapshots
            for item in returnSnapshots { rootView.addSubview(item.container) }
            return true
        }

        func animateReturnIfReady() {
            guard returnAnimator == nil, let requestID = returnRequestID,
                  parent.returnContentReadyID == requestID else { return }
            // This parent update already contains the target window's value payloads.
            rootView.layoutIfNeeded()
            headerHost.view.layoutIfNeeded()
            bodyHost.view.layoutIfNeeded()
            let width = bodyScrollView.bounds.width
            let entering = CGAffineTransform(translationX: CGFloat(returnDirection) * width, y: 0)
            headerHost.view.transform = entering
            bodyHost.view.transform = entering
            let animator = UIViewPropertyAnimator(duration: TimetableReturnTransition.duration, curve: .easeOut) {
                self.headerHost.view.transform = .identity
                self.bodyHost.view.transform = .identity
                for item in self.returnSnapshots {
                    item.snapshot.transform = CGAffineTransform(
                        translationX: -CGFloat(self.returnDirection) * width,
                        y: 0
                    )
                }
            }
            returnAnimator = animator
            animator.addCompletion { [weak self] _ in self?.cancelReturnAnimation() }
            animator.startAnimation()
        }

        func cancelReturnAnimation() {
            guard returnRequestID != nil else { return }
            returnRequestID = nil
            let animator = returnAnimator
            returnAnimator = nil
            animator?.stopAnimation(true)
            headerHost.view.transform = .identity
            bodyHost.view.transform = .identity
            for item in returnSnapshots { item.container.removeFromSuperview() }
            returnSnapshots = []
            parent.returnTransition?.finish()
        }

        func scheduleLayoutUpdate() {
            guard !isDismantled else { return }
            guard !layoutUpdateScheduled else { return }
            layoutUpdateScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                guard !self.isDismantled else { return }
                self.layoutUpdateScheduled = false
                self.updateLayout()
            }
        }

        func updateLayout() {
            let signature = LayoutSignature(parent: parent)
            let previousSignature = lastLayoutSignature
            let didChangeLayout = signature != lastLayoutSignature
            lastLayoutSignature = signature

            cornerWidthConstraint?.constant = parent.axisWidth
            cornerHeightConstraint?.constant = parent.headerHeight
            headerHeightConstraint?.constant = parent.headerHeight
            axisWidthConstraint?.constant = parent.axisWidth
            configureRefreshControl()
            bodyScrollView.isScrollEnabled = true

            guard hasStableContainerBounds else {
                rootView.setNeedsLayout()
                scheduleDeferredScrollRetry()
                return
            }

            UIView.performWithoutAnimation {
                rootView.layoutIfNeeded()
            }
            rootView.bringSubviewToFront(bodyScrollView)
            rootView.bringSubviewToFront(headerScrollView)
            rootView.bringSubviewToFront(axisScrollView)
            rootView.bringSubviewToFront(cornerContainer)
            for item in returnSnapshots { rootView.bringSubviewToFront(item.container) }

            if rootView.accessibilityIdentifier != parent.containerID {
                rootView.accessibilityIdentifier = parent.containerID
                hasAppliedInitialScrollRequest = false
                hasReportedInteractiveLayout = false
                pendingLayoutRealignmentWeek = nil
                pendingLayoutRealignmentPasses = 0
                headerScrollView.setContentOffset(.zero, animated: false)
                axisScrollView.setContentOffset(.zero, animated: false)
                bodyScrollView.setContentOffset(.zero, animated: false)
            } else if didChangeLayout {
                // A deceleration or UIKit scroll animation still targets the old geometry.
                isAnimatingToTarget = false
                let previousPitch = previousSignature.map { $0.rowHeight + $0.rowSpacing }
                    ?? (parent.rowHeight + parent.rowSpacing)
                let y = TimetableScrollGeometry.rebasedVerticalOffset(
                    bodyScrollView.contentOffset.y,
                    previousPitch: previousPitch,
                    newPitch: parent.rowHeight + parent.rowSpacing
                )
                bodyScrollView.setContentOffset(
                    CGPoint(x: bodyScrollView.contentOffset.x, y: bodyYOffset(y)), animated: false
                )
                queueLayoutRealignment()
                scheduleDeferredScrollRetry()
            }

            clampBodyOffsetIfNeeded()

            guard canApplyScrollRequest else {
                syncFromBody()
                scheduleDeferredScrollRetry()
                return
            }

            reportFirstInteractiveLayoutIfNeeded()

            if let targetWeek = parent.scrollToWeek {
                pendingLayoutRealignmentWeek = nil
                pendingLayoutRealignmentPasses = 0
                let targetOffset = CGPoint(
                    x: xOffset(for: targetWeek),
                    y: clampedYOffset(parent.verticalOffset)
                )
                let visibleWeek = week(for: bodyScrollView.contentOffset.x)
                let shouldAnimateScroll = !UIAccessibility.isReduceMotionEnabled && hasAppliedInitialScrollRequest
                    && (parent.animatesNextWeekScroll || abs(targetWeek - visibleWeek) <= 1)

                if bodyScrollView.contentOffset == targetOffset {
                    isAnimatingToTarget = false
                } else {
                    isAnimatingToTarget = shouldAnimateScroll
                    bodyScrollView.setContentOffset(targetOffset, animated: shouldAnimateScroll)
                }
                hasAppliedInitialScrollRequest = true
                syncFromBody()
                reportTargetLayoutReady(page: targetWeek)

                DispatchQueue.main.async { [weak self] in
                    guard let self = self, !self.isDismantled else { return }
                    self.parent.currentWeek = targetWeek
                    self.parent.scrollToWeek = nil
                    self.parent.animatesNextWeekScroll = false
                }
            } else {
                applyPendingLayoutRealignmentIfNeeded()
                syncFromBody()
                reportTargetLayoutReady(page: parent.currentWeek)
            }
            updateAwayFromCurrentWeek()
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard !isDismantled else { return }
            guard scrollView === bodyScrollView else { return }
            if !parent.allowsVerticalScroll && scrollView.contentOffset.y > 0 {
                scrollView.contentOffset.y = 0
            } else if parent.onRefresh == nil && !parent.allowsVerticalScroll && scrollView.contentOffset.y < 0 {
                scrollView.contentOffset.y = 0
            }
            syncFromBody()
        }

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            guard !isDismantled else { return }
            guard scrollView === bodyScrollView else { return }
            cancelReturnAnimation()
            isAnimatingToTarget = false
            dragStartWeek = week(for: scrollView.contentOffset.x)
        }

        func scrollViewWillEndDragging(
            _ scrollView: UIScrollView,
            withVelocity velocity: CGPoint,
            targetContentOffset: UnsafeMutablePointer<CGPoint>
        ) {
            guard !isDismantled else { return }
            guard scrollView === bodyScrollView else { return }
            guard parent.weekStride > 0 else { return }

            let targetWeek: Int
            if abs(velocity.x) > 0.18 {
                targetWeek = clampedWeek(dragStartWeek + (velocity.x > 0 ? 1 : -1))
            } else {
                targetWeek = week(for: targetContentOffset.pointee.x)
            }

            targetContentOffset.pointee = CGPoint(
                x: xOffset(for: targetWeek),
                y: bodyYOffset(targetContentOffset.pointee.y)
            )
        }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            guard !isDismantled else { return }
            guard scrollView === bodyScrollView else { return }
            resetRefreshOffsetIfPossible()
            if !decelerate {
                clampBodyOffsetIfNeeded()
                syncFromBody()
                updateCurrentWeek()
                updateAwayFromCurrentWeek()
            }
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
            guard !isDismantled else { return }
            guard scrollView === bodyScrollView else { return }
            resetRefreshOffsetIfPossible()
            clampBodyOffsetIfNeeded()
            syncFromBody()
            updateCurrentWeek()
            updateAwayFromCurrentWeek()
        }

        func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
            guard !isDismantled else { return }
            guard scrollView === bodyScrollView else { return }
            isAnimatingToTarget = false
            updateCurrentWeek()
            updateAwayFromCurrentWeek()
        }

        private func updateCurrentWeek() {
            guard !isDismantled else { return }
            let visibleWeek = week(for: bodyScrollView.contentOffset.x)
            if visibleWeek != parent.currentWeek {
                DispatchQueue.main.async { [weak self] in
                    guard let self = self, !self.isDismantled else { return }
                    self.parent.currentWeek = visibleWeek
                }
            }
        }

        private func syncFromBody() {
            headerScrollView.setContentOffset(
                CGPoint(x: bodyScrollView.contentOffset.x, y: 0),
                animated: false
            )
            axisScrollView.setContentOffset(
                CGPoint(x: 0, y: clampedAxisYOffset(bodyScrollView.contentOffset.y)),
                animated: false
            )
            let resolvedVerticalOffset = clampedYOffset(bodyScrollView.contentOffset.y)
            if abs(resolvedVerticalOffset - parent.verticalOffset) > 0.5 {
                DispatchQueue.main.async { [weak self] in
                    guard let self, !self.isDismantled else { return }
                    self.parent.verticalOffset = self.clampedYOffset(self.bodyScrollView.contentOffset.y)
                }
            }
        }

        private func reportTargetLayoutReady(page: Int) {
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.isDismantled else { return }
                self.parent.onTargetLayoutReady(self.clampedWeek(page))
            }
        }

        private func queueLayoutRealignment() {
            pendingLayoutRealignmentWeek = clampedWeek(parent.currentWeek)
            pendingLayoutRealignmentPasses = 4
        }

        private func applyPendingLayoutRealignmentIfNeeded() {
            guard let week = pendingLayoutRealignmentWeek else { return }
            preserveWeekAfterLayoutChange(week)
            pendingLayoutRealignmentPasses -= 1
            if pendingLayoutRealignmentPasses > 0 {
                scheduleDeferredScrollRetry()
            } else {
                pendingLayoutRealignmentWeek = nil
            }
        }

        private func preserveWeekAfterLayoutChange(_ week: Int) {
            UIView.performWithoutAnimation {
                rootView.layoutIfNeeded()
                headerScrollView.layoutIfNeeded()
                axisScrollView.layoutIfNeeded()
                bodyScrollView.layoutIfNeeded()
            }
            let targetOffset = CGPoint(
                x: xOffset(for: week),
                y: bodyYOffset(bodyScrollView.contentOffset.y)
            )
            if bodyScrollView.contentOffset != targetOffset {
                bodyScrollView.setContentOffset(targetOffset, animated: false)
            }
            syncFromBody()
        }

        private var canApplyScrollRequest: Bool {
            bodyScrollView.bounds.width > 0
                && bodyScrollView.bounds.height > 0
                && bodyScrollView.contentSize.width > 0
                && bodyScrollView.contentSize.height > 0
        }

        private var hasStableContainerBounds: Bool {
            rootView.bounds.width > 0
                && rootView.bounds.height > parent.headerHeight + AppSpacing.micro
        }

        private func scheduleDeferredScrollRetry() {
            guard !isDismantled else { return }
            guard rootView.window != nil else { return } // Stop polling if view is offscreen
            guard !deferredScrollRetryScheduled else { return }
            deferredScrollRetryScheduled = true
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(16)) { [weak self] in
                guard let self else { return }
                guard !self.isDismantled else { return }
                // Also double check window before continuing the loop
                guard self.rootView.window != nil else {
                    self.deferredScrollRetryScheduled = false
                    return
                }
                self.deferredScrollRetryScheduled = false
                self.rootView.setNeedsLayout()
                self.scheduleLayoutUpdate()
            }
        }

        private func reportFirstInteractiveLayoutIfNeeded() {
            guard !isDismantled else { return }
            guard !hasReportedInteractiveLayout else { return }
            hasReportedInteractiveLayout = true
            DispatchQueue.main.async { [weak self] in
                guard let self = self, !self.isDismantled else { return }
                self.parent.onFirstInteractiveLayout()
            }
        }

        private func clampBodyOffsetIfNeeded() {
            let maxX = max(bodyScrollView.contentSize.width - bodyScrollView.bounds.width, 0)
            let clampedOffset = CGPoint(
                x: min(max(bodyScrollView.contentOffset.x, 0), maxX),
                y: bodyYOffset(bodyScrollView.contentOffset.y)
            )
            if bodyScrollView.contentOffset != clampedOffset {
                bodyScrollView.setContentOffset(clampedOffset, animated: false)
            }
        }

        private func bodyYOffset(_ proposedY: CGFloat) -> CGFloat {
            if allowsRefreshOverscroll && proposedY < 0 {
                return proposedY
            }
            return clampedYOffset(proposedY)
        }

        private func clampedYOffset(_ proposedY: CGFloat) -> CGFloat {
            guard parent.allowsVerticalScroll else { return 0 }
            let maxY = max(bodyScrollView.contentSize.height - bodyScrollView.bounds.height, 0)
            return min(max(proposedY, 0), maxY)
        }

        private func clampedAxisYOffset(_ proposedY: CGFloat) -> CGFloat {
            if allowsRefreshOverscroll && proposedY < 0 {
                return proposedY
            }
            guard parent.allowsVerticalScroll else { return 0 }
            let maxY = max(axisScrollView.contentSize.height - axisScrollView.bounds.height, 0)
            return min(max(proposedY, 0), maxY)
        }

        private func xOffset(for week: Int) -> CGFloat {
            let index = CGFloat(max(min(week, parent.totalWeeks), 1) - 1)
            let maxX = max(bodyScrollView.contentSize.width - bodyScrollView.bounds.width, 0)
            return min(index * parent.weekStride, maxX)
        }

        private func clampedWeek(_ week: Int) -> Int {
            min(max(week, 1), parent.totalWeeks)
        }

        private func updateAwayFromCurrentWeek() {
            guard !isAnimatingToTarget else { return }
            let visibleWeek = week(for: bodyScrollView.contentOffset.x)
            reportAwayFromCurrentWeek(visibleWeek != parent.currentWeekProvider())
        }

        private func reportAwayFromCurrentWeek(_ isAway: Bool) {
            guard !isDismantled else { return }
            guard isAway != lastReportedAwayFromCurrentWeek else { return }
            lastReportedAwayFromCurrentWeek = isAway
            DispatchQueue.main.async { [weak self] in
                guard let self = self, !self.isDismantled else { return }
                self.parent.isAwayFromCurrentWeek = isAway
            }
        }

        private func week(for offsetX: CGFloat) -> Int {
            guard parent.weekStride > 0 else { return 1 }
            let centerX = offsetX + bodyScrollView.bounds.width * 0.5
            let rawIndex = Int(centerX / parent.weekStride)
            return min(max(rawIndex + 1, 1), parent.totalWeeks)
        }

        private func embed(host: UIHostingController<some View>, in container: UIView,
                           pinToContentGuide: Bool = false) {
            host.view.translatesAutoresizingMaskIntoConstraints = false
            host.view.backgroundColor = .clear
            container.addSubview(host.view)

            if let scrollView = container as? UIScrollView, pinToContentGuide {
                NSLayoutConstraint.activate([
                    host.view.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
                    host.view.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
                    host.view.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
                    host.view.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor)
                ])
            } else {
                NSLayoutConstraint.activate([
                    host.view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                    host.view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                    host.view.topAnchor.constraint(equalTo: container.topAnchor),
                    host.view.bottomAnchor.constraint(equalTo: container.bottomAnchor)
                ])
            }
        }

        private struct LayoutSignature: Equatable {
            let totalWeeks: Int
            let axisWidth: CGFloat
            let headerHeight: CGFloat
            let weekStride: CGFloat
            let dayColumnWidth: CGFloat
            let rowHeight: CGFloat
            let rowSpacing: CGFloat
            let allowsVerticalScroll: Bool

            init(parent: TimetableScrollContainer) {
                totalWeeks = parent.totalWeeks
                axisWidth = parent.axisWidth
                headerHeight = parent.headerHeight
                weekStride = parent.weekStride
                dayColumnWidth = parent.dayColumnWidth
                rowHeight = parent.rowHeight
                rowSpacing = parent.rowSpacing
                allowsVerticalScroll = parent.allowsVerticalScroll
            }
        }
    }
}

nonisolated enum TimetableScrollGeometry {
    static func shouldRebaseViewport(from previous: CGSize, to next: CGSize) -> Bool {
        guard previous.width > 0, previous.height > 0, next.width.isFinite, next.height.isFinite,
              next.width > 0, next.height > 0 else { return false }
        return abs(previous.width - next.width) > 0.5 || abs(previous.height - next.height) > 0.5
    }

    static func rebasedVerticalOffset(_ offset: CGFloat, previousPitch: CGFloat, newPitch: CGFloat) -> CGFloat {
        guard offset.isFinite, previousPitch.isFinite, newPitch.isFinite,
              previousPitch > 0, newPitch > 0 else { return 0 }
        return max(offset, 0) / previousPitch * newPitch
    }
}

final class TimetableScrollRootView: UIView {
    var onBoundsChange: (() -> Void)?
    private var lastBoundsSize: CGSize = .zero

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != lastBoundsSize else { return }
        lastBoundsSize = bounds.size
        onBoundsChange?()
    }
}
