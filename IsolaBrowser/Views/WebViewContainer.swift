import SwiftUI
import UIKit
import WebKit

/// Hosts the active tab's persistent `WKWebView` instance inside a reusable UIView container.
/// Switching tabs or resetting a tab's profile swaps the child `WKWebView` without recreating
/// background tabs, preserving scroll position and DOM state while keeping profiles isolated.
///
/// The page runs edge-to-edge under the floating toolbar: `bottomInset` keeps the last content
/// reachable, and `onScrollCollapse` reports when the toolbar should shrink (scrolling down).
struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView
    var bottomInset: CGFloat = 0
    var onScrollCollapse: (Bool) -> Void = { _ in }

    final class ContainerView: UIView {
        weak var currentWebView: WKWebView?
    }

    final class Coordinator {
        var onScrollCollapse: (Bool) -> Void = { _ in }
        private var observation: NSKeyValueObservation?
        private var lastOffset: CGFloat = 0
        private var collapsed = false

        func observe(_ scrollView: UIScrollView) {
            lastOffset = scrollView.contentOffset.y
            observation = scrollView.observe(\.contentOffset, options: [.new]) { [weak self] sv, _ in
                guard let self else { return }
                let y = sv.contentOffset.y
                let delta = y - self.lastOffset
                // Only user-driven scrolling changes the toolbar; ignore tiny jitters.
                guard sv.isTracking || sv.isDecelerating, abs(delta) > 6 else { return }
                self.lastOffset = y

                let nearTop = y <= -sv.adjustedContentInset.top + 30
                let nearBottom = y + sv.bounds.height >= sv.contentSize.height + sv.adjustedContentInset.bottom - 30
                let shouldCollapse = !nearTop && !nearBottom && delta > 0
                if shouldCollapse != self.collapsed {
                    self.collapsed = shouldCollapse
                    let callback = self.onScrollCollapse
                    DispatchQueue.main.async { callback(shouldCollapse) }
                }
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> ContainerView {
        let container = ContainerView()
        container.backgroundColor = .systemBackground
        context.coordinator.onScrollCollapse = onScrollCollapse
        attach(webView, to: container, coordinator: context.coordinator)
        return container
    }

    func updateUIView(_ uiView: ContainerView, context: Context) {
        context.coordinator.onScrollCollapse = onScrollCollapse
        if uiView.currentWebView !== webView {
            attach(webView, to: uiView, coordinator: context.coordinator)
        }
        applyInset(to: webView)
    }

    private func applyInset(to target: WKWebView) {
        let scrollView = target.scrollView
        guard scrollView.contentInset.bottom != bottomInset else { return }
        scrollView.contentInset.bottom = bottomInset
        scrollView.verticalScrollIndicatorInsets.bottom = bottomInset
    }

    private func attach(_ target: WKWebView, to container: ContainerView, coordinator: Coordinator) {
        container.subviews.forEach { $0.removeFromSuperview() }

        target.removeFromSuperview()
        target.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(target)

        NSLayoutConstraint.activate([
            target.topAnchor.constraint(equalTo: container.topAnchor),
            target.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            target.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            target.trailingAnchor.constraint(equalTo: container.trailingAnchor)
        ])

        container.currentWebView = target
        coordinator.observe(target.scrollView)
        applyInset(to: target)

        // Soft cross-fade when switching tabs / profiles.
        target.alpha = 0
        UIView.animate(withDuration: 0.25) { target.alpha = 1 }
    }
}
