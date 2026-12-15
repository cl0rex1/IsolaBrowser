import SwiftUI

struct BottomToolbarView: View {
    @ObservedObject var tab: BrowserTab
    let tabCount: Int
    let accent: Color
    @Binding var addressText: String
    @Binding var isEditingAddress: Bool
    var addressFocus: FocusState<Bool>.Binding

    let onSubmitAddress: () -> Void
    let onInspectProfile: () -> Void
    let onNewIsolatedTab: () -> Void
    let onOpenCurrentInNewTab: () -> Void
    let onShowTabSwitcher: () -> Void
    let onToggleFindInPage: () -> Void
    let onRelaunchWithNewProfile: () -> Void
    let onOpenNativePlayer: () -> Void
    let onOpenSettings: () -> Void

    private var displayHost: String {
        if tab.isShowingStartPage { return "Поиск или адрес" }
        if tab.isShowingIsolationTest { return "isola://isolation-test" }
        if tab.isTranslated, let host = tab.currentURL?.host {
            // "en-wikipedia-org.translate.goog" → "en.wikipedia.org" ("--" encodes a literal "-")
            return host
                .replacingOccurrences(of: ".translate.goog", with: "")
                .replacingOccurrences(of: "--", with: "\u{1}")
                .replacingOccurrences(of: "-", with: ".")
                .replacingOccurrences(of: "\u{1}", with: "-")
        }
        return tab.currentURL?.host ?? tab.currentURL?.absoluteString ?? "Поиск или адрес"
    }

    var body: some View {
        VStack(spacing: 0) {
            progressLine
            VStack(spacing: 4) {
                addressBar
                if !isEditingAddress {
                    actionRow
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
        }
        .background(
            TopRoundedRectangle(radius: 22)
                .fill(Color(.systemBackground))
                .shadow(color: .black.opacity(0.08), radius: 12, y: -2)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    // MARK: - Progress

    private var progressLine: some View {
        GeometryReader { geo in
            Capsule()
                .fill(accent)
                .frame(width: max(8, geo.size.width * CGFloat(tab.estimatedProgress)))
                .opacity(tab.isLoading ? 1 : 0)
                .animation(.easeOut(duration: 0.2), value: tab.estimatedProgress)
                .animation(.easeOut(duration: 0.3), value: tab.isLoading)
        }
        .frame(height: 2)
        .padding(.horizontal, 22)
    }

    // MARK: - Address bar

    private var addressBar: some View {
        HStack(spacing: 8) {
            Button(action: onInspectProfile) {
                Circle()
                    .fill(tab.profile.accentColor)
                    .frame(width: 9, height: 9)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Профиль \(tab.profile.shortCode)")

            if isEditingAddress {
                TextField("Введите URL или запрос", text: $addressText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .keyboardType(.URL)
                    .submitLabel(.go)
                    .focused(addressFocus)
                    .font(.subheadline)
                    .onSubmit(onSubmitAddress)

                if !addressText.isEmpty {
                    Button { addressText = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }

                Button("Отмена") {
                    isEditingAddress = false
                    addressFocus.wrappedValue = false
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
            } else {
                Button {
                    addressText = tab.isShowingStartPage ? "" : (tab.currentURL?.absoluteString ?? "")
                    isEditingAddress = true
                    addressFocus.wrappedValue = true
                } label: {
                    HStack(spacing: 5) {
                        Spacer(minLength: 0)
                        if tab.isTranslated {
                            Image(systemName: "character.bubble")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                        } else if !tab.isShowingStartPage && !tab.isSecure {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                        Text(displayHost)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(tab.isShowingStartPage ? Color.secondary : Color.primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                pageMenu
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 40)
        .background(Color(.secondarySystemBackground), in: Capsule())
    }

    private var pageMenu: some View {
        Menu {
            if !tab.isShowingStartPage {
                Button(action: { tab.toggleTranslation() }) {
                    Label(
                        tab.isTranslated ? "Показать оригинал" : "Перевести страницу",
                        systemImage: "character.bubble"
                    )
                }
                .disabled(tab.isShowingIsolationTest)

                Button(action: onToggleFindInPage) {
                    Label("Найти на странице", systemImage: "doc.text.magnifyingglass")
                }

                Button(action: { tab.toggleDesktopMode() }) {
                    Label(
                        tab.isDesktopMode ? "Мобильная версия" : "Версия для ПК",
                        systemImage: tab.isDesktopMode ? "iphone" : "desktopcomputer"
                    )
                }

                Button(action: onOpenNativePlayer) {
                    Label("Видео в нативном плеере", systemImage: "play.rectangle")
                }

                Button(action: onOpenCurrentInNewTab) {
                    Label("Копия в новой вкладке", systemImage: "plus.square.on.square")
                }

                if let url = tab.currentURL, !tab.isShowingIsolationTest {
                    Button {
                        UIPasteboard.general.string = url.absoluteString
                    } label: {
                        Label("Скопировать ссылку", systemImage: "doc.on.doc")
                    }
                    ShareLink(item: url) {
                        Label("Поделиться", systemImage: "square.and.arrow.up")
                    }
                }

                Divider()
            }

            Button(action: onInspectProfile) {
                Label("Профиль \(tab.profile.shortCode)", systemImage: "shield.lefthalf.filled")
            }
            Button(action: { tab.loadIsolationTestPage() }) {
                Label("Тест изоляции", systemImage: "checkmark.seal")
            }
            Button(action: onOpenSettings) {
                Label("Настройки", systemImage: "slider.horizontal.3")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
    }

    // MARK: - Action row

    private var actionRow: some View {
        HStack(spacing: 0) {
            iconButton("chevron.left", label: "Назад", disabled: !tab.canGoBack, action: { tab.goBack() })
            iconButton("chevron.right", label: "Вперёд", disabled: !tab.canGoForward, action: { tab.goForward() })

            Button(action: onNewIsolatedTab) {
                Image(systemName: "plus")
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(Color(.systemBackground))
                    .frame(width: 62, height: 46)
                    .background(accent, in: Capsule())
            }
            .buttonStyle(PressScaleStyle())
            .frame(maxWidth: .infinity)
            .accessibilityLabel("Новая вкладка")

            Button(action: onShowTabSwitcher) {
                Text("\(min(tabCount, 99))")
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .frame(width: 24, height: 24)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.secondary, lineWidth: 1.8)
                    )
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityLabel("Вкладки: \(tabCount)")

            Button(action: onRelaunchWithNewProfile) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 21, weight: .regular))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle())
            .contextMenu {
                Button(action: { tab.reload() }) {
                    Label("Обычная перезагрузка", systemImage: "arrow.clockwise")
                }
                Button(action: onRelaunchWithNewProfile) {
                    Label("Перезапуск с новым профилем", systemImage: "person.crop.circle.badge.plus")
                }
            }
            .accessibilityLabel("Перезапустить страницу с новым профилем")
        }
    }

    private func iconButton(
        _ systemName: String,
        label: String,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 21, weight: .regular))
                .foregroundStyle(.secondary)
                .opacity(disabled ? 0.35 : 1)
                .frame(maxWidth: .infinity, minHeight: 50)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .disabled(disabled)
        .accessibilityLabel(label)
    }
}

private struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// iOS 16-compatible shape with only the top corners rounded.
private struct TopRoundedRectangle: Shape {
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        Path(UIBezierPath(
            roundedRect: rect,
            byRoundingCorners: [.topLeft, .topRight],
            cornerRadii: CGSize(width: radius, height: radius)
        ).cgPath)
    }
}
