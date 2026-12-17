import Foundation
import NaturalLanguage
import SwiftUI
import WebKit
#if canImport(Translation)
import Translation
#endif

/// In-place page translation: the page script collects visible text nodes and sends them in
/// batches; this class translates them (Google or Apple's on-device engine) and the script swaps
/// the text back in. The site, its URL, logins and scripts stay untouched, and new text that
/// appears while scrolling is translated too. "Show original" restores every node.
@MainActor
final class PageTranslator {
    enum TranslatorError: LocalizedError {
        case badResponse
        case onDeviceUnavailable
        case onDeviceTimeout

        var errorDescription: String? {
            switch self {
            case .badResponse: return "Сервис перевода не ответил"
            case .onDeviceUnavailable: return "Перевод на устройстве недоступен"
            case .onDeviceTimeout: return "нет ответа"
            }
        }
    }

    let settings: PrivacySettings
    let onDevice = OnDeviceTranslationBridge()
    /// Shows a short notice to the user (wired to the app toast).
    var onNotice: ((String) -> Void)?
    /// Set once the on-device engine fails in this run; later batches go straight to Google.
    private var onDeviceFailed = false

    /// Translation requests never carry the tab's cookies or identity.
    private let session = URLSession(configuration: .ephemeral)

    init(settings: PrivacySettings) {
        self.settings = settings
    }

    var targetLanguage: String { settings.translationTarget }

    /// `source` is the page language detected on the device; nil lets the engine guess.
    /// Texts translated before (same target language) come from the cache and aren't sent again.
    func translate(_ texts: [String], source: String?) async throws -> [String] {
        guard !texts.isEmpty else { return [] }
        let cache = TranslationCache.shared
        let target = targetLanguage
        var results = texts.map { cache.lookup($0, target: target) }
        let missing = results.indices.filter { results[$0] == nil }
        guard !missing.isEmpty else { return results.map { $0 ?? "" } }

        let missingTexts = missing.map { texts[$0] }
        let fresh = try await translateUncached(missingTexts, source: source)
        guard fresh.count == missingTexts.count else { return fresh }
        for (offset, index) in missing.enumerated() {
            results[index] = fresh[offset]
        }
        cache.store(Array(zip(missingTexts, fresh)), target: target)
        return results.map { $0 ?? "" }
    }

    private func translateUncached(_ texts: [String], source: String?) async throws -> [String] {
        if settings.translationEngine == .onDevice, !onDeviceFailed {
            do {
                return try await onDevice.translate(texts, source: source, target: targetLanguage)
            } catch {
                if Task.isCancelled { throw error }
                // Language pack declined / unsupported pair / engine hung: fall back so the page
                // still gets translated, and say so once.
                onDeviceFailed = true
                onNotice?("Перевод на устройстве недоступен (\(error.localizedDescription)) — перевожу через Google")
            }
        }
        return try await translateWithGoogle(texts, target: targetLanguage)
    }

    /// Settings changed: give the on-device engine another chance.
    func resetEngineState() {
        onDeviceFailed = false
    }

    // MARK: - Google

    private func translateWithGoogle(_ texts: [String], target: String) async throws -> [String] {
        if let batch = try? await googleBatch(texts, target: target) {
            return batch
        }
        // Fallback: one request per text, six at a time.
        var results = texts
        let session = self.session
        for chunkStart in stride(from: 0, to: texts.count, by: 6) {
            let indices = Array(chunkStart..<min(chunkStart + 6, texts.count))
            try await withThrowingTaskGroup(of: (Int, String).self) { group in
                for index in indices {
                    let text = texts[index]
                    group.addTask {
                        let translated = try await Self.googleSingle(text, target: target, session: session)
                        return (index, translated)
                    }
                }
                for try await (index, translated) in group {
                    results[index] = translated
                }
            }
        }
        return results
    }

