import FooTubeCore
import UIKit

/// Brings the tab bar back if tvOS left it away: without it Settings and the other tabs can't be
/// reached. Seen on an Apple TV, never in the Simulator, and the cause is unknown, so this checks
/// for each way the bar can be away and keeps what it found for Settings (`LastTabBarRecovery`).
@MainActor
final class TabBarRestorer {
    private weak var controller: UITabBarController?
    /// What came before a recovery, as a hint at the cause.
    var playerClosed: Date?
    var becameActive: Date?

    /// Does nothing if the bar is in place, or while something is presented over the tabs.
    /// - Parameter evenOffScreen: Also bring it back from outside the screen. Only for screens where the
    ///   bar never moves away with the content.
    func restoreIfNeeded(evenOffScreen: Bool) {
        guard let controller = tabBarController(), controller.presentedViewController == nil,
              controller.view.window?.rootViewController?.presentedViewController == nil else { return }
        let bar = controller.tabBar
        var problems: [TabBarRecovery.Problem] = []
        if controller.isTabBarHidden {
            problems.append(.hidden)
            controller.setTabBarHidden(false, animated: false)
        }
        // The bar itself and the views it sits in.
        for view in sequence(first: bar as UIView, next: \.superview).prefix(while: { $0 !== controller.view }) where view.isHidden || view.alpha < 1 {
            problems.append(view.isHidden ? .viewHidden : .transparent(percent: Int(view.alpha * 100)))
            view.isHidden = false
            view.alpha = 1
        }
        if evenOffScreen, !controller.view.bounds.contains(CGPoint(x: controller.view.bounds.midX, y: bar.convert(bar.bounds, to: controller.view).midY)) {
            problems.append(.offScreen(y: Int(bar.convert(bar.bounds, to: controller.view).minY)))
            bar.transform = .identity
            bar.frame.origin.y = 0
            controller.view.setNeedsLayout()
            controller.view.layoutIfNeeded()
        }
        if !problems.isEmpty {
            LastTabBarRecovery().record(TabBarRecovery(date: .now, problems: problems, playerClosed: playerClosed, becameActive: becameActive))
        }
    }

    /// Gives the tab bar the focus if nothing has it.
    func focusIfNothingIs() {
        guard let bar = tabBarController()?.tabBar, UIFocusSystem.focusSystem(for: bar)?.focusedItem == nil else { return }
        bar.setNeedsFocusUpdate()
        bar.updateFocusIfNeeded()
    }

    private func tabBarController() -> UITabBarController? {
        if let controller, controller.view.window != nil {
            return controller
        }
        controller = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .compactMap(\.rootViewController)
            .lazy.compactMap(Self.tabBarController).first
        return controller
    }

    private static func tabBarController(in root: UIViewController) -> UITabBarController? {
        root as? UITabBarController ?? root.children.lazy.compactMap(tabBarController).first
    }
}
