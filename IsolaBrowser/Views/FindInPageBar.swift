import SwiftUI

struct FindInPageBar: View {
    @Binding var query: String
    let matchCount: Int
    let onQueryChange: (String) -> Void
    let onClose: () -> Void

    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "text.magnifyingglass")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .bounce(on: matchCount)

            TextField("Найти на странице", text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .focused($focused)
                .font(.subheadline)
                .submitLabel(.search)
                .onSubmit { onQueryChange(query) }
                .onChange(of: query) { onQueryChange($0) }

            if !query.isEmpty {
                Text(matchCount == 0 ? "нет" : "\(matchCount)")
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(matchCount > 0 ? Color.green : Color.secondary)
                    .contentTransition(.numericText())
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background((matchCount > 0 ? Color.green : Color.primary).opacity(0.12), in: Capsule())
                    .transition(.scale.combined(with: .opacity))
            }

            Button {
                Haptics.tap()
                onClose()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .background(Color.primary.opacity(0.08), in: Circle())
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityLabel("Закрыть поиск")
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .frame(height: 50)
        .glassSurface(in: Capsule())
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .animation(.isolaSnappy, value: query.isEmpty)
        .animation(.isolaSnappy, value: matchCount)
        .onAppear { focused = true }
    }
}
