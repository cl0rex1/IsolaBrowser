import Foundation
import WebKit

/// The browser's own scripts live in a separate JavaScript world: they share the page's DOM
/// but not its globals, so a site can neither read them, override the functions they call,
/// nor post fake messages to their native handlers.
enum IsolaScriptWorld {
    static let world = WKContentWorld.world(name: "isola")
}

/// Client-side helpers injected into each isolated tab:
/// 1. `mediaHookScript` (page world, it must wrap the page's own `fetch`/XHR) passively captures
///    stream URLs (`.m3u8`, `.mp4`, …) for the native AVPlayer. The page can forge these reports,
///    so the native side validates every URL before use.
/// 2. `overlayScript` (isolated world) removes "Download the app / Buffering…" nag overlays.
enum OverlayBypassScript {
    static let mediaMessageHandlerName = "isolaMediaDetected"

    static func mediaHookScript() -> WKUserScript {
        let source = """
        (function() {
          if (window.__isolaMediaHook) return;
          Object.defineProperty(window, '__isolaMediaHook', { value: true });
          var post = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(mediaMessageHandlerName);
          if (!post) return;
          var reported = new Set();

          function reportMedia(url) {
            if (!url || typeof url !== 'string') return;
            var trimmed = url.trim();
            if (!trimmed || trimmed.indexOf('blob:') === 0 || trimmed.indexOf('data:') === 0) return;
            if (!/\\.(m3u8|mp4|m4v|mov|webm)(\\?|#|$)/i.test(trimmed) && trimmed.indexOf('m3u8') === -1) return;
            try {
              var abs = new URL(trimmed, window.location.href).href;
              if (reported.has(abs)) return;
              reported.add(abs);
              post.postMessage({ url: abs });
            } catch (e) {}
          }

          var origFetch = window.fetch;
          if (typeof origFetch === 'function') {
            window.fetch = function(input) {
              try { reportMedia(typeof input === 'string' ? input : (input && input.url)); } catch (e) {}
              return origFetch.apply(this, arguments);
            };
          }

          var origOpen = XMLHttpRequest.prototype.open;
          if (typeof origOpen === 'function') {
            XMLHttpRequest.prototype.open = function(method, url) {
              try { reportMedia(url); } catch (e) {}
              return origOpen.apply(this, arguments);
            };
          }

          setInterval(function() {
            document.querySelectorAll('video').forEach(function(v) {
              reportMedia(v.currentSrc || v.src);
              v.querySelectorAll('source').forEach(function(s) { reportMedia(s.src); });
            });
          }, 2000);
        })();
        """
        return WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: false)
    }

    /// Nil when the user turned the overlay remover off.
    static func overlayScript(enabled: Bool) -> WKUserScript? {
        guard enabled else { return nil }
        let source = """
        (function() {
          if (window.__isolaOverlay) return;
          window.__isolaOverlay = true;

          // 2. Anti-"Download the app / Buffering..." overlay remover
          const NAG_PATTERNS = [
            /please\\s+download\\s+the\\s+app/i,
            /if\\s+the\\s+buffering\\s+is\\s+not\\s+successful/i,
            /dedicated\\s+line\\s+hd/i,
            /without\\s+jam/i,
            /drag\\s+at\\s+will/i,
            /app\\s+viewing/i,
            /download\\s+the\\s+app/i,
            /open\\s+in\\s+(the\\s+)?app/i,
            /continue\\s+watching\\s+in\\s+(the\\s+)?app/i,
            /install\\s+(the\\s+)?app\\s+to\\s+watch/i,
            /скача(ть|йте)\\s+приложение/i,
            /открыть\\s+в\\s+приложении/i
          ];

          function looksLikeNagOverlay(el) {
            if (!el || el === document.body || el === document.documentElement) return false;
            if (el.tagName === 'VIDEO' || el.querySelector('video')) return false;

            const text = (el.innerText || '').trim();
            if (!text || text.length > 420) return false;

            let matches = 0;
            for (let i = 0; i < NAG_PATTERNS.length; i++) {
              if (NAG_PATTERNS[i].test(text)) {
                matches++;
              }
            }
            if (matches === 0) return false;

            const style = window.getComputedStyle(el);
            const isOverlay =
              style.position === 'fixed' ||
              style.position === 'absolute' ||
              style.position === 'sticky' ||
              parseInt(style.zIndex || '0', 10) >= 10 ||
              matches >= 2;

            return isOverlay;
          }

          function sweepOverlays() {
            let removedAny = false;
            const candidates = document.querySelectorAll('div, section, aside, dialog, span, a');
            for (let i = 0; i < candidates.length; i++) {
              const el = candidates[i];
              if (looksLikeNagOverlay(el)) {
                el.style.setProperty('display', 'none', 'important');
                el.style.setProperty('pointer-events', 'none', 'important');
                el.remove();
                removedAny = true;
              }
            }

            if (removedAny) {
              if (document.documentElement) {
                document.documentElement.style.setProperty('overflow', 'auto', 'important');
              }
              if (document.body) {
                document.body.style.setProperty('overflow', 'auto', 'important');
              }
              // Resume any video paused right when the nag overlay appeared
              document.querySelectorAll('video').forEach(function(v) {
                if (v.paused && v.readyState >= 2) {
                  v.play().catch(function() {});
                }
              });
            }
          }

          const observer = new MutationObserver(function() {
            sweepOverlays();
          });

          function start() {
            sweepOverlays();
            if (document.documentElement) {
              observer.observe(document.documentElement, { childList: true, subtree: true });
            }
            setInterval(sweepOverlays, 1500);
          }

          if (document.readyState === 'loading') {
            document.addEventListener('DOMContentLoaded', start);
          } else {
            start();
          }
        })();
        """
        return WKUserScript(
            source: source,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false,
            in: IsolaScriptWorld.world
        )
    }

    /// Pauses every in-page video so it doesn't keep playing under the native player.
    static let pauseAllMediaJS = "document.querySelectorAll('video,audio').forEach(function(m){try{m.pause()}catch(e){}}); 0"

    /// Best playable media URL currently on the page (run in the isolated world).
    static let extractActiveMediaJS = """
    (function() {
      var videos = Array.from(document.querySelectorAll('video'));
      for (var i = 0; i < videos.length; i++) {
        var v = videos[i];
        var src = v.currentSrc || v.src;
        if (src && src.indexOf('blob:') !== 0 && src.indexOf('data:') !== 0) return src;
        var sourceEl = v.querySelector('source[src]');
        if (sourceEl && sourceEl.src && sourceEl.src.indexOf('blob:') !== 0) return sourceEl.src;
      }
      return '';
    })();
    """
}
