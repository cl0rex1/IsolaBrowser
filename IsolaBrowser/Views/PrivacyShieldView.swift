import SwiftUI

/// Covers open tabs when iOS moves the app into the App Switcher / background
/// so private web pages are never captured in system snapshots.
struct PrivacyShieldView: View {
    var body: some View {
        ZStack {
            // Opaque base first: the shield must fully hide page content in snapshots.
            AuroraBackground(color: Color(red: 0.35, green: 0.78, blue: 0.98))

            VStack(spacing: 16) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 46, weight: .semibold))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color(red: 0.35, green: 0.78, blue: 0.98), .purple],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 96, height: 96)
                    .glassSurface(in: RoundedRectangle(cornerRadius: 30, style: .continuous))

                Text("Isola")
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)

                Text("Вкладки скрыты")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
    }
}