    private func googleBatch(_ texts: [String], target: String) async throws -> [String] {
        var components = URLComponents(string: "https://translate.googleapis.com/translate_a/t")!
        components.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: target),
            URLQueryItem(name: "format", value: "text")
        ]
        var body = URLComponents()
        body.queryItems = texts.map { URLQueryItem(name: "q", value: $0) }
        var request = URLRequest(url: components.url!)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/x-www-form-urlencoded;charset=UTF-8", forHTTPHeaderField: "Content-Type")
        // URLComponents leaves "+" unescaped, which a form body would read as a space.
        request.httpBody = (body.percentEncodedQuery ?? "")
            .replacingOccurrences(of: "+", with: "%2B")
            .data(using: .utf8)

        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let parsed = Self.parseBatchResponse(data, expected: texts.count) else {
            throw TranslatorError.badResponse
        }
        return parsed.map(Self.decodeEntities)
    }

    nonisolated private static func googleSingle(_ text: String, target: String, session: URLSession) async throws -> String {
        var components = URLComponents(string: "https://translate.googleapis.com/translate_a/single")!
        components.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: target),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "q", value: text)
        ]
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 20
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let translated = parseSingleResponse(data) else {
            throw TranslatorError.badResponse
        }
        return translated
    }

    /// `translate_a/t` answers `[["перевод","en"], …]`, `["перевод", …]` or, for one text, `["перевод","en"]`.
    nonisolated static func parseBatchResponse(_ data: Data, expected: Int) -> [String]? {
        guard let json = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return nil
        }
        if expected == 1, let single = json as? String { return [single] }
        guard let array = json as? [Any] else { return nil }
        let items: [String?] = array.map { ($0 as? String) ?? (($0 as? [Any])?.first as? String) }
        if items.count == expected, items.allSatisfy({ $0 != nil }) {
            return items.compactMap { $0 }
        }
        if expected == 1, let first = items.first, let text = first {
            return [text]
        }
        return nil
    }

    /// `translate_a/single` answers `[[["Привет","Hello",…],["мир","world",…]], …]`.
    nonisolated static func parseSingleResponse(_ data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [Any],
              let sentences = json.first as? [Any] else {
            return nil
        }
        let parts = sentences.compactMap { ($0 as? [Any])?.first as? String }
        return parts.isEmpty ? nil : parts.joined()
    }

    nonisolated static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        return text
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    // MARK: - Language detection

    /// Two-letter code of the page's language: text sample first, `<html lang>` as fallback.
    nonisolated static func detectLanguage(sample: String, htmlLang: String) -> String? {
        let trimmed = sample.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count >= 40 {
            let recognizer = NLLanguageRecognizer()
            recognizer.processString(String(trimmed.prefix(1500)))
            if let language = recognizer.dominantLanguage, language != .undetermined {
                return String(language.rawValue.prefix(2)).lowercased()
            }
        }
        let lang = htmlLang.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return lang.count >= 2 ? String(lang.prefix(2)) : nil
    }

    nonisolated static func isSameLanguage(_ a: String, _ b: String) -> Bool {
        a.prefix(2).lowercased() == b.prefix(2).lowercased()
    }
}

// MARK: - Cache

/// Remembers translations, so revisited pages and repeated parts (menus, footers) translate
/// instantly and aren't sent to a translator again. Kept in memory; written to a protected file
/// in Application Support while "Запоминать переводы" is on. Survives "Сжечь всё" on purpose;
/// only the settings button clears it.
@MainActor
final class TranslationCache: ObservableObject {
    static let shared = TranslationCache()
    static let persistKey = "isola.translate.cache"

    @Published private(set) var count = 0
    private var entries: [String: String] = [:]
    private var order: [String] = []
    private let limit: Int
    private let fileURL: URL
    private var saveTask: Task<Void, Never>?

    init(
        fileURL: URL = TranslationCache.defaultFileURL,
        limit: Int = 20_000
    ) {
        self.fileURL = fileURL
        self.limit = limit
        if Self.persists { load() }
    }

