import SwiftUI

struct BottomToolbarView: View {
    @ObservedObject var tab: BrowserTab
    let tabCount: Int
    @Binding var addressText: String
    @Binding var isEditingAddress: Bool
    var addressFocus: FocusState<Bool>.Binding

    let onSubmitAddress: () -> Void
    let onInspectProfile: () -> Void
    let onNewIsolatedTab: () -> Void
    let onOpenCurrentInNewTab: () -> Void
    let onShowTabSwitcher: () -> Void
    let onBurnAll: () -> Void
    let onToggleFindInPage: () -> Void
    let onResetTabProfile: () -> Void
    let onOpenNativePlayer: () -> Void
    let onOpenSettings: () -> Void

    private var displayHost: String {
        if tab.isShowingStartPage {
            return "Поиск или адрес сайта"
        }
        if tab.isShowingIsolationTest {
            return "isola://isolation-test"
        }
        return tab.currentURL?.host ?? tab.currentURL?.absoluteString ?? "Поиск или адрес сайта"
    }

    var body: some View {
        VStack(spacing: 0) {
            // Subtle progress bar at top edge of toolbar
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(Color.white.opacity(0.08))
                    if tab.isLoading {
                        Rectangle()
                            .fill(tab.profile.accentColor)
                            .frame(width: max(8, geo.size.width * CGFloat(tab.estimatedProgress)))
                            .animation(.easeOut(duration: 0.15), value: tab.estimatedProgress)
                    }
                }
            }
            .frame(height: 2)

