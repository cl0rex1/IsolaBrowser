import SwiftUI
import UIKit
import WebKit

/// Hosts the active tab's persistent `WKWebView` instance inside a reusable UIView container.
/// Switching tabs or resetting a tab's profile swaps the child `WKWebView` without recreating
/// background tabs, preserving scroll position and DOM state while keeping profiles isolated.
struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView

    final class ContainerView: UIView {
        weak var currentWebView: WKWebView?
    }

    func makeUIView(context: Context) -> ContainerView {
        let container = ContainerView()
        container.backgroundColor = .systemBackground
        attach(webView, to: container)
        return container
    }

    func updateUIView(_ uiView: ContainerView, context: Context) {
        if uiView.currentWebView !== webView {
            attach(webView, to: uiView)
        }
    }

    private func attach(_ target: WKWebView, to container: ContainerView) {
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
    }
}
