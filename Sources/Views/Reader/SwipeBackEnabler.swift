import SwiftUI
import UIKit

/// 沉浸阅读把导航栏收起来以后，系统就不让从左边缘侧滑返回了：那个手势只认导航栏上的返回键。
/// 这里把它的代理换成自己的：导航栈里不止一页就放行，读者不用先点一下把工具栏叫回来才能回去。
struct SwipeBackEnabler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Probe { Probe() }

    func updateUIViewController(_ controller: Probe, context: Context) {}

    final class Probe: UIViewController {
        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            guard let navigation = navigationController else { return }
            PopGate.shared.navigation = navigation
            navigation.interactivePopGestureRecognizer?.delegate = PopGate.shared
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            // 上面盖过另一个阅读页（别的 app 送来的文件，见 `HomeView`）又关掉以后，`PopGate` 记着的还是那个已经不在的栈。
            // 回到这一页时把它指回来，收着导航栏时的边缘侧滑才还认这个栈
            if let navigation = navigationController { PopGate.shared.navigation = navigation }
        }
    }
}

final class PopGate: NSObject, UIGestureRecognizerDelegate {
    static let shared = PopGate()
    weak var navigation: UINavigationController?

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        // 正在翻页时不再触发；栈里只有一页时没得返回
        navigation.map { $0.viewControllers.count > 1 && $0.transitionCoordinator == nil } ?? false
    }
}