    /// Application Support, not Caches: iOS may purge Caches when storage runs low.
    nonisolated static var defaultFileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var url = dir.appendingPathComponent("isola-translations.json")
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        return url
    }

    static var persists: Bool {
        UserDefaults.standard.object(forKey: persistKey) as? Bool ?? true
    }

    private static func key(_ text: String, _ target: String) -> String {
        target + "\u{1F}" + text
    }

    func lookup(_ text: String, target: String) -> String? {
        entries[Self.key(text, target)]
    }

    func store(_ pairs: [(String, String)], target: String) {
        for (text, translated) in pairs {
            let key = Self.key(text, target)
            if entries.updateValue(translated, forKey: key) == nil {
                order.append(key)
            }
        }
        // ponytail: oldest-first eviction by insertion order (not LRU); fine at this size.
        if order.count > limit {
            let overflow = order.count - limit
            order.prefix(overflow).forEach { entries.removeValue(forKey: $0) }
            order.removeFirst(overflow)
        }
        count = entries.count
        scheduleSave()
    }

    func clear() {
        saveTask?.cancel()
        entries.removeAll()
        order.removeAll()
        count = 0
        try? FileManager.default.removeItem(at: fileURL)
    }

    /// "Запоминать переводы" turned off: keep this session's memory, drop the file.
    func forgetOnDisk() {
        saveTask?.cancel()
        try? FileManager.default.removeItem(at: fileURL)
    }

    private func scheduleSave() {
        guard Self.persists else { return }
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard let self, !Task.isCancelled, Self.persists else { return }
            let rows = self.order.compactMap { key in self.entries[key].map { [key, $0] } }
            guard let data = try? JSONSerialization.data(withJSONObject: rows) else { return }
            // Encrypted by iOS while the phone is locked.
            try? data.write(to: self.fileURL, options: [.atomic, .completeFileProtection])
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let rows = try? JSONSerialization.jsonObject(with: data) as? [[String]] else { return }
        for row in rows where row.count == 2 && entries[row[0]] == nil {
            entries[row[0]] = row[1]
            order.append(row[0])
        }
        count = entries.count
    }
}

// MARK: - Apple on-device engine

/// Hands batches to a long-lived `TranslationSession` that lives inside a SwiftUI
/// `.translationTask` (see `onDeviceTranslationHost`). iOS shows its own prompt to
/// download a language the first time it's needed.
@MainActor
final class OnDeviceTranslationBridge: ObservableObject {
    final class Job {
        let texts: [String]
        private var continuation: CheckedContinuation<[String], Error>?

        init(texts: [String], continuation: CheckedContinuation<[String], Error>) {
            self.texts = texts
            self.continuation = continuation
        }

        /// First call wins: the session's answer and the timeout race for it.
        @MainActor func finish(_ result: Result<[String], Error>) {
            continuation?.resume(with: result)
            continuation = nil
        }
    }

    struct LanguagePair: Equatable {
        let source: String?
        let target: String
    }

    /// Changing this restarts the session for the new language pair.
    @Published private(set) var pair: LanguagePair?
    private var pending: [Job] = []
    private var waiter: CheckedContinuation<Job, Never>?

