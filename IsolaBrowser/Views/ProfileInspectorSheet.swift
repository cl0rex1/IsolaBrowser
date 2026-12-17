import SwiftUI

/// Live inspector proving that this tab uses its own non-persistent WKWebsiteDataStore
/// completely isolated from all other open tabs.
struct ProfileInspectorSheet: View {
    @ObservedObject var tab: BrowserTab
    let onResetProfile: () -> Void
    let onOpenIsolationTest: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var report: TabSandboxReport?
    @State private var isLoadingReport = true
    @State private var refreshTurns = 0
    @State private var cleared = 0
    @State private var siteCleared = 0
    @AppStorage(CookieBlockRule.storageKey) private var blockRulesText = CookieBlockRule.defaultRulesText
    @AppStorage(CookieBlockRule.enabledKey) private var blockEnabled = true

    private var blockRules: [CookieBlockRule] { CookieBlockRule.parse(blockRulesText) }

    private var color: Color { tab.profile.accentColor }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    heroCard.appearAnimated()
                    stats.appearAnimated(delay: 0.06)
                    actions.appearAnimated(delay: 0.12)
                    cookiesSection.appearAnimated(delay: 0.18)
                    domainsSection.appearAnimated(delay: 0.24)
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Профиль")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        Haptics.tap()
                        refreshTurns += 1
                        Task { await reloadReport() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .rotationEffect(.degrees(Double(refreshTurns) * 360))
                            .animation(.spring(response: 0.7, dampingFraction: 0.75), value: refreshTurns)
                    }
                    .accessibilityLabel("Обновить")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .task { await reloadReport() }
        }
        .presentationDragIndicator(.visible)
    }

    // MARK: - Hero

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "shield.lefthalf.filled")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(Color.white.opacity(0.2), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                Spacer()
                HStack(spacing: 6) {
                    PulsingDot(color: .white)
                    Text("Активен")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.18), in: Capsule())
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(tab.profile.shortCode)
                    .font(.system(size: 36, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
                    .contentTransition(.opacity)
                Text("Создан в \(tab.profile.createdAt.formatted(date: .omitted, time: .shortened)) · живёт только в памяти")
                    .font(.footnote)
                    .foregroundStyle(Color.white.opacity(0.8))
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                colors: [color, color.opacity(0.65)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 28, style: .continuous)
        )
        .shadow(color: color.opacity(0.35), radius: 18, y: 8)
        .animation(.isolaSnappy, value: tab.profile.id)
    }

    // MARK: - Stats

    private var stats: some View {
        HStack(spacing: 10) {
            statTile(value: "\(report?.cookies.count ?? 0)", label: "Cookie", icon: "circle.hexagongrid.fill")
            statTile(value: "\(report?.dataRecordDomains.count ?? 0)", label: "Доменов", icon: "internaldrive.fill")
            statTile(
                value: report?.isPersistent == false ? "RAM" : "…",
                label: "Хранилище",
                icon: "memorychip.fill"
            )
        }
    }

    private func statTile(value: String, label: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(color)
            Text(value)
                .font(.system(size: 24, weight: .bold, design: .rounded).monospacedDigit())
                .contentTransition(.numericText())
                .animation(.isolaBouncy, value: value)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .redacted(reason: isLoadingReport && report == nil ? .placeholder : [])
    }

    // MARK: - Actions

    private var actions: some View {
        VStack(spacing: 0) {
            actionRow("Новый чистый профиль", subtitle: "Перезапустит страницу с нуля", icon: "arrow.triangle.2.circlepath", tint: color) {
                Haptics.rigid()
                onResetProfile()
                dismiss()
            }
            if let host = tab.currentURL?.host, !tab.isShowingStartPage {
                Divider().padding(.leading, 60)
                actionRow("Очистить данные сайта", subtitle: "\(host): cookie, localStorage, IndexedDB", icon: "eraser", tint: .pink, bounceValue: siteCleared) {
                    Haptics.success()
                    siteCleared += 1
                    Task {
                        await tab.clearCurrentSiteData()
                        await reloadReport()
                    }
                }
            }
            Divider().padding(.leading, 60)
            actionRow("Очистить данные вкладки", subtitle: "Cookie и кэш только этого профиля", icon: "trash", tint: .orange, bounceValue: cleared) {
                Haptics.success()
                cleared += 1
                Task {
                    await tab.clearThisTabDataOnly()
                    await reloadReport()
                }
            }
            Divider().padding(.leading, 60)
            actionRow("Тест изоляции", subtitle: "Проверить, что данные не утекают", icon: "checkmark.seal", tint: .green) {
                Haptics.tap()
                onOpenIsolationTest()
                dismiss()
            }
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func actionRow(
        _ title: String,
        subtitle: String,
        icon: String,
        tint: Color,
        bounceValue: Int = 0,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(tint)
                    .bounce(on: bounceValue)
                    .frame(width: 34, height: 34)
                    .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle(scale: 0.97))
    }

    // MARK: - Cookies & domains

    private var cookiesSection: some View {
        section(title: "Cookie этой вкладки", count: report?.cookies.count ?? 0) {
            if isLoadingReport && report == nil {
                ProgressView().frame(maxWidth: .infinity).padding()
            } else if let cookies = report?.cookies, !cookies.isEmpty {
                ForEach(Array(cookies.enumerated()), id: \.offset) { _, cookie in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(cookie.name)
                                    .font(.subheadline.monospaced().weight(.semibold))
                                    .lineLimit(1)
                                Spacer()
                                if isBlocked(cookie) { tag("Блок", color: .red) }
                                if cookie.isSecure { tag("Secure", color: .green) }
                                if cookie.isHTTPOnly { tag("HttpOnly", color: .blue) }
                            }
                            Text(cookie.domain + cookie.path)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        cookieMenu(cookie)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            } else {
                emptyRow("Здесь пока пусто — cookie нет", icon: "sparkles")
            }
        }
    }

    private func cookieMenu(_ cookie: HTTPCookie) -> some View {
        Menu {
            Button(role: .destructive) {
                Haptics.tap()
                Task {
                    await tab.deleteCookie(cookie)
                    await reloadReport()
                }
            } label: {
                Label("Удалить", systemImage: "trash")
            }
            if !isBlocked(cookie) {
                Button {
                    block(cookie, domain: siteDomain(of: cookie))
                } label: {
                    Label("Блокировать на этом сайте", systemImage: "hand.raised")
                }
                Button {
                    block(cookie, domain: nil)
                } label: {
                    Label("Блокировать везде", systemImage: "hand.raised.fill")
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.body)
                .foregroundStyle(.secondary)
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Действия с cookie \(cookie.name)")
    }

    private func isBlocked(_ cookie: HTTPCookie) -> Bool {
        blockEnabled && blockRules.contains { $0.matches(name: cookie.name, domain: cookie.domain) }
    }

    private func siteDomain(of cookie: HTTPCookie) -> String {
        cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
    }

    /// Adds a rule and deletes the cookie right away; future attempts to set it are dropped too.
    private func block(_ cookie: HTTPCookie, domain: String?) {
        Haptics.success()
        let rule = CookieBlockRule(name: cookie.name, domain: domain)
        let trimmed = blockRulesText.trimmingCharacters(in: .whitespacesAndNewlines)
        blockRulesText = trimmed.isEmpty ? rule.line : trimmed + "\n" + rule.line
        blockEnabled = true
        Task {
            await tab.purgeBlockedCookies()
            await reloadReport()
        }
    }

    private var domainsSection: some View {
        section(title: "Домены в хранилище", count: report?.dataRecordDomains.count ?? 0) {
            if let domains = report?.dataRecordDomains, !domains.isEmpty {
                ForEach(domains, id: \.self) { domain in
                    Label(domain, systemImage: "globe")
                        .font(.subheadline)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                emptyRow("Нет localStorage, IndexedDB и кэша", icon: "tray")
            }
        }
    }

    private func section<Content: View>(title: String, count: Int, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Text("\(count)")
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
            }
            .padding(.horizontal, 6)

            VStack(spacing: 0) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .animation(.isolaSnappy, value: count)
    }

    private func emptyRow(_ text: String, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(.tertiary)
            Text(text).font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity)
    }

    private func reloadReport() async {
        isLoadingReport = true
        let fresh = await tab.inspectSandbox()
        withAnimation(.isolaSnappy) {
            report = fresh
            isLoadingReport = false
        }
    }

    private func tag(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }
}
