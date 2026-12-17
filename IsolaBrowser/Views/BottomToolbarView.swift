import SwiftUI

/// Floating glass toolbar. Collapses to a compact address pill while the page scrolls down.
struct BottomToolbarView: View {
    @ObservedObject var tab: BrowserTab
    let tabCount: Int
    let accent: Color
    let isProxyActive: Bool
    let isCollapsed: Bool
    @Binding var addressText: String
    @Binding var isEditingAddress: Bool
    var addressFocus: FocusState<Bool>.Binding

    let onExpand: () -> Void
    let onSubmitAddress: () -> Void
    let onInspectProfile: () -> Void
    let onNewIsolatedTab: () -> Void
    let onOpenCurrentInNewTab: () -> Void
    let onShowTabSwitcher: () -> Void
    let onToggleFindInPage: () -> Void
    let onRelaunchWithNewProfile: () -> Void
    let onOpenNativePlayer: () -> Void
    let onOpenSettings: () -> Void

    @Namespace private var ns
    @State private var plusTurns = 0
    @State private var reloadTurns = 0
    @State private var backTaps = 0
    @State private var forwardTaps = 0

    private var displayHost: String {
        if tab.isShowingStartPage { return "Поиск или адрес" }
        if tab.isShowingIsolationTest { return "isola://isolation-test" }
        let host = tab.currentURL?.host ?? tab.currentURL?.absoluteString ?? "Поиск или адрес"
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    var body: some View {
        Group {
            if isCollapsed && !isEditingAddress {
                compactPill
                    .transition(.scale(scale: 0.85, anchor: .bottom).combined(with: .opacity))
            } else {
                fullBar
                    .transition(.scale(scale: 0.96, anchor: .bottom).combined(with: .opacity))
            }
        }
        .animation(.isolaSnappy, value: isCollapsed)
        .animation(.isolaSnappy, value: isEditingAddress)
    }

    // MARK: - Compact

    private var compactPill: some View {
        Button(action: onExpand) {
            HStack(spacing: 7) {
                Circle()
                    .fill(tab.profile.accentColor)
                    .frame(width: 7, height: 7)
                Text(displayHost)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                    .matchedGeometryEffect(id: "host", in: ns)
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 16)
            .frame(height: 36)
            .overlay(alignment: .bottom) { progressLine.padding(.horizontal, 14) }
            .glassSurface(in: Capsule(), interactive: true)
        }
        .buttonStyle(PressScaleStyle(scale: 0.94))
        .padding(.bottom, 2)
        .accessibilityLabel("Показать панель: \(displayHost)")
    }

    // MARK: - Full bar

    private var fullBar: some View {
        VStack(spacing: 6) {
            addressBar
            if !isEditingAddress {
                actionRow
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(8)
        .glassSurface(in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .padding(.horizontal, 10)
    }

    private var progressLine: some View {
        GeometryReader { geo in
            Capsule()
                .fill(LinearGradient(colors: [accent.opacity(0.5), accent], startPoint: .leading, endPoint: .trailing))
                .frame(width: max(10, geo.size.width * CGFloat(tab.estimatedProgress)))
                .shadow(color: accent.opacity(0.6), radius: 4)
                .opacity(tab.isLoading ? 1 : 0)
                .animation(.easeOut(duration: 0.25), value: tab.estimatedProgress)
                .animation(.easeOut(duration: 0.4), value: tab.isLoading)
        }
        .frame(height: 2.5)
    }

    // MARK: - Address bar

    private var addressBar: some View {
        HStack(spacing: 6) {
            Button {
                Haptics.tap()
                onInspectProfile()
            } label: {
                ZStack {
                    Circle()
                        .fill(tab.profile.accentColor.opacity(0.2))
                        .frame(width: 26, height: 26)
                    Circle()
                        .fill(tab.profile.accentColor)
                        .frame(width: 9, height: 9)
                }
                .frame(width: 32, height: 32)
                .contentShape(Circle())
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityLabel("Профиль \(tab.profile.shortCode)")
            .id(tab.profile.id)
            .transition(.scale.combined(with: .opacity))

            if isEditingAddress {
                TextField("Введите адрес или запрос", text: $addressText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .keyboardType(.webSearch)
                    .submitLabel(.go)
                    .focused(addressFocus)
                    .font(.body)
                    .onSubmit(onSubmitAddress)
                    .transition(.opacity)

                if !addressText.isEmpty {
                    Button { addressText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.tertiary)
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(PressScaleStyle())
                    .transition(.scale.combined(with: .opacity))
                }

                Button("Отмена") {
                    isEditingAddress = false
                    addressFocus.wrappedValue = false
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .padding(.trailing, 6)
                .transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                Button {
                    Haptics.soft()
                    addressText = tab.isShowingStartPage ? "" : (tab.currentURL?.absoluteString ?? "")
                    isEditingAddress = true
                    addressFocus.wrappedValue = true
                } label: {
                    HStack(spacing: 5) {
                        Spacer(minLength: 0)
                        statusIcon
                        Text(displayHost)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(tab.isShowingStartPage ? Color.secondary : Color.primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .matchedGeometryEffect(id: "host", in: ns)
                            .contentTransition(.opacity)
                        Spacer(minLength: 0)
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressScaleStyle(scale: 0.97))

                pageMenu
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 46)
        .background(Color.primary.opacity(0.06), in: Capsule())
        .overlay(alignment: .bottom) {
            progressLine.padding(.horizontal, 22).offset(y: -1)
        }
        .animation(.isolaSnappy, value: tab.translationState)
        .animation(.isolaSnappy, value: tab.profile.id)
    }

    @ViewBuilder
    private var statusIcon: some View {
        if isProxyActive && !tab.isShowingStartPage {
            Image(systemName: "lock.shield.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.green)
                .transition(.scale.combined(with: .opacity))
                .accessibilityLabel("Через прокси")
        }
        if tab.translationState == .translating {
            TranslatingIcon(color: accent)
                .transition(.scale.combined(with: .opacity))
        } else if tab.translationState == .translated {
            Image(systemName: "character.bubble.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(accent)
                .transition(.scale.combined(with: .opacity))
        } else if !tab.isShowingStartPage && !tab.isSecure {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
                .transition(.scale.combined(with: .opacity))
        }
    }

    private var pageMenu: some View {
        Menu {
            if !tab.isShowingStartPage {
                Section {
                    Button { tab.toggleTranslation() } label: {
                        Label(
                            tab.isTranslated ? "Показать оригинал" : "Перевести страницу",
                            systemImage: "character.bubble"
                        )
                    }
                    .disabled(tab.isShowingIsolationTest)

                    Button(action: onToggleFindInPage) {
                        Label("Найти на странице", systemImage: "text.magnifyingglass")
                    }

                    Button { tab.toggleDesktopMode() } label: {
                        Label(
                            tab.isDesktopMode ? "Мобильная версия" : "Версия для ПК",
                            systemImage: tab.isDesktopMode ? "iphone" : "desktopcomputer"
                        )
                    }

                    Button(action: onOpenNativePlayer) {
                        Label("Видео в нативном плеере", systemImage: "play.rectangle")
                    }
                }

                Section {
                    Button(action: onOpenCurrentInNewTab) {
                        Label("Копия в новой вкладке", systemImage: "plus.square.on.square")
                    }

                    if let url = tab.currentURL, !tab.isShowingIsolationTest {
                        Button {
                            UIPasteboard.general.string = url.absoluteString
                            Haptics.success()
                        } label: {
                            Label("Скопировать ссылку", systemImage: "link")
                        }
                        ShareLink(item: url) {
                            Label("Поделиться", systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }

            Section {
                Button(action: onInspectProfile) {
                    Label("Профиль \(tab.profile.shortCode)", systemImage: "shield.lefthalf.filled")
                }
                Button { tab.loadIsolationTestPage() } label: {
                    Label("Тест изоляции", systemImage: "checkmark.seal")
                }
                Button(action: onOpenSettings) {
                    Label("Настройки", systemImage: "slider.horizontal.3")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: 34, height: 34)
                .background(Color.primary.opacity(0.06), in: Circle())
                .contentShape(Circle())
        }
        .accessibilityLabel("Меню страницы")
    }

    // MARK: - Action row

    private var actionRow: some View {
        HStack(spacing: 0) {
            iconButton("chevron.left", label: "Назад", disabled: !tab.canGoBack, taps: backTaps) {
                backTaps += 1
                tab.goBack()
            }
            iconButton("chevron.right", label: "Вперёд", disabled: !tab.canGoForward, taps: forwardTaps) {
                forwardTaps += 1
                tab.goForward()
            }

            Button {
                Haptics.rigid()
                plusTurns += 1
                onNewIsolatedTab()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(Color(.systemBackground))
                    .rotationEffect(.degrees(Double(plusTurns) * 90))
                    .animation(.isolaBouncy, value: plusTurns)
                    .frame(width: 64, height: 46)
                    .background(accent, in: Capsule())
                    .shadow(color: accent.opacity(0.35), radius: 10, y: 4)
            }
            .buttonStyle(PressScaleStyle(scale: 0.86))
            .frame(maxWidth: .infinity)
            .accessibilityLabel("Новая вкладка")

            Button {
                Haptics.tap()
                onShowTabSwitcher()
            } label: {
                Text("\(min(tabCount, 99))")
                    .font(.system(size: 13, weight: .bold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
                    .frame(width: 25, height: 25)
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Color.secondary, lineWidth: 1.8)
                    )
                    .foregroundStyle(.secondary)
                    .animation(.isolaBouncy, value: tabCount)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityLabel("Вкладки: \(tabCount)")

            Button {
                Haptics.rigid()
                reloadTurns += 1
                onRelaunchWithNewProfile()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(Double(reloadTurns) * 360))
                    .animation(.spring(response: 0.7, dampingFraction: 0.75), value: reloadTurns)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle())
            .contextMenu {
                Button { tab.reload() } label: {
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
        taps: Int,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.secondary)
                .bounce(on: taps)
                .opacity(disabled ? 0.3 : 1)
                .animation(.easeOut(duration: 0.2), value: disabled)
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .disabled(disabled)
        .accessibilityLabel(label)
    }
}

/// Translation-in-progress glyph that gently breathes.
private struct TranslatingIcon: View {
    let color: Color
    @State private var dim = false

    var body: some View {
        Image(systemName: "character.bubble")
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
            .opacity(dim ? 0.35 : 1)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) { dim = true }
            }
            .accessibilityLabel("Идёт перевод")
    }
}
