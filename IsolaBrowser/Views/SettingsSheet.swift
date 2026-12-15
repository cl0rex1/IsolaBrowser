import SwiftUI

struct SettingsSheet: View {
    @ObservedObject var settings: PrivacySettings
    let onSettingsChanged: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        Image(systemName: "shield.lefthalf.filled")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 54, height: 54)
                            .background(
                                LinearGradient(
                                    colors: [Color(red: 0.35, green: 0.78, blue: 0.98), .purple],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                            )
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Isola").font(.title3.weight(.bold))
                            Text("Каждая вкладка — отдельный профиль")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    HStack(spacing: 10) {
                        ForEach(AppTheme.allCases) { theme in
                            themeCard(theme)
                        }
                    }
                    .padding(.vertical, 6)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
                            ForEach(AccentChoice.allCases) { choice in
                                accentSwatch(choice)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                } header: {
                    Text("Оформление")
                } footer: {
                    Text("Акцент — цвет кнопки «+» и полосы загрузки. «Цвет профиля» меняется вместе с вкладкой.")
                }

                Section {
                    Picker("Поисковая система", selection: Binding(
                        get: { settings.searchEngine },
                        set: { settings.searchEngine = $0 }
                    )) {
                        ForEach(SearchEngine.allCases) { engine in
                            Text(engine.rawValue).tag(engine)
                        }
                    }
                } header: {
                    Text("Поиск")
                }

                Section {
                    Toggle("Обход плашек «Download the app»", isOn: $settings.antiOverlayBypassEnabled)
                    Toggle("Турбо-ускорение (блокировка тяжёлой рекламы + пауза фона)", isOn: $settings.turboSpeedModeEnabled)
                } header: {
                    Text("Видео и скорость")
                } footer: {
                    Text("Удаляет навязчивые клиентские плашки поверх видео и перехватывает HLS/MP4 потоки для запуска в аппаратном нативном плеере iOS (AVPlayer). Фоновые вкладки приостанавливаются, чтобы не занимать канал.")
                }

                Section {
                    Toggle("Изолировать ссылки target=\"_blank\"", isOn: $settings.isolateBlankTargets)
                    Toggle("Блокировщик трекеров (WebKit)", isOn: $settings.trackerBlockerEnabled)
                    Toggle("Удалять трекинг-метки (utm, fbclid…)", isOn: $settings.stripTrackingParameters)
                    Toggle("Принудительный HTTPS", isOn: $settings.upgradeToHTTPS)
                    Toggle("Разрешить JavaScript", isOn: $settings.javascriptEnabled)
                } header: {
                    Text("Защита и изоляция")
                } footer: {
                    Text("Когда включена изоляция target=\"_blank\", любые ссылки, открывающиеся в новой вкладке, запускаются в абсолютно новом профиле без доступа к window.opener.")
                }

                Section {
                    Toggle("Скрывать экран в списке приложений", isOn: $settings.privacyShieldInSwitcher)
                    Toggle("Сжигать все вкладки при сворачивании", isOn: $settings.autoBurnOnBackground)
                } header: {
                    Text("Защита при сворачивании")
                } footer: {
                    Text("Настройки и ваши быстрые ссылки хранятся только на устройстве. История, вкладки, cookie и посещённые адреса НИКОГДА не сохраняются на диск.")
                }
            }
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") {
                        onSettingsChanged()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onDisappear {
                onSettingsChanged()
            }
        }
    }

    private func accentSwatch(_ choice: AccentChoice) -> some View {
        let selected = settings.accentRaw == choice.rawValue
        return Button {
            Haptics.tap()
            withAnimation(.isolaBouncy) { settings.accentRaw = choice.rawValue }
        } label: {
            VStack(spacing: 6) {
                Group {
                    if let color = choice.color {
                        Circle().fill(color)
                    } else {
                        Circle().fill(AngularGradient(
                            colors: [.cyan, .purple, .pink, .orange, .mint, .cyan],
                            center: .center
                        ))
                    }
                }
                .frame(width: 32, height: 32)
                .overlay {
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.caption.weight(.heavy))
                            .foregroundStyle(choice == .mono ? Color(.systemBackground) : .white)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .padding(3)
                .overlay(Circle().strokeBorder(selected ? Color.primary.opacity(0.6) : .clear, lineWidth: 2))
                .scaleEffect(selected ? 1.08 : 1)

                Text(choice.rawValue)
                    .font(.caption2)
                    .foregroundStyle(selected ? Color.primary : Color.secondary)
            }
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func themeCard(_ theme: AppTheme) -> some View {
        let selected = settings.themeRaw == theme.rawValue
        return Button {
            Haptics.tap()
            withAnimation(.isolaSnappy) { settings.themeRaw = theme.rawValue }
        } label: {
            VStack(spacing: 8) {
                ZStack {
                    switch theme {
                    case .light:
                        Color.white
                    case .dark:
                        Color(white: 0.1)
                    case .system:
                        HStack(spacing: 0) { Color.white; Color(white: 0.1) }
                    }
                    VStack(spacing: 4) {
                        Spacer()
                        Capsule()
                            .fill(Color.gray.opacity(0.45))
                            .frame(width: 38, height: 7)
                        Capsule()
                            .fill(Color.gray.opacity(0.3))
                            .frame(width: 26, height: 5)
                    }
                    .padding(.bottom, 8)
                }
                .frame(height: 74)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.12), lineWidth: selected ? 2.5 : 1)
                )
                .scaleEffect(selected ? 1 : 0.95)

                Text(theme.rawValue)
                    .font(.caption.weight(selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Color.primary : Color.secondary)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(PressScaleStyle(scale: 0.94))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
