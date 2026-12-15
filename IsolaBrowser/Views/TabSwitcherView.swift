import SwiftUI

struct TabSwitcherView: View {
    @ObservedObject var tabManager: TabManager
    @Environment(\.dismiss) private var dismiss
    @AppStorage("isola.accent") private var accentRaw: String = AccentChoice.mono.rawValue
    @State private var confirmBurn = false
    @State private var burnTaps = 0

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    private var accent: Color {
        (AccentChoice(rawValue: accentRaw) ?? .mono).color ?? tabManager.activeTab?.profile.accentColor ?? .accentColor
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color(.systemGroupedBackground).ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    header

                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(Array(tabManager.tabs.enumerated()), id: \.element.id) { index, tab in
                            TabCardView(
                                tab: tab,
                                isActive: tab.id == tabManager.activeTab?.id,
                                onSelect: {
                                    Haptics.tap()
                                    tabManager.selectTab(tab.id)
                                    dismiss()
                                },
                                onClose: {
                                    Haptics.soft()
                                    withAnimation(.isolaSnappy) {
                                        tabManager.closeTab(tab.id)
                                    }
                                }
                            )
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                            .appearAnimated(delay: min(Double(index) * 0.04, 0.3))
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 20)
                .padding(.bottom, 120)
            }

            bottomBar
        }
        .confirmationDialog(
            "Закрыть все вкладки и стереть все профили?",
            isPresented: $confirmBurn,
            titleVisibility: .visible
        ) {
            Button("Сжечь всё", role: .destructive) {
                tabManager.burnAllTabs()
                dismiss()
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Cookie, кэш и данные всех вкладок будут удалены. Это нельзя отменить.")
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Вкладки")
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                    Text("\(tabManager.tabs.count)")
                        .font(.system(size: 20, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                        .animation(.isolaBouncy, value: tabManager.tabs.count)
                }
                Text("У каждой — свой профиль в памяти")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                dismiss()
            } label: {
                Text("Готово")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .glassSurface(in: Capsule(), interactive: true)
            }
            .buttonStyle(PressScaleStyle(scale: 0.92))
        }
        .appearAnimated()
    }

    private var bottomBar: some View {
        HStack(spacing: 12) {
            Button {
                Haptics.warning()
                burnTaps += 1
                confirmBurn = true
            } label: {
                Label("Сжечь всё", systemImage: "flame.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color(red: 1.0, green: 0.36, blue: 0.3))
                    .bounce(on: burnTaps)
                    .padding(.horizontal, 18)
                    .frame(height: 50)
                    .glassSurface(in: Capsule(), tint: Color.red.opacity(0.12), interactive: true)
            }
            .buttonStyle(PressScaleStyle(scale: 0.93))

            Spacer()

            Button {
                Haptics.rigid()
                withAnimation(.isolaSnappy) {
                    _ = tabManager.createIsolatedTab(activate: true)
                }
                dismiss()
            } label: {
                Label("Новая вкладка", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color(.systemBackground))
                    .padding(.horizontal, 20)
                    .frame(height: 50)
                    .background(accent, in: Capsule())
                    .shadow(color: accent.opacity(0.35), radius: 12, y: 5)
            }
            .buttonStyle(PressScaleStyle(scale: 0.93))
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .appearAnimated(delay: 0.1)
    }
}

private struct TabCardView: View {
    @ObservedObject var tab: BrowserTab
    let isActive: Bool
    let onSelect: () -> Void
    let onClose: () -> Void

    @State private var dragX: CGFloat = 0

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            preview
                .frame(height: 220)
                .frame(maxWidth: .infinity)
                .clipped()

            LinearGradient(
                colors: [.clear, .black.opacity(0.65)],
                startPoint: .center,
                endPoint: .bottom
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(tab.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Text(tab.currentURL?.host ?? "Новая вкладка")
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Image(systemName: "circle.hexagongrid.fill")
                        .font(.system(size: 8))
                    Text("\(tab.cookieCount)")
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
                .font(.caption2)
                .foregroundStyle(Color.white.opacity(0.75))
            }
            .padding(10)
        }
        .overlay(alignment: .top) {
            HStack {
                HStack(spacing: 5) {
                    Circle().fill(tab.profile.accentColor).frame(width: 7, height: 7)
                    Text(tab.profile.shortCode)
                        .font(.caption2.monospaced().weight(.bold))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .glassSurface(in: Capsule())

                Spacer()

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.primary)
                        .frame(width: 28, height: 28)
                        .glassSurface(in: Circle(), interactive: true)
                }
                .buttonStyle(PressScaleStyle())
                .accessibilityLabel("Закрыть вкладку")
            }
            .padding(8)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(isActive ? tab.profile.accentColor : Color.primary.opacity(0.08), lineWidth: isActive ? 2.5 : 1)
        )
        .shadow(color: isActive ? tab.profile.accentColor.opacity(0.35) : .black.opacity(0.08), radius: isActive ? 14 : 8, y: 4)
        .offset(x: dragX)
        .rotationEffect(.degrees(Double(dragX) / 40))
        .opacity(1 - Double(abs(dragX)) / 260)
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onTapGesture(perform: onSelect)
        .simultaneousGesture(
            DragGesture(minimumDistance: 20)
                .onChanged { value in
                    // Horizontal swipe only; vertical drags belong to the scroll view.
                    guard abs(value.translation.width) > abs(value.translation.height) else { return }
                    dragX = value.translation.width
                }
                .onEnded { value in
                    if abs(value.translation.width) > 110 {
                        withAnimation(.easeOut(duration: 0.18)) {
                            dragX = value.translation.width > 0 ? 400 : -400
                        }
                        onClose()
                    } else {
                        withAnimation(.isolaBouncy) { dragX = 0 }
                    }
                }
        )
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder
    private var preview: some View {
        if let snapshot = tab.snapshot, !tab.isShowingStartPage {
            Image(uiImage: snapshot)
                .resizable()
                .scaledToFill()
                .frame(maxHeight: 220, alignment: .top)
        } else {
            ZStack {
                LinearGradient(
                    colors: [tab.profile.accentColor.opacity(0.45), tab.profile.accentColor.opacity(0.12)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Image(systemName: tab.isShowingStartPage ? "shield.lefthalf.filled" : "globe")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.9))
            }
        }
    }
}
