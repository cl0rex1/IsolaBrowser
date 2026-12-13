import SwiftUI

struct StartPageView: View {
    @ObservedObject var tab: BrowserTab
    let searchEngine: SearchEngine
    let onSubmitQuery: (String) -> Void
    let onOpenIsolationTest: () -> Void
    let onInspectProfile: () -> Void

    @State private var queryText: String = ""
    @FocusState private var isSearchFocused: Bool

    private let quickLinks: [(title: String, subtitle: String, url: String, icon: String)] = [
        ("DuckDuckGo", "Приватный поиск", "https://duckduckgo.com", "magnifyingglass"),
        ("Wikipedia", "Энциклопедия", "https://ru.wikipedia.org", "book.closed.fill"),
        ("GitHub", "Код и проекты", "https://github.com", "chevron.left.forwardslash.chevron.right"),
        ("BrowserLeaks", "Проверка утечек", "https://browserleaks.com", "checkmark.shield.fill")
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Spacer(minLength: 24)

                // Hero identity header
                VStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(tab.profile.accentColor.opacity(0.16))
                            .frame(width: 72, height: 72)
                        Circle()
                            .strokeBorder(tab.profile.accentColor.opacity(0.45), lineWidth: 1.5)
                            .frame(width: 72, height: 72)
                        Image(systemName: "shield.lefthalf.filled")
                            .font(.system(size: 30, weight: .semibold))
                            .foregroundStyle(tab.profile.accentColor)
                    }

                    Text("Isola")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)

                    Button(action: onInspectProfile) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(tab.profile.accentColor)
                                .frame(width: 8, height: 8)
                            Text("Новый изолированный профиль \(tab.profile.shortCode)")
                                .font(.footnote.weight(.semibold))
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.bold))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(tab.profile.accentColor.opacity(0.14), in: Capsule())
                        .overlay(
                            Capsule().strokeBorder(tab.profile.accentColor.opacity(0.35), lineWidth: 1)
                        )
                        .foregroundStyle(tab.profile.accentColor)
                    }
                    .buttonStyle(.plain)

                    Text("Эта вкладка работает в собственном RAM-контейнере.\nCookies, кэш и localStorage не пересекаются с другими вкладками.")
                        .font(.caption)
                        .foregroundStyle(Color.white.opacity(0.6))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                }

                // Inline Search Box
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(Color.white.opacity(0.5))
                    TextField("Поиск (\(searchEngine.rawValue)) или URL", text: $queryText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                        .keyboardType(.webSearch)
                        .submitLabel(.go)
                        .focused($isSearchFocused)
                        .foregroundStyle(.white)
                        .onSubmit {
                            let trimmed = queryText.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !trimmed.isEmpty else { return }
                            onSubmitQuery(trimmed)
                        }
                    if !queryText.isEmpty {
                        Button {
                            queryText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(Color.white.opacity(0.45))
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 13)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                )

                // Built-in Isolation Test Banner
                Button(action: onOpenIsolationTest) {
                    HStack(spacing: 14) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(tab.profile.accentColor.opacity(0.18))
                                .frame(width: 44, height: 44)
                            Image(systemName: "checkmark.seal.fill")
                                .font(.title3)
                                .foregroundStyle(tab.profile.accentColor)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Проверить изоляцию вкладок")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                            Text("Встроенный тест cookie, localStorage и IndexedDB")
                                .font(.caption)
                                .foregroundStyle(Color.white.opacity(0.6))
                        }
                        Spacer()
                        Image(systemName: "arrow.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(tab.profile.accentColor)
                    }
                    .padding(14)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(tab.profile.accentColor.opacity(0.28), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)

                // Quick links
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(quickLinks, id: \.url) { item in
                        Button {
                            onSubmitQuery(item.url)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: item.icon)
                                    .font(.callout)
                                    .foregroundStyle(tab.profile.accentColor)
                                    .frame(width: 28, height: 28)
                                    .background(tab.profile.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    Text(item.subtitle)
                                        .font(.caption2)
                                        .foregroundStyle(Color.white.opacity(0.55))
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(12)
                            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Privacy Guarantee Pills
                HStack(spacing: 8) {
                    guaranteePill(icon: "memorychip", text: "Только RAM")
                    guaranteePill(icon: "square.stack.3d.up.slash", text: "0 общих cookie")
                    guaranteePill(icon: "clock.arrow.circlepath", text: "Без истории")
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
        .background(
            LinearGradient(
                colors: [
                    Color(red: 0.05, green: 0.06, blue: 0.10),
                    Color(red: 0.08, green: 0.09, blue: 0.14)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
        )
    }

    private func guaranteePill(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.caption2)
            Text(text)
                .font(.caption2.weight(.medium))
        }
        .foregroundStyle(Color.white.opacity(0.65))
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.white.opacity(0.05), in: Capsule())
    }
}
