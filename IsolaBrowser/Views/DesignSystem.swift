import SwiftUI
import UIKit

// Shared look & motion for the whole app: Liquid Glass on iOS 26+, material fallback below.

enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func soft() { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
    static func rigid() { UIImpactFeedbackGenerator(style: .rigid).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
}

extension Animation {
    static let isolaSnappy = Animation.spring(response: 0.32, dampingFraction: 0.8)
    static let isolaBouncy = Animation.spring(response: 0.45, dampingFraction: 0.62)
}

/// Springy press feedback used by every custom button.
struct PressScaleStyle: ButtonStyle {
    var scale: CGFloat = 0.88

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

extension View {
    /// Liquid Glass surface on iOS 26+, frosted material with hairline + soft shadow before that.
    @ViewBuilder
    func glassSurface<S: Shape>(in shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(Glass.regular.tint(tint).interactive(interactive), in: shape)
        } else {
            self
                .background {
                    ZStack {
                        shape.fill(.regularMaterial)
                        if let tint { shape.fill(tint.opacity(0.18)) }
                    }
                }
                .overlay(shape.stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.12), radius: 16, y: 6)
        }
    }

    /// SF Symbol bounce whenever `value` changes (iOS 17+, no-op before).
    @ViewBuilder
    func bounce<V: Equatable>(on value: V) -> some View {
        if #available(iOS 17.0, *) {
            self.symbolEffect(.bounce, value: value)
        } else {
            self
        }
    }

    /// Fade + lift entrance; pass increasing delays for a staggered list.
    func appearAnimated(delay: Double = 0) -> some View {
        modifier(AppearModifier(delay: delay))
    }
}

private struct AppearModifier: ViewModifier {
    let delay: Double
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 16)
            .scaleEffect(shown ? 1 : 0.96)
            .onAppear {
                withAnimation(.spring(response: 0.55, dampingFraction: 0.82).delay(delay)) {
                    shown = true
                }
            }
    }
}

/// Slowly drifting blurred color blobs used behind the start page and privacy shield.
struct AuroraBackground: View {
    let color: Color
    @State private var drift = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack {
                Color(.systemBackground)
                Circle()
                    .fill(color.opacity(0.35))
                    .frame(width: w * 0.9)
                    .offset(x: drift ? -w * 0.25 : w * 0.2, y: drift ? -w * 0.55 : -w * 0.35)
                Circle()
                    .fill(color.opacity(0.22))
                    .frame(width: w * 0.7)
                    .offset(x: drift ? w * 0.3 : -w * 0.15, y: drift ? w * 0.1 : -w * 0.15)
                Circle()
                    .fill(Color.purple.opacity(0.12))
                    .frame(width: w * 0.6)
                    .offset(x: drift ? -w * 0.1 : w * 0.25, y: drift ? w * 0.6 : w * 0.4)
            }
            .blur(radius: 60)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeInOut(duration: 9).repeatForever(autoreverses: true)) {
                drift = true
            }
        }
        .animation(.easeInOut(duration: 0.8), value: color)
    }
}
