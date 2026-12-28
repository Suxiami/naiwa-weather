import Combine
import SwiftUI
import UIKit

final class ScrollActivity: ObservableObject {
    @Published private(set) var isScrolling = false
    private var main = false
    private var linked = false
    private var aux = false

    func setMain(_ value: Bool) { main = value; update() }
    func setLinked(_ value: Bool) { linked = value; update() }
    func setAux(_ value: Bool) { aux = value; update() }

    private func update() {
        let value = main || linked || aux
        if value != isScrolling { isScrolling = value }
    }
}

struct LinkedScrollView<Content: View>: UIViewRepresentable {
    let contentSize: CGSize

    let contentVersion: String
    let requests: PassthroughSubject<ScrollOffsetRequest, Never>
    let onScroll: (CGFloat, CGFloat) -> Void
    let onGrab: () -> Void
    let onDecelerate: () -> Void
    let onIdle: () -> Void
    let content: () -> Content

    init(contentSize: CGSize,
         contentVersion: String,
         requests: PassthroughSubject<ScrollOffsetRequest, Never>,
         onScroll: @escaping (CGFloat, CGFloat) -> Void,
         onGrab: @escaping () -> Void,
         onDecelerate: @escaping () -> Void,
         onIdle: @escaping () -> Void,
         @ViewBuilder content: @escaping () -> Content) {
        self.contentSize = contentSize
        self.contentVersion = contentVersion
        self.requests = requests
        self.onScroll = onScroll
        self.onGrab = onGrab
        self.onDecelerate = onDecelerate
        self.onIdle = onIdle
        self.content = content
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = true
        scrollView.isDirectionalLockEnabled = true
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.backgroundColor = .clear
        scrollView.delegate = context.coordinator

        let hosting = UIHostingController(rootView: content())
        hosting.view.backgroundColor = .clear
        hosting.safeAreaRegions = []
        hosting.view.frame = CGRect(origin: .zero, size: contentSize)
        scrollView.addSubview(hosting.view)
        scrollView.contentSize = contentSize

        context.coordinator.hosting = hosting
        context.coordinator.version = contentVersion
        context.coordinator.subscribe(scrollView: scrollView)
        return scrollView
    }

    func updateUIView(_ scrollView: UIScrollView, context: Context) {
        context.coordinator.parent = self
        guard context.coordinator.version != contentVersion,
              let hosting = context.coordinator.hosting else { return }
        context.coordinator.version = contentVersion
        hosting.rootView = content()
        hosting.view.frame = CGRect(origin: .zero, size: contentSize)
        scrollView.contentSize = contentSize
    }

    static func dismantleUIView(_ scrollView: UIScrollView, coordinator: Coordinator) {
        coordinator.cancellable?.cancel()
        scrollView.delegate = nil
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var parent: LinkedScrollView<Content>
        var hosting: UIHostingController<Content>?
        var version: String?
        var cancellable: AnyCancellable?
        private weak var scrollView: UIScrollView?

        init(parent: LinkedScrollView<Content>) {
            self.parent = parent
        }

        func subscribe(scrollView: UIScrollView) {
            self.scrollView = scrollView
            cancellable = parent.requests.sink { [weak self] request in
                guard let target = self?.scrollView else { return }
                target.setContentOffset(CGPoint(x: request.x, y: 0),
                                        animated: request.animated)
            }
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            parent.onScroll(scrollView.contentOffset.x, scrollView.bounds.width)
        }

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            parent.onGrab()
        }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView,
                                      willDecelerate decelerate: Bool) {
            if decelerate {
                parent.onDecelerate()
            } else {
                parent.onIdle()
            }
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
            parent.onIdle()
        }
    }
}
