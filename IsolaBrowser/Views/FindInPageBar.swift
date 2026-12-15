import SwiftUI

struct FindInPageBar: View {
    @Binding var query: String
    let matchCount: Int
    let onQueryChange: (String) -> Void
    let onClose: () -> Void

    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Color.primary.opacity(0.6))

            TextField("Поиск на странице", text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .focused($focused)
                .foregroundStyle(.primary)
                .font(.subheadline)
                .onSubmit {
                    onQueryChange(query)
                }
                .onChange(of: query) { newValue in
                    onQueryChange(newValue)
                }

            if !query.isEmpty {
                Text("\(matchCount)")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(matchCount > 0 ? Color.green : Color.primary.opacity(0.45))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.primary.opacity(0.08), in: Capsule())
            }

            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(Color.primary.opacity(0.65))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color(.secondarySystemBackground))
        .overlay(alignment: .bottom) {
            Divider().background(Color.primary.opacity(0.1))
        }
        .onAppear {
            focused = true
        }
    }
}
