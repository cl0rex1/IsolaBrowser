import SwiftUI

struct TabSwitcherView: View {
    @ObservedObject var tabManager: TabManager
    @Environment(\.dismiss) private var dismiss

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                Color(red: 0.05, green: 0.06, blue: 0.10)
                    .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 8) {
                            Image(systemName: "shield.checkered")
                                .foregroundStyle(Color(red: 0.35, green: 0.78, blue: 0.98))
                            Text("Каждая вкладка использует собственный непересекающийся инкогнито-профиль в RAM.")
                                .font(.caption)
                                .foregroundStyle(Color.white.opacity(0.65))
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))

                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(tabManager.tabs) { tab in
                                TabCardView(
                                    tab: tab,
                                    isActive: tab.id == tabManager.activeTab?.id,
                                    onSelect: {
                                        tabManager.selectTab(tab.id)
                                        dismiss()
                                    },
                                    onClose: {
                                        withAnimation(.easeInOut(duration: 0.2)) {
                                            tabManager.closeTab(tab.id)
                                        }
                                    }
                                )
                            }
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Изолированные вкладки (\(tabManager.tabs.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .bottomBar) {
                    Button(role: .destructive) {
                        tabManager.burnAllTabs()
                        dismiss()
                    } label: {
                        Label("Сжечь все", systemImage: "flame.fill")
                            .foregroundStyle(Color(red: 1.0, green: 0.42, blue: 0.35))
                    }
                }

                ToolbarItem(placement: .bottomBar) {
                    Spacer()
                }

                ToolbarItem(placement: .bottomBar) {
                    Button {
                        tabManager.createIsolatedTab(activate: true)
                        dismiss()
                    } label: {
                        Label("Новый профиль", systemImage: "plus.circle.fill")
                            .fontWeight(.semibold)
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

private struct TabCardView: View {
    @ObservedObject var tab: BrowserTab
    let isActive: Bool
    let onSelect: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // Card Header with Profile Identity Pill & Close Button
            HStack(spacing: 6) {
                Circle()
                    .fill(tab.profile.accentColor)
                    .frame(width: 8, height: 8)
                Text(tab.profile.shortCode)
                    .font(.caption2.monospaced().weight(.bold))
                    .foregroundStyle(tab.profile.accentColor)

                Spacer(minLength: 4)

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color.white.opacity(0.7))
                        .frame(width: 24, height: 24)
                        .background(Color.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.06))

            // Preview area
            ZStack {
                if let snapshot = tab.snapshot, !tab.isShowingStartPage {
                    Image(uiImage: snapshot)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 136)
                        .clipped()
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: tab.isShowingStartPage ? "shield.lefthalf.filled" : "globe")
                            .font(.system(size: 28))
                            .foregroundStyle(tab.profile.accentColor.opacity(0.85))
                        Text(tab.isShowingStartPage ? "Чистый профиль" : (tab.currentURL?.host ?? ""))
                            .font(.caption2)
                            .foregroundStyle(Color.white.opacity(0.55))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 136)
                    .background(Color(red: 0.08, green: 0.10, blue: 0.15))
                }
            }

            // Footer with page title & isolated cookie count
            VStack(alignment: .leading, spacing: 3) {
                Text(tab.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text(tab.currentURL?.host ?? "RAM-контейнер")
                        .font(.caption2)
                        .foregroundStyle(Color.white.opacity(0.5))
                        .lineLimit(1)

                    Spacer(minLength: 2)

                    Text("\(tab.cookieCount) cookie")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(tab.profile.accentColor.opacity(0.9))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(red: 0.10, green: 0.12, blue: 0.18))
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    isActive ? tab.profile.accentColor : Color.white.opacity(0.12),
                    lineWidth: isActive ? 2 : 1
                )
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
    }
}
