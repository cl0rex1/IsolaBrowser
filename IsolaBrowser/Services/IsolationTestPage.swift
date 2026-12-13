import Foundation

/// Built-in diagnostic page allowing users to prove that every tab operates inside
/// a completely independent ephemeral incognito profile (cookies, localStorage,
/// sessionStorage, and IndexedDB never leak between tabs).
enum IsolationTestPage {
    static let virtualURLString = "isola://isolation-test"
    static let testOriginURL = URL(string: "https://isolation-test.isola.local/")!

    static func renderHTML(profileCode: String) -> String {
        let safeCode = profileCode
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")

        return """
        <!DOCTYPE html>
        <html lang="ru">
        <head>
          <meta charset="utf-8" />
          <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
          <title>Тест изоляции • \(safeCode)</title>
          <style>
            :root {
              color-scheme: dark;
              --bg: #0B0D14;
              --card: #151926;
              --border: #252C40;
              --text: #F1F5F9;
              --muted: #94A3B8;
              --accent: #38BDF8;
              --ok: #34D399;
            }
            * { box-sizing: border-box; }
            body {
              margin: 0;
              padding: 20px 16px 40px;
              font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif;
              background: var(--bg);
              color: var(--text);
              line-height: 1.5;
            }
            .badge {
              display: inline-flex;
              align-items: center;
              gap: 8px;
              padding: 6px 12px;
              border-radius: 999px;
              background: rgba(56, 189, 248, 0.14);
              border: 1px solid rgba(56, 189, 248, 0.35);
              color: var(--accent);
              font-weight: 600;
              font-size: 13px;
              margin-bottom: 12px;
            }
            h1 { margin: 0 0 8px; font-size: 22px; }
            p.sub { margin: 0 0 20px; color: var(--muted); font-size: 14px; }
            .card {
              background: var(--card);
              border: 1px solid var(--border);
              border-radius: 16px;
              padding: 16px;
              margin-bottom: 14px;
            }
            .row {
              display: flex;
              justify-content: space-between;
              align-items: center;
              padding: 10px 0;
              border-bottom: 1px solid rgba(255,255,255,0.06);
              gap: 12px;
            }
            .row:last-child { border-bottom: none; }
            .label { font-size: 13px; color: var(--muted); }
            .val {
              font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
              font-size: 13px;
              color: var(--ok);
              word-break: break-all;
              text-align: right;
            }
            .val.empty { color: #64748B; }
            .actions {
              display: grid;
              grid-template-columns: 1fr 1fr;
              gap: 10px;
              margin-top: 12px;
            }
            button {
              appearance: none;
              border: none;
              border-radius: 12px;
              padding: 13px 14px;
              font-size: 14px;
              font-weight: 600;
              cursor: pointer;
            }
            .btn-primary {
              background: var(--accent);
              color: #081018;
            }
            .btn-secondary {
              background: #1F2638;
              color: var(--text);
              border: 1px solid var(--border);
            }
            .hint {
              font-size: 13px;
              color: var(--muted);
              margin-top: 10px;
            }
          </style>
        </head>
        <body>
          <div class="badge">🛡 Изолированный профиль \(safeCode)</div>
          <h1>Проверка изоляции вкладок</h1>
          <p class="sub">
            Запишите случайный токен в эту вкладку, затем откройте <b>новую вкладку (+)</b> и снова нажмите «Тест изоляции».
            Во второй вкладке все хранилища будут пустыми — профили полностью изолированы.
          </p>

          <div class="card">
            <div class="row">
              <span class="label">document.cookie</span>
              <span class="val" id="v-cookie">—</span>
            </div>
            <div class="row">
              <span class="label">localStorage</span>
              <span class="val" id="v-local">—</span>
            </div>
            <div class="row">
              <span class="label">sessionStorage</span>
              <span class="val" id="v-session">—</span>
            </div>
            <div class="row">
              <span class="label">IndexedDB</span>
              <span class="val" id="v-idb">—</span>
            </div>

            <div class="actions">
              <button class="btn-primary" onclick="writeTokens()">Записать токен</button>
              <button class="btn-secondary" onclick="refreshAll()">Обновить</button>
            </div>
            <p class="hint">
              Даже в пределах одного домена <code>isolation-test.isola.local</code> другая вкладка не увидит ни cookie, ни localStorage, ни IndexedDB этой вкладки.
            </p>
          </div>

          <script>
            function randomToken() {
              const arr = new Uint8Array(4);
              crypto.getRandomValues(arr);
              return 'TOK-' + Array.from(arr, b => b.toString(16).padStart(2, '0')).join('').toUpperCase();
            }

            function setEl(id, val) {
              const el = document.getElementById(id);
              if (!val) {
                el.textContent = 'пусто (чистый профиль)';
                el.classList.add('empty');
              } else {
                el.textContent = val;
                el.classList.remove('empty');
              }
            }

            function openDB() {
              return new Promise((resolve, reject) => {
                const req = indexedDB.open('isola_test_db', 1);
                req.onupgradeneeded = () => {
                  if (!req.result.objectStoreNames.contains('kv')) {
                    req.result.createObjectStore('kv');
                  }
                };
                req.onsuccess = () => resolve(req.result);
                req.onerror = () => reject(req.error);
              });
            }

            async function writeIDB(token) {
              try {
                const db = await openDB();
                await new Promise((resolve, reject) => {
                  const tx = db.transaction('kv', 'readwrite');
                  tx.objectStore('kv').put(token, 'session_token');
                  tx.oncomplete = resolve;
                  tx.onerror = () => reject(tx.error);
                });
                db.close();
              } catch (e) {}
            }

            async function readIDB() {
              try {
                const db = await openDB();
                const val = await new Promise((resolve) => {
                  const tx = db.transaction('kv', 'readonly');
                  const req = tx.objectStore('kv').get('session_token');
                  req.onsuccess = () => resolve(req.result || '');
                  req.onerror = () => resolve('');
                });
                db.close();
                return val;
              } catch (e) {
                return '';
              }
            }

            async function writeTokens() {
              const token = randomToken() + ' (\(safeCode))';
              document.cookie = 'isola_test=' + encodeURIComponent(token) + '; path=/; max-age=86400; SameSite=Lax';
              try { localStorage.setItem('isola_test', token); } catch (e) {}
              try { sessionStorage.setItem('isola_test', token); } catch (e) {}
              await writeIDB(token);
              await refreshAll();
            }

            async function refreshAll() {
              const cookieMatch = document.cookie.match(/(?:^|; )isola_test=([^;]+)/);
              setEl('v-cookie', cookieMatch ? decodeURIComponent(cookieMatch[1]) : '');
              let ls = '', ss = '';
              try { ls = localStorage.getItem('isola_test') || ''; } catch (e) {}
              try { ss = sessionStorage.getItem('isola_test') || ''; } catch (e) {}
              setEl('v-local', ls);
              setEl('v-session', ss);
              const idb = await readIDB();
              setEl('v-idb', idb);
            }

            refreshAll();
          </script>
        </body>
        </html>
        """
    }
}
