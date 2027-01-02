import SwiftUI

nonisolated enum NoteSavePolicy {
    static func shouldWrite(original: String, draft: String, leaving: Bool) -> Bool {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return text != original && (!text.isEmpty || leaving)
    }
}

// Only intercept attempts while changes are pending. Keep SwiftUI's sheet delegate
// for clean interactive transitions and all other presentation callbacks.
struct NoteDismissGuard: UIViewControllerRepresentable {
    let protected: Bool
    let attempt: () -> Void
    final class Controller: UIViewController, UIAdaptivePresentationControllerDelegate {
        var guardChanges = false
        var attempt: (() -> Void)?
        weak var original: UIAdaptivePresentationControllerDelegate?
        weak var sheet: UIPresentationController?
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            update()
        }
        func update() {
            var node: UIViewController? = self
            while let parent = node?.parent { node = parent }
            guard let presentation = node?.presentationController else { return }
            if guardChanges {
                if presentation.delegate !== self {
                    original = presentation.delegate
                    sheet = presentation
                    presentation.delegate = self
                }
            } else { restore() }
        }
        func restore() {
            if let sheet, sheet.delegate === self { sheet.delegate = original }
        }
        func presentationControllerShouldDismiss(_ presentationController: UIPresentationController) -> Bool { false }
        func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController) {
            attempt?()
        }

        override func forwardingTarget(for aSelector: Selector!) -> Any? {
            original ?? super.forwardingTarget(for: aSelector)
        }

        override func responds(to aSelector: Selector!) -> Bool {
            super.responds(to: aSelector) || original?.responds(to: aSelector) == true
        }
    }

    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.attempt = attempt
        controller.guardChanges = protected
        controller.update()
    }
    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) { controller.restore() }
}

struct CourseZoomDestination: ViewModifier {
    let source: String?
    let namespace: Namespace.ID
    @Environment(\.accessibilityReduceMotion) private var reduced
    func body(content: Content) -> some View {
        if #available(iOS 18,*), let source,!reduced {
            content.navigationTransition(.zoom(sourceID: source, in: namespace))
        } else { content }
    }
}