    func translate(_ texts: [String], source: String?, target: String) async throws -> [String] {
        guard TranslationEngine.onDeviceAvailable else { throw PageTranslator.TranslatorError.onDeviceUnavailable }
        let wanted = LanguagePair(source: source, target: target)
        if pair != wanted { pair = wanted }
        return try await withCheckedThrowingContinuation { continuation in
            let job = Job(texts: texts, continuation: continuation)
            Task { @MainActor in self.enqueue(job) }
            // ponytail: fixed 90 s budget covers the one-time language download sheet;
            // without it a session that never starts would leave the page "translating" forever.
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 90_000_000_000)
                job.finish(.failure(PageTranslator.TranslatorError.onDeviceTimeout))
            }
        }
    }

    /// Called by the session loop; suspends until a batch arrives.
    func nextJob() async -> Job {
        await withCheckedContinuation { continuation in
            Task { @MainActor in self.registerWaiter(continuation) }
        }
    }

    private func enqueue(_ job: Job) {
        if let waiter {
            self.waiter = nil
            waiter.resume(returning: job)
        } else {
            pending.append(job)
        }
    }

    private func registerWaiter(_ continuation: CheckedContinuation<Job, Never>) {
        if !pending.isEmpty {
            continuation.resume(returning: pending.removeFirst())
        } else {
            // A restarted session replaces the previous (cancelled) loop's waiter.
            waiter = continuation
        }
    }
}

#if canImport(Translation)
@available(iOS 18.0, *)
private struct OnDeviceTranslationHost: ViewModifier {
    @ObservedObject var bridge: OnDeviceTranslationBridge
    @State private var configuration: TranslationSession.Configuration?

    func body(content: Content) -> some View {
        content
            .translationTask(configuration) { session in
                while !Task.isCancelled {
                    let job = await bridge.nextJob()
                    let requests = job.texts.enumerated().map { index, text in
                        TranslationSession.Request(sourceText: text, clientIdentifier: String(index))
                    }
                    do {
                        let responses = try await session.translations(from: requests)
                        var output = job.texts
                        for response in responses {
                            if let id = response.clientIdentifier, let index = Int(id), output.indices.contains(index) {
                                output[index] = response.targetText
                            }
                        }
                        await job.finish(.success(output))
                    } catch {
                        await job.finish(.failure(error))
                    }
                }
            }
            .onChange(of: bridge.pair) { pair in
                // Passing the detected source language avoids "unable to identify language"
                // errors on short batches and lets iOS offer the right language download.
                configuration = pair.map {
                    TranslationSession.Configuration(
                        source: $0.source.map { Locale.Language(identifier: $0) },
                        target: Locale.Language(identifier: $0.target)
                    )
                }
            }
    }
}
#endif

extension View {
    /// Attach once near the root so on-device translation has a live session.
    @ViewBuilder
    func onDeviceTranslationHost(_ bridge: OnDeviceTranslationBridge) -> some View {
        #if canImport(Translation)
        if #available(iOS 18.0, *) {
            self.modifier(OnDeviceTranslationHost(bridge: bridge))
        } else {
            self
        }
        #else
        self
        #endif
    }
}

// MARK: - Page script

enum PageTranslateScript {
    static let handlerName = "isolaTranslate"

    static func makeUserScript() -> WKUserScript {
        WKUserScript(source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: IsolaScriptWorld.world)
    }

    static let startJS = "window.__isolaTranslate && window.__isolaTranslate.start(); 0"
    static let restoreJS = "window.__isolaTranslate && window.__isolaTranslate.restore(); 0"