            VStack(spacing: 10) {
                // Address / OmniBar Capsule
                HStack(spacing: 8) {
                    // Per-tab Isolated Profile Pill
                    Button(action: onInspectProfile) {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(tab.profile.accentColor)
                                .frame(width: 7, height: 7)
                            Text(tab.profile.shortCode)
                                .font(.caption2.monospaced().weight(.bold))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(tab.profile.accentColor.opacity(0.18), in: Capsule())
                        .foregroundStyle(tab.profile.accentColor)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Инспектор профиля \(tab.profile.shortCode)")

                    if isEditingAddress {
                        TextField("Введите URL или запрос", text: $addressText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled(true)
                            .keyboardType(.URL)
                            .submitLabel(.go)
                            .focused(addressFocus)
                            .font(.subheadline)
                            .foregroundStyle(.white)
                            .onSubmit(onSubmitAddress)

                        if !addressText.isEmpty {
                            Button {
                                addressText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(Color.white.opacity(0.45))
                            }
                            .buttonStyle(.plain)
                        }

                        Button("Отмена") {
                            isEditingAddress = false
                            addressFocus.wrappedValue = false
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(tab.profile.accentColor)
                    } else {
                        Button {
                            addressText = tab.isShowingStartPage ? "" : (tab.currentURL?.absoluteString ?? "")
                            isEditingAddress = true
                            addressFocus.wrappedValue = true
                        } label: {
                            HStack(spacing: 5) {
                                if !tab.isShowingStartPage {
                                    Image(systemName: tab.isSecure ? "lock.fill" : "exclamationmark.triangle.fill")
                                        .font(.caption2)
                                        .foregroundStyle(tab.isSecure ? Color.green.opacity(0.85) : Color.orange)
                                }
                                Text(displayHost)
                                    .font(.subheadline)
                                    .foregroundStyle(tab.isShowingStartPage ? Color.white.opacity(0.5) : .white)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if !tab.isShowingStartPage {
                            Button {
                                if tab.isLoading {
                                    tab.stopLoading()
                                } else {
                                    tab.reload()
                                }
                            } label: {
                                Image(systemName: tab.isLoading ? "xmark" : "arrow.clockwise")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Color.white.opacity(0.75))
                                    .frame(width: 28, height: 28)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(
                            isEditingAddress ? tab.profile.accentColor.opacity(0.7) : Color.white.opacity(0.10),
                            lineWidth: 1
                        )
                )

                // Navigation & Privacy Action Row
                if !isEditingAddress {
                    HStack {
                        toolbarButton(systemName: "chevron.left", disabled: !tab.canGoBack) {
                            tab.goBack()
                        }

                        Spacer()

                        toolbarButton(systemName: "chevron.right", disabled: !tab.canGoForward) {
                            tab.goForward()
                        }

                        Spacer()

                        // Burn All Button
                        Button(action: onBurnAll) {
                            Image(systemName: "flame.fill")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(Color(red: 1.0, green: 0.42, blue: 0.35))
                                .frame(width: 36, height: 34)
                                .background(Color.red.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Уничтожить все вкладки и профили")

                        Spacer()

                        // Open Current Page in a NEW Isolated Tab (1-tap)
                        toolbarButton(
                            systemName: "plus.rectangle.on.rectangle",
                            disabled: tab.isShowingStartPage,
                            tint: tab.profile.accentColor
                        ) {
                            onOpenCurrentInNewTab()
                        }
                        .accessibilityLabel("Открыть текущую страницу в новой вкладке с чистым профилем")

                        Spacer()

                        // New Isolated Tab (+)
                        toolbarButton(systemName: "plus", disabled: false, tint: .white) {
                            onNewIsolatedTab()
                        }
                        .accessibilityLabel("Новая вкладка с чистым профилем")

                        Spacer()

                        // Tab Switcher Counter
                        Button(action: onShowTabSwitcher) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.85), lineWidth: 1.6)
                                    .frame(width: 23, height: 23)
                                Text("\(tabCount)")
                                    .font(.caption2.weight(.bold).monospacedDigit())
                                    .foregroundStyle(.white)
                            }
                            .frame(width: 36, height: 34)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Вкладки (\(tabCount))")

                        Spacer()

                        // Overflow Menu
                        Menu {
                            Button {
                                onInspectProfile()
                            } label: {
                                Label("Инспектор профиля \(tab.profile.shortCode)", systemImage: "shield.lefthalf.filled")
                            }

                            Button {
                                onResetTabProfile()
                            } label: {
                                Label("Сбросить профиль этой вкладки", systemImage: "arrow.triangle.2.circlepath")
                            }

                            Divider()

                            if !tab.isShowingStartPage {
                                Button {
                                    onOpenCurrentInNewTab()
                                } label: {
                                    Label("Открыть эту страницу в новой вкладке", systemImage: "plus.rectangle.on.rectangle")
                                }

                                Button {
                                    onOpenNativePlayer()
                                } label: {
                                    Label("Смотреть видео в нативном плеере", systemImage: "play.rectangle.fill")
                                }

                                Button {
                                    tab.toggleDesktopMode()
                                } label: {
                                    Label(
                                        tab.isDesktopMode ? "Мобильная версия" : "Версия для ПК",
                                        systemImage: tab.isDesktopMode ? "iphone" : "desktopcomputer"
                                    )
                                }

                                Button {
                                    onToggleFindInPage()
                                } label: {
                                    Label("Найти на странице", systemImage: "doc.text.magnifyingglass")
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

                            Button {
                                tab.loadIsolationTestPage()
                            } label: {
                                Label("Тест изоляции вкладок", systemImage: "checkmark.seal")
                            }

                            Button {
                                onOpenSettings()
                            } label: {
                                Label("Настройки приватности", systemImage: "gearshape")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .font(.system(size: 19, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.85))
                                .frame(width: 36, height: 34)
                        }
                    }
                    .padding(.horizontal, 4)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 8)
        }
        .background(Color(red: 0.08, green: 0.09, blue: 0.13).opacity(0.97))
    }

    private func toolbarButton(
        systemName: String,
        disabled: Bool,
        tint: Color = .white,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(disabled ? Color.white.opacity(0.25) : tint.opacity(0.92))
                .frame(width: 36, height: 34)
        }
        .disabled(disabled)
        .buttonStyle(.plain)
    }
}
