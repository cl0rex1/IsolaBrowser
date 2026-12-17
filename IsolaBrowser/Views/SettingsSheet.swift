import SwiftUI

struct SettingsSheet: View {
    @ObservedObject var settings: PrivacySettings
    @ObservedObject private var translationCache = TranslationCache.shared
    let onSettingsChanged: () -> Void
    var onOpenURL: (URL) -> Void = { _ in }

    @Environment(\.dismiss) private var dismiss
    @AppStorage(SearchEngine.customTemplateKey) private var customSearchTemplate: String = ""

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
                    NavigationLink { appearancePage } label: {
                        row("Оформление", icon: "paintbrush.fill", color: .pink, value: settings.theme.rawValue)
                    }
                    NavigationLink { searchPage } label: {
                        row("Поиск", icon: "magnifyingglass", color: .blue, value: settings.searchEngine.rawValue)
                    }
                    NavigationLink { translationPage } label: {
                        row(
                            "Перевод",
                            icon: "character.bubble.fill",
                            color: .indigo,
                            value: settings.autoTranslate ? "Авто" : TranslationLanguages.name(for: settings.translationTarget)
                        )
                    }
                    NavigationLink { proxyPage } label: {
                        row("VPN и прокси", icon: "network.badge.shield.half.filled", color: .green, value: settings.isProxyActive ? "Вкл." : "Выкл.")
                    }
                }

                Section {
                    NavigationLink { pagesPage } label: {
                        row("Страницы и видео", icon: "doc.richtext.fill", color: .orange, value: "\(settings.pageZoomPercent)%")
                    }
                    NavigationLink { privacyPage } label: {
                        row("Приватность и защита", icon: "hand.raised.fill", color: .teal, value: nil)
                    }
                } footer: {
                    Text("Настройки и ваши быстрые ссылки хранятся только на устройстве. История, вкладки, cookie и посещённые адреса никогда не сохраняются на диск.")
                }
            }
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .onDisappear {
            onSettingsChanged()
        }
    }

    private func row(_ title: String, icon: String, color: Color, value: String?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(color, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(title)
            Spacer()
            if let value {
                Text(value)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    // MARK: - Pages

    private var appearancePage: some View {
        Form {
            Section {
                HStack(spacing: 10) {
                    ForEach(AppTheme.allCases) { theme in
                        themeCard(theme)
                    }
                }
                .padding(.vertical, 6)
            } header: {
                Text("Тема")
            }

            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(AccentChoice.allCases) { choice in
                            accentSwatch(choice)
                        }
                    }
                    .padding(.vertical, 6)
                }
            } header: {
                Text("Акцент")
            } footer: {
                Text("Цвет кнопки «+» и полосы загрузки. «Цвет профиля» меняется вместе с вкладкой.")
            }
        }
        .navigationTitle("Оформление")
    }

    private var searchPage: some View {
        Form {
            Section {
                ForEach(SearchEngine.allCases) { engine in
                    Button {
                        Haptics.tap()
                        withAnimation(.isolaSnappy) { settings.searchEngine = engine }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(engine.rawValue).foregroundStyle(.primary)
                                Text(engine.note).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if settings.searchEngine == engine {
                                Image(systemName: "checkmark")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                                    .transition(.scale.combined(with: .opacity))
                            }
                        }
                        .contentShape(Rectangle())
                    }
                }
            } header: {
                Text("Поисковая система")
            }

            if settings.searchEngine == .custom {
                Section {
                    TextField("https://example.com/search?q=%s", text: $customSearchTemplate)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                } header: {
                    Text("Адрес своей поисковой системы")
                } footer: {
                    if customSearchTemplate.isEmpty || SearchEngine.isValidTemplate(customSearchTemplate) {
                        Text("%s заменится на запрос. Пока адрес не задан, используется DuckDuckGo.")
                    } else {
                        Text("Нужен адрес http(s) с %s на месте запроса.")
                            .foregroundStyle(.orange)
                    }
                }
            }
        }
        .navigationTitle("Поиск")
    }

    private var translationPage: some View {
        Form {
            Section {
                Picker("Переводить на", selection: $settings.translationTarget) {
                    ForEach(TranslationLanguages.codes, id: \.self) { code in
                        Text(TranslationLanguages.name(for: code)).tag(code)
                    }
                }
                Toggle("Автоперевод страниц", isOn: $settings.autoTranslate)
                Toggle("Предлагать перевод", isOn: $settings.offerTranslation)
                    .disabled(settings.autoTranslate)
            } footer: {
                Text("Автоперевод сразу переводит страницы на другом языке. Иначе сверху появится плашка «Перевести страницу?». Перевод идёт прямо на странице: сайт, вход в аккаунт и адрес не меняются.")
            }

            Section {
                Toggle("Запоминать переводы", isOn: $settings.rememberTranslations)
                    .onChange(of: settings.rememberTranslations) { remember in
                        if !remember { translationCache.forgetOnDisk() }
                    }
                Button(role: .destructive) {
                    Haptics.warning()
                    translationCache.clear()
                } label: {
                    HStack {
                        Text("Очистить сохранённые переводы")
                        Spacer()
                        Text("\(translationCache.count)")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                .disabled(translationCache.count == 0)
            } header: {
                Text("Память переводов")
            } footer: {
                Text("Уже переведённые фразы берутся из памяти: страницы переводятся мгновенно и не отправляются в переводчик повторно. Память хранится зашифрованной на iPhone и не стирается кнопкой «Сжечь всё» — только кнопкой выше. Если выключить запоминание, переводы живут только до закрытия приложения.")
            }

            Section {
                Picker("Переводчик", selection: $settings.translationEngineRaw) {
                    ForEach(TranslationEngine.allCases) { engine in
                        Text(engine.rawValue).tag(engine.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(!TranslationEngine.onDeviceAvailable)
            } header: {
                Text("Переводчик")
            } footer: {
                if !TranslationEngine.onDeviceAvailable {
                    Text("Перевод на устройстве доступен с iOS 18. Сейчас используется Google: текст страницы отправляется в Google без cookie и данных вкладки.")
                } else if settings.translationEngine == .onDevice {
                    Text("Перевод на устройстве: текст не покидает iPhone. При первом переводе iOS предложит скачать язык.")
                } else {
                    Text("Google: быстрее и знает больше языков, но текст страницы отправляется в Google (без cookie и данных вкладки).")
                }
            }
        }
        .navigationTitle("Перевод")
    }

    private var proxyPage: some View {
        Form {
            Section {
                Toggle("Прокси для браузера", isOn: $settings.proxyEnabled)
                    .disabled(!Self.proxySupported)
            } footer: {
                if Self.proxySupported {
                    Text("Весь трафик вкладок пойдёт через ваш сервер. Подойдёт свой VPS, Shadowsocks/V2Ray-клиент с локальным SOCKS5 или любой HTTP/SOCKS5-прокси.")
                } else {
                    Text("Прокси для браузера работает с iOS 17.")
                }
            }

            if settings.proxyEnabled && Self.proxySupported {
                Section {
                    Picker("Тип", selection: $settings.proxyKindRaw) {
                        ForEach(ProxyKind.allCases) { Text($0.rawValue).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    TextField("Сервер, например 203.0.113.5", text: $settings.proxyHost)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                    TextField("Порт", value: $settings.proxyPort, format: .number.grouping(.never))
                        .keyboardType(.numberPad)
                } header: {
                    Text("Сервер")
                } footer: {
                    if !settings.isProxyActive {
                        Text("Укажите сервер и порт (1–65535) — пока они не заданы, прокси не работает.")
                            .foregroundStyle(.orange)
                    } else if !settings.proxyKind.encryptsProxyLogin {
                        Text("HTTP и SOCKS5 передают логин прокси без шифрования. Сайты по HTTPS остаются зашифрованными. Если сервер умеет TLS, выберите HTTPS.")
                            .foregroundStyle(.orange)
                    }
                }

                Section {
                    TextField("Логин", text: $settings.proxyUsername)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                        .textContentType(.username)
                    SecureField("Пароль", text: Binding(
                        get: { settings.proxyPassword },
                        set: { settings.proxyPassword = $0 }
                    ))
                    .textContentType(.password)
                } header: {
                    Text("Вход (если нужен)")
                } footer: {
                    Text("Пароль хранится в связке ключей iOS.")
                }

                Section {
                    Toggle("Блокировать без прокси", isOn: $settings.proxyStrict)
                    Button {
                        onSettingsChanged()
                        onOpenURL(URL(string: "https://1.1.1.1/cdn-cgi/trace")!)
                    } label: {
                        Label("Проверить мой IP", systemImage: "checkmark.shield")
                    }
                } footer: {
                    Text("Если прокси недоступен, страницы не откроются, а не пойдут напрямую с вашего IP.")
                }
            }

            Section {
                Button {
                    onOpenURL(URL(string: "https://one.one.one.one/")!)
                } label: {
                    Label("Настроить 1.1.1.1 / WARP", systemImage: "arrow.up.right.square")
                }
            } header: {
                Text("Для всего телефона")
            } footer: {
                Text("Встроить настоящий VPN или WARP нельзя: iOS даёт это только приложениям с платным аккаунтом разработчика Apple, а через SideStore такое разрешение не установить. Бесплатное приложение 1.1.1.1 от Cloudflare включает зашифрованный DNS и WARP для всего iPhone.")
            }
        }
        .navigationTitle("VPN и прокси")
        .animation(.isolaSnappy, value: settings.proxyEnabled)
    }

    private static var proxySupported: Bool {
        if #available(iOS 17.0, *) { return true }
        return false
    }

    private var pagesPage: some View {
        Form {
            Section {
                Stepper(value: $settings.pageZoomPercent, in: 50...200, step: 10) {
                    HStack {
                        Text("Масштаб страниц")
                        Spacer()
                        Text("\(settings.pageZoomPercent)%")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .contentTransition(.numericText())
                            .animation(.isolaSnappy, value: settings.pageZoomPercent)
                    }
                }
                Toggle("Всегда версия для ПК", isOn: $settings.alwaysDesktopMode)
            } header: {
                Text("Страницы")
            } footer: {
                Text("«Версия для ПК» применяется к новым вкладкам.")
            }

            Section {
                Toggle("Обход плашек «Скачайте приложение»", isOn: $settings.antiOverlayBypassEnabled)
                Toggle("Турбо-режим", isOn: $settings.turboSpeedModeEnabled)
            } header: {
                Text("Видео и скорость")
            } footer: {
                Text("Убирает плашки поверх видео и находит потоки HLS/MP4 для нативного плеера. Турбо-режим блокирует тяжёлую рекламу и ставит фоновые вкладки на паузу.")
            }
        }
        .navigationTitle("Страницы и видео")
    }

    private var privacyPage: some View {
        Form {
            Section {
                Toggle("Только HTTPS", isOn: $settings.httpsOnlyMode)
                Toggle("Блокировка Face ID / код-пароль", isOn: $settings.appLockEnabled)
                Toggle("Запретить сторонние клавиатуры", isOn: $settings.blockThirdPartyKeyboards)
            } header: {
                Text("Безопасность")
            } footer: {
                Text("«Только HTTPS» сначала пробует защищённую версию сайта и спрашивает перед открытием небезопасной. Блокировка закрывает браузер при сворачивании. Сторонние клавиатуры с «полным доступом» могут видеть всё, что вы вводите, — запрет действует после перезапуска приложения.")
            }

            Section {
                Toggle("Изолировать ссылки target=\"_blank\"", isOn: $settings.isolateBlankTargets)
                Toggle("Блокировщик трекеров", isOn: $settings.trackerBlockerEnabled)
                Toggle("Удалять трекинг-метки (utm, fbclid…)", isOn: $settings.stripTrackingParameters)
                Toggle("Принудительный HTTPS", isOn: $settings.upgradeToHTTPS)
                Toggle("Разрешить JavaScript", isOn: $settings.javascriptEnabled)
            } header: {
                Text("Защита и изоляция")
            } footer: {
                Text("Ссылки, которые открываются в новой вкладке, получают отдельный профиль без доступа к window.opener.")
            }

            Section {
                Toggle("Блокировать cookie по имени", isOn: $settings.cookieBlockEnabled)
                if settings.cookieBlockEnabled {
                    TextEditor(text: $settings.cookieBlockRulesText)
                        .font(.footnote.monospaced())
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .frame(minHeight: 110)
                }
            } header: {
                Text("Блокировка cookie")
            } footer: {
                Text("По одному правилу в строке: «имя» — на всех сайтах, «имя@сайт.ru» — только на этом сайте и его поддоменах. Строки с # — комментарии. Такие cookie удаляются сразу после установки, включая HttpOnly, и не уходят на сервер при переходах. Добавить правило можно и в «Профиль» → меню у нужной cookie.")
            }

            Section {
                Toggle("Скрывать экран в списке приложений", isOn: $settings.privacyShieldInSwitcher)
                Toggle("Сжигать все вкладки при сворачивании", isOn: $settings.autoBurnOnBackground)
            } header: {
                Text("При сворачивании")
            }
        }
        .navigationTitle("Приватность")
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
