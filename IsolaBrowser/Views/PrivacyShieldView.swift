import SwiftUI

/// Covers open tabs when iOS moves the app into the App Switcher / background
/// so private web pages are never captured in system snapshots.
struct PrivacyShieldView: View {
    var body: some View {
        ZStack {
            Color(red: 0.05, green: 0.06, blue: 0.10)
                .ignoresSafeArea()

            VStack(spacing: 14) {
                Image(systemName: "shield.lefthalf.filled")
                    .font(.system(size: 52, weight: .semibold))
                    .foregroundStyle(Color(red: 0.35, green: 0.78, blue: 0.98))

                Text("Isola")
                    .font(.title2.bold())
                    .foregroundStyle(.white)

                Text("Изолированные профили защищены")
                    .font(.footnote)
                    .foregroundStyle(Color.white.opacity(0.6))
            }
        }
    }
}
