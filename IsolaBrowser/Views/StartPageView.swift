import SwiftUI

struct StartPageView: View {
    @ObservedObject var tab: BrowserTab
    let searchEngine: SearchEngine
    let accent: Color
    let bottomInset: CGFloat
    let onSubmitQuery: (String) -> Void
    let onOpenIsolationTest: () -> Void
    let onInspectProfile: () -> Void

    @State private var queryText: String = ""
    @FocusState private var isSearchFocused: Bool
    @State private var logoSpin = false

    @AppStorage(QuickLink.storageKey) private var quickLinksRaw: String = ""
    @State private var editingLink: QuickLink?

    private static let linkPalette: [Color] = [.orange, .blue, .purple, .green, .pink, .teal, .indigo, .red]

    private var quickLinks: [QuickLink] { QuickLink.decode(quickLinksRaw) }

    var body: some View {
        ZStack {
            AuroraBackground(color: tab.profile.accentColor)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 28) {
                    hero
                        .padding(.top, 56)
                        .appearAnimated()

                    searchField
                        .appearAnimated(delay: 0.08)

                    quickLinksGrid

                    isolationCard
                        .appearAnimated(delay: 0.3)

                    guarantees
                        .appearAnimated(delay: 0.38)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, bottomInset + 24)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .ignoresSafeArea(.container, edges: .bottom)
        .sheet(item: $editingLink) { link in
            QuickLinkEditor(
                link: link,
                isNew: !quickLinks.contains { $0.id == link.id },
                onSave: save
            )
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Hero

    private var hero: some View {
        VStack(spacing: 14) {
            Image(systemName: "shield.lefthalf.filled")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(
                    LinearGradient(
                        colors: [tab.profile.accentColor, tab.profile.accentColor.opacity(0.6)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .rotation3DEffect(.degrees(logoSpin ? 360 : 0), axis: (x: 0, y: 1, z: 0))
                .frame(width: 78, height: 78)
                .glassSurface(in: RoundedRectangle(cornerRadius: 24, style: .continuous), interactive: true)
                .onTapGesture {
                    Haptics.soft()
                    withAnimation(.spring(response: 0.9, dampingFraction: 0.7)) { logoSpin.toggle() }
                }

            Text("Isola")
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .foregroundStyle(.primary)

            Button {
                Haptics.tap()
                onInspectProfile()
            } label: {
                HStack(spacing: 8) {
                    PulsingDot(color: tab.profile.accentColor)
                    Text("Профиль \(tab.profile.shortCode)")
                        .font(.footnote.weight(.semibold).monospaced())
                        .contentTransition(.opacity)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .glassSurface(in: Capsule(), interactive: true)
            }
            .buttonStyle(PressScaleStyle(scale: 0.94))
            .animation(.isolaSnappy, value: tab.profile.id)

            Text("Отдельный профиль в памяти. Cookie, кэш и хранилище\nне пересекаются с другими вкладками.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    // MARK: - Search

    private var searchField: some View {
        let trimmed = queryText.trimmingCharacters(in: .whitespacesAndNewlines)
        return HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.body.weight(.semibold))
                .foregroundStyle(isSearchFocused ? accent : .secondary)
                .bounce(on: isSearchFocused)

            TextField("Поиск в \(searchEngine.rawValue) или адрес", text: $queryText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .keyboardType(.webSearch)
                .submitLabel(.go)
                .focused($isSearchFocused)
                .onSubmit(submit)

            if !trimmed.isEmpty {
                Button(action: submit) {
                    Image(systemName: "arrow.up")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Color(.systemBackground))
                        .frame(width: 34, height: 34)
                        .background(accent, in: Circle())
                }
                .buttonStyle(PressScaleStyle())
                .transition(.scale.combined(with: .opacity))
                .accessibilityLabel("Перейти")
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, 8)
        .frame(height: 54)
        .glassSurface(in: Capsule())
        .overlay(
            Capsule().strokeBorder(accent.opacity(isSearchFocused ? 0.6 : 0), lineWidth: 1.5)
        )
        .scaleEffect(isSearchFocused ? 1.02 : 1)
        .animation(.isolaSnappy, value: isSearchFocused)
        .animation(.isolaSnappy, value: trimmed.isEmpty)
    }

    private func submit() {
        let trimmed = queryText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        Haptics.tap()
        onSubmitQuery(trimmed)
    }

    // MARK: - Quick links

    private var quickLinksGrid: some View {
        let links = quickLinks
        return LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: 4),
            spacing: 18
        ) {
            ForEach(Array(links.enumerated()), id: \.element.id) { index, link in
                Button {
                    Haptics.tap()
                    onSubmitQuery(link.url)
                } label: {
                    tile(title: link.title) {
                        Text(String(link.title.prefix(1)).uppercased())
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .foregroundStyle(Self.linkPalette[link.colorIndex % Self.linkPalette.count])
                    }
                }
                .buttonStyle(PressScaleStyle(scale: 0.9))
                .contextMenu { linkMenu(link, index: index, count: links.count) }
                .transition(.scale(scale: 0.5).combined(with: .opacity))
                .appearAnimated(delay: 0.14 + Double(min(index, 8)) * 0.04)
            }

            Button {
                Haptics.tap()
                editingLink = QuickLink(title: "", url: "")
            } label: {
                tile(title: "Добавить") {
                    Image(systemName: "plus")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(PressScaleStyle(scale: 0.9))
            .accessibilityLabel("Добавить быструю ссылку")
            .appearAnimated(delay: 0.14 + Double(min(links.count, 8)) * 0.04)
        }
    }

    private func tile<Icon: View>(title: String, @ViewBuilder icon: () -> Icon) -> some View {
        VStack(spacing: 8) {
            icon()
                .frame(width: 62, height: 62)
                .glassSurface(in: RoundedRectangle(cornerRadius: 20, style: .continuous), interactive: true)
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func linkMenu(_ link: QuickLink, index: Int, count: Int) -> some View {
        Button {
            editingLink = link
        } label: {
            Label("Изменить", systemImage: "pencil")
        }
        if index > 0 {
            Button { move(link, by: -1) } label: {
                Label("Сдвинуть влево", systemImage: "arrow.left")
            }
        }
        if index < count - 1 {
            Button { move(link, by: 1) } label: {
                Label("Сдвинуть вправо", systemImage: "arrow.right")
            }
        }
        Button(role: .destructive) {
            update { links in links.removeAll { $0.id == link.id } }
        } label: {
            Label("Удалить", systemImage: "trash")
        }
    }

    private func update(_ change: (inout [QuickLink]) -> Void) {
        var links = quickLinks
        change(&links)
        Haptics.soft()
        withAnimation(.isolaSnappy) {
            quickLinksRaw = QuickLink.encode(links)
        }
    }

    private func move(_ link: QuickLink, by offset: Int) {
        update { links in
            guard let from = links.firstIndex(where: { $0.id == link.id }) else { return }
            let to = from + offset
            guard links.indices.contains(to) else { return }
            links.swapAt(from, to)
        }
    }

    private func save(_ link: QuickLink) {
        update { links in
            if let i = links.firstIndex(where: { $0.id == link.id }) {
                links[i] = link
            } else {
                links.append(link)
            }
        }
    }

    // MARK: - Isolation test

    private var isolationCard: some View {
        Button {
            Haptics.tap()
            onOpenIsolationTest()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.title3)
                    .foregroundStyle(tab.profile.accentColor)
                    .frame(width: 44, height: 44)
                    .background(tab.profile.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Проверить изоляцию")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("Тест cookie, localStorage и IndexedDB")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "arrow.right")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(.secondary)
            }
            .padding(14)
            .glassSurface(in: RoundedRectangle(cornerRadius: 22, style: .continuous), interactive: true)
        }
        .buttonStyle(PressScaleStyle(scale: 0.97))
    }

    // MARK: - Guarantees

    private var guarantees: some View {
        HStack(spacing: 8) {
            pill(icon: "memorychip", text: "Только RAM")
            pill(icon: "square.stack.3d.up.slash", text: "0 общих cookie")
            pill(icon: "clock.arrow.circlepath", text: "Без истории")
        }
    }

    private func pill(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.caption2)
            Text(text).font(.caption2.weight(.medium)).lineLimit(1)
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.primary.opacity(0.05), in: Capsule())
    }
}

/// Small status dot with a soft repeating "breathing" halo.
struct PulsingDot: View {
    let color: Color
    @State private var pulse = false

    var body: some View {
        ZStack {
            Circle()
                .fill(color.opacity(0.35))
                .frame(width: 8, height: 8)
                .scaleEffect(pulse ? 2.4 : 1)
                .opacity(pulse ? 0 : 1)
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
        }
        .frame(width: 10, height: 10)
        .onAppear {
            withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) {
                pulse = true
            }
        }
    }
}

/// Add / edit form for a start page shortcut.
private struct QuickLinkEditor: View {
    let link: QuickLink
    let isNew: Bool
    let onSave: (QuickLink) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var address = ""
    @FocusState private var focusedField: Int?

    private var normalized: String? { QuickLink.normalizedURL(address) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Адрес, например github.com", text: $address)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                        .focused($focusedField, equals: 0)
                        .submitLabel(.next)
                        .onSubmit { focusedField = 1 }
                    TextField("Название (необязательно)", text: $title)
                        .focused($focusedField, equals: 1)
                        .submitLabel(.done)
                        .onSubmit(save)
                } footer: {
                    if !address.isEmpty && normalized == nil {
                        Text("Это не похоже на адрес сайта")
                            .foregroundStyle(.orange)
                    }
                }
            }
            .navigationTitle(isNew ? "Новая ссылка" : "Изменить ссылку")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Добавить" : "Сохранить", action: save)
                        .fontWeight(.semibold)
                        .disabled(normalized == nil)
                }
            }
            .onAppear {
                title = link.title
                address = link.url
                focusedField = isNew ? 0 : nil
            }
        }
    }

    private func save() {
        guard let url = normalized else { return }
        var updated = link
        updated.url = url
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.title = trimmedTitle.isEmpty ? updated.host : trimmedTitle
        Haptics.success()
        onSave(updated)
        dismiss()
    }
}
