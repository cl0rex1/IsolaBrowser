import Foundation
import WebKit

/// Client-side JS protection injected into each isolated tab:
/// 1. Detects and removes intrusive "Buffering... please download the app" / "Open in app" overlays
///    that sit on top of HTML5 `<video>` players and artificially block or pause playback.
/// 2. Restores native `<video>` controls and prevents overlay scripts from forcing `pause()`.
/// 3. Passively captures active video stream URLs (`.m3u8`, `.mp4`, `.webm`, `.mov`) so the user
///    can launch the stream directly in iOS's hardware-accelerated native `AVPlayer` with zero lag.
enum OverlayBypassScript {
    static let mediaMessageHandlerName = "isolaMediaDetected"

    static func makeUserScript(antiOverlayEnabled: Bool) -> WKUserScript {
        let source = """
        (function() {
          if (window.__isolaInjected) return;
          window.__isolaInjected = true;

          const ANTI_OVERLAY = \(antiOverlayEnabled ? "true" : "false");
          const reportedURLs = new Set();

          function reportMedia(url) {
            if (!url || typeof url !== 'string') return;
            const trimmed = url.trim();
            if (!trimmed || trimmed.startsWith('blob:') || trimmed.startsWith('data:')) return;
            if (!/\\.(m3u8|mp4|m4v|mov|webm)(\\?|#|$)/i.test(trimmed) && !trimmed.includes('m3u8')) return;
            try {
              const abs = new URL(trimmed, window.location.href).href;
              if (reportedURLs.has(abs)) return;
              reportedURLs.add(abs);
              if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(mediaMessageHandlerName)) {
                window.webkit.messageHandlers.\(mediaMessageHandlerName).postMessage({
                  url: abs,
                  referer: window.location.href
                });
              }
            } catch (e) {}
          }

          // 1. Passively detect HLS / MP4 streams requested by web players
          const origFetch = window.fetch;
          if (typeof origFetch === 'function') {
            window.fetch = function(input, init) {
              try {
                const u = typeof input === 'string' ? input : (input && input.url);
                reportMedia(u);
              } catch (e) {}
              return origFetch.apply(this, arguments);
            };
          }

          const origOpen = XMLHttpRequest.prototype.open;
          if (typeof origOpen === 'function') {
            XMLHttpRequest.prototype.open = function(method, url) {
              try { reportMedia(url); } catch (e) {}
              return origOpen.apply(this, arguments);
            };
          }

          function scanVideos() {
            const videos = document.querySelectorAll('video');
            videos.forEach(function(v) {
              reportMedia(v.currentSrc || v.src);
              v.querySelectorAll('source').forEach(function(s) {
                reportMedia(s.src);
              });
              if (ANTI_OVERLAY) {
                v.style.setProperty('visibility', 'visible', 'important');
                v.style.setProperty('opacity', '1', 'important');
                v.style.setProperty('display', 'block', 'important');
                if (!v.controls) {
                  v.controls = true;
                }
                // Remove click-hijack shields immediately covering video
                v.style.setProperty('pointer-events', 'auto', 'important');
              }
            });
          }

          if (!ANTI_OVERLAY) {
            setInterval(scanVideos, 2000);
            return;
          }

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
            scanVideos();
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
            forMainFrameOnly: false
        )
    }

    /// On-demand JS query to extract the best playable media URL currently on the page.
    static let extractActiveMediaJS = """
    (function() {
      const videos = Array.from(document.querySelectorAll('video'));
      for (const v of videos) {
        const src = v.currentSrc || v.src;
        if (src && !src.startsWith('blob:') && !src.startsWith('data:')) return src;
        const sourceEl = v.querySelector('source[src]');
        if (sourceEl && sourceEl.src && !sourceEl.src.startsWith('blob:')) return sourceEl.src;
      }
      return '';
    })();
    """
}
