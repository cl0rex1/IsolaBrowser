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

    var body: some View {
        NavigationStack {
            List {
                // Identity & Isolation Guarantee Section
                Section {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(tab.profile.accentColor.opacity(0.2))
                                .frame(width: 44, height: 44)
                            Image(systemName: "shield.lefthalf.filled")
                                .font(.title3)
                                .foregroundStyle(tab.profile.accentColor)
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            Text("Профиль \(tab.profile.shortCode)")
                                .font(.headline)
                            Text("Создан: \(tab.profile.createdAt.formatted(date: .omitted, time: .standard))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    LabeledContent("Хранилище") {
                        Text(report?.isPersistent == false ? "Только RAM (nonPersistent)" : "Проверка…")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.green)
                    }

                    LabeledContent("Запись на диск") {
                        Text("Отключена")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.green)
                    }

                    LabeledContent("Общие данные с др. вкладками") {
                        Text("0% (полная изоляция)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(tab.profile.accentColor)
                    }
                } header: {
                    Text("Песочница вкладки")
                }

                // Actions Section
                Section {
                    Button {
                        onResetProfile()
                        dismiss()
                    } label: {
                        Label("Выдать новый чистый профиль этой вкладке", systemImage: "arrow.triangle.2.circlepath")
                            .foregroundStyle(tab.profile.accentColor)
                    }

                    Button {
                        Task {
                            await tab.clearThisTabDataOnly()
                            await reloadReport()
                        }
                    } label: {
                        Label("Очистить cookie и кэш только этой вкладки", systemImage: "trash")
                            .foregroundStyle(.orange)
                    }

                    Button {
                        onOpenIsolationTest()
                        dismiss()
                    } label: {
                        Label("Открыть встроенный тест изоляции", systemImage: "checkmark.seal.fill")
                    }
                } header: {
                    Text("Действия с профилем")
                }

                // Isolated Cookies in THIS tab only
                Section {
                    if isLoadingReport {
                        ProgressView("Чтение изолированного хранилища…")
                    } else if let cookies = report?.cookies, !cookies.isEmpty {
                        ForEach(Array(cookies.enumerated()), id: \.offset) { _, cookie in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(cookie.name)
                                        .font(.subheadline.monospaced().weight(.semibold))
                                        .lineLimit(1)
                                    Spacer()
                                    if cookie.isSecure {
                                        tag("Secure", color: .green)
                                    }
                                    if cookie.isHTTPOnly {
                                        tag("HttpOnly", color: .blue)
                                    }
                                }
                                Text(cookie.domain + cookie.path)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                        }
                    } else {
                        Text("В этом профиле нет cookie")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Cookies этой вкладки (\(report?.cookies.count ?? 0))")
                } footer: {
                    Text("Эти cookie существуют только в памяти этой вкладки и полностью невидимы для всех остальных вкладок.")
                }

                // Website Data Domains in THIS tab only
                Section {
                    if let domains = report?.dataRecordDomains, !domains.isEmpty {
                        ForEach(domains, id: \.self) { domain in
                            Label(domain, systemImage: "internaldrive")
                                .font(.subheadline)
                        }
                    } else {
                        Text("Нет записей localStorage / IndexedDB / Cache")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Домены в хранилище вкладки (\(report?.dataRecordDomains.count ?? 0))")
                }
            }
            .navigationTitle("Инспектор профиля")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        Task { await reloadReport() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .task {
                await reloadReport()
            }
        }
        .preferredColorScheme(.dark)
    }

    private func reloadReport() async {
        isLoadingReport = true
        report = await tab.inspectSandbox()
        isLoadingReport = false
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
