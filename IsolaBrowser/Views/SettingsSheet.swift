import SwiftUI

struct SettingsSheet: View {
    @ObservedObject var settings: PrivacySettings
    let onSettingsChanged: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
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
                    Text("Настройки хранятся локально. История, вкладки, cookie и адреса сайтов НИКОГДА не сохраняются на диск.")
                }
            }
            .navigationTitle("Приватность")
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
        .preferredColorScheme(.dark)
    }
}