    static func applyJS(batchID: Int, texts: [String]) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: texts),
              let json = String(data: data, encoding: .utf8) else { return nil }
        return "window.__isolaTranslate && window.__isolaTranslate.apply(\(batchID), \(json)); 0"
    }

    private static let source = """
    (function() {
      if (window.__isolaTranslate) return;
      var handlers = window.webkit && window.webkit.messageHandlers;
      var H = handlers && handlers.\(handlerName);
      if (!H) return;

      var SKIP = { SCRIPT:1, STYLE:1, NOSCRIPT:1, TEXTAREA:1, INPUT:1, SELECT:1, OPTION:1, CODE:1, PRE:1,
                   KBD:1, SAMP:1, VAR:1, SVG:1, MATH:1, CANVAS:1, IFRAME:1, TEMPLATE:1 };
      var LETTER = /[A-Za-z\\u00C0-\\u024F\\u0370-\\u03FF\\u0400-\\u04FF\\u0590-\\u06FF\\u0900-\\u0DFF\\u0E00-\\u0E7F\\u3040-\\u30FF\\u3400-\\u9FFF\\uAC00-\\uD7AF]/;
      var MAX_ITEMS = 40, MAX_CHARS = 3000;

      var originals = new Map();   // text node -> original text, for "show original"
      var queued = new Set();
      var pending = new Map();     // batch id -> nodes
      var nextID = 1, active = false, observer = null, timer = null;

      function skipped(el) {
        while (el && el !== document.body) {
          if (SKIP[el.tagName.toUpperCase()] || el.isContentEditable) return true;
          if (el.getAttribute('translate') === 'no' || (el.classList && el.classList.contains('notranslate'))) return true;
          el = el.parentElement;
        }
        return false;
      }

      function collect() {
        if (!document.body) return [];
        var walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, null);
        var near = [], far = [], limit = window.innerHeight * 1.5;
        while (walker.nextNode()) {
          var n = walker.currentNode, t = n.nodeValue;
          if (!t || originals.has(n) || queued.has(n)) continue;
          var trimmed = t.trim();
          if (trimmed.length < 2 || !LETTER.test(trimmed) || skipped(n.parentElement)) continue;
          // Hidden text (templates, off-screen tokens, closed menus) is never sent anywhere.
          if (n.parentElement.getClientRects().length === 0) continue;
          var rect = n.parentElement.getBoundingClientRect();
          (rect.bottom > -100 && rect.top < limit ? near : far).push(n);
        }
        return near.concat(far);   // what's on screen goes first
      }

      function send(nodes) {
        var batch = [], chars = 0;
        function flush() {
          if (!batch.length) return;
          var id = nextID++;
          pending.set(id, batch);
          H.postMessage({ type: 'batch', id: id, texts: batch.map(function(n) { return n.nodeValue.trim(); }) });
          batch = []; chars = 0;
        }
        nodes.forEach(function(n) {
          var len = n.nodeValue.length;
          if (batch.length >= MAX_ITEMS || chars + len > MAX_CHARS) flush();
          queued.add(n); batch.push(n); chars += len;
        });
        flush();
      }

      function apply(id, texts) {
        var nodes = pending.get(id);
        pending.delete(id);
        if (!nodes) return;
        nodes.forEach(function(n, i) {
          queued.delete(n);
          var tr = texts[i];
          if (!active || typeof tr !== 'string' || !n.isConnected) return;
          var orig = n.nodeValue;
          originals.set(n, orig);
          n.nodeValue = orig.match(/^\\s*/)[0] + tr + orig.match(/\\s*$/)[0];
        });
      }

      function start() {
        if (active) return;
        active = true;
        send(collect());
        observer = new MutationObserver(function() {
          clearTimeout(timer);
          timer = setTimeout(function() { if (active) send(collect()); }, 600);
        });
        if (document.body) observer.observe(document.body, { childList: true, subtree: true, characterData: false });
      }

      function restore() {
        active = false;
        if (observer) observer.disconnect();
        clearTimeout(timer);
        originals.forEach(function(orig, n) { if (n.isConnected) n.nodeValue = orig; });
        originals.clear(); queued.clear(); pending.clear();
      }

      function reportLanguage() {
        var sample = document.body ? (document.body.innerText || '').slice(0, 1500) : '';
        H.postMessage({
          type: 'lang',
          lang: document.documentElement.lang || '',
          sample: sample,
          sensitive: !!document.querySelector('input[type=password], input[autocomplete~="cc-number"], input[autocomplete~="one-time-code"]')
        });
      }

      window.__isolaTranslate = { start: start, restore: restore, apply: apply };
      if (document.readyState === 'complete') setTimeout(reportLanguage, 300);
      else window.addEventListener('load', function() { setTimeout(reportLanguage, 300); });
    })();
    """
}
