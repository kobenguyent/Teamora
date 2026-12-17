import Foundation

/// Structured events posted from the injected Teams WebKit bridge to Swift.
public enum TeamsBridgeEvent: Equatable, Sendable {
    case unreadCount(Int)
    case notification(title: String, body: String, tag: String?)
    case callState(ActiveCallState)
    case presence(PresenceStatus)
    case pageTitle(String)
}

public enum TeamsBridgeParser {
    public static let handlerName = "teamoraBridge"

    public static func parse(body: Any) -> TeamsBridgeEvent? {
        guard let dict = body as? [String: Any],
              let type = dict["type"] as? String else {
            return nil
        }

        switch type {
        case "unread":
            let count = (dict["count"] as? Int) ?? (dict["count"] as? NSNumber)?.intValue ?? 0
            return .unreadCount(max(0, count))

        case "notification":
            let title = (dict["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Microsoft Teams"
            let message = (dict["body"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let tag = dict["tag"] as? String
            return .notification(title: title.isEmpty ? "Microsoft Teams" : title, body: message, tag: tag)

        case "callState":
            let inCall = (dict["inCall"] as? Bool) ?? false
            let isMuted = (dict["isMuted"] as? Bool) ?? false
            let isCameraOn = (dict["isCameraOn"] as? Bool) ?? false
            let title = (dict["title"] as? String) ?? ""
            return .callState(ActiveCallState(inCall: inCall, isMuted: isMuted, isCameraOn: isCameraOn, title: title))

        case "presence":
            let raw = (dict["status"] as? String)?.lowercased() ?? ""
            let status: PresenceStatus
            if raw.contains("available") { status = .available }
            else if raw.contains("do not disturb") || raw.contains("dnd") { status = .doNotDisturb }
            else if raw.contains("busy") || raw.contains("call") || raw.contains("presenting") || raw.contains("meeting") { status = .busy }
            else if raw.contains("away") || raw.contains("be right back") { status = .away }
            else if raw.contains("offline") { status = .offline }
            else { status = .unknown }
            return .presence(status)

        case "title":
            let title = (dict["title"] as? String) ?? ""
            return .pageTitle(title)

        default:
            return nil
        }
    }

    /// Extracts an unread badge number from Teams document titles such as "(3) Chat | Microsoft Teams".
    public static func extractUnreadCountFromTitle(_ title: String) -> Int {
        let pattern = #"^\((\d+)\+?\)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: title, range: NSRange(title.startIndex..., in: title)),
              let range = Range(match.range(at: 1), in: title),
              let value = Int(title[range]) else {
            return 0
        }
        return max(0, value)
    }
}

/// Generates the JavaScript user script injected into Teams web views and command snippets
/// invoked from native macOS shortcuts, menu bar items, and the Command Palette.
public enum TeamsBridgeScript {

    public static func makeBootstrapScript(
        tweaks: AppearanceTweaks,
        keepOnlineEnabled: Bool
    ) -> String {
        let cssLiteral = encodeJSString(buildCSS(tweaks: tweaks))
        let keepOnlineFlag = keepOnlineEnabled ? "true" : "false"

        return """
        (function() {
          if (window.__teamoraInstalled) return;
          window.__teamoraInstalled = true;

          const post = (payload) => {
            try {
              if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(TeamsBridgeParser.handlerName)) {
                window.webkit.messageHandlers.\(TeamsBridgeParser.handlerName).postMessage(payload);
              }
            } catch (_) {}
          };

          // 1. Bridge Web Notification API + Permissions + ServiceWorkerRegistration -> Native macOS Notification Center
          try {
            const NativeNotification = function(title, options) {
              const opts = options || {};
              this.title = String(title || 'Microsoft Teams');
              this.body = String(opts.body || '');
              this.tag = opts.tag ? String(opts.tag) : '';
              this.data = opts.data !== undefined ? opts.data : null;
              this.icon = opts.icon ? String(opts.icon) : '';
              this.silent = Boolean(opts.silent);
              this.dir = opts.dir ? String(opts.dir) : 'auto';
              this.lang = opts.lang ? String(opts.lang) : '';
              this.renotify = Boolean(opts.renotify);
              this.requireInteraction = Boolean(opts.requireInteraction);
              this.timestamp = typeof opts.timestamp === 'number' ? opts.timestamp : Date.now();
              this.onclick = null;
              this.onclose = null;
              this.onshow = null;
              this.onerror = null;
              this.__listeners = Object.create(null);
              post({
                type: 'notification',
                title: this.title,
                body: this.body,
                tag: this.tag
              });
              setTimeout(() => {
                try {
                  this.dispatchEvent(new Event('show'));
                } catch (_) {
                  if (typeof this.onshow === 'function') { try { this.onshow(); } catch (_) {} }
                }
              }, 10);
            };
            NativeNotification.permission = 'granted';
            NativeNotification.maxActions = 2;
            NativeNotification.requestPermission = function(cb) {
              if (typeof cb === 'function') { try { cb('granted'); } catch (_) {} }
              return Promise.resolve('granted');
            };
            NativeNotification.prototype.addEventListener = function(type, listener) {
              if (typeof listener !== 'function') return;
              const list = this.__listeners[type] || (this.__listeners[type] = []);
              if (list.indexOf(listener) === -1) list.push(listener);
            };
            NativeNotification.prototype.removeEventListener = function(type, listener) {
              const list = this.__listeners[type];
              if (!list) return;
              const idx = list.indexOf(listener);
              if (idx !== -1) list.splice(idx, 1);
            };
            NativeNotification.prototype.dispatchEvent = function(event) {
              if (!event || !event.type) return true;
              const handler = this['on' + event.type];
              if (typeof handler === 'function') {
                try { handler.call(this, event); } catch (_) {}
              }
              const list = this.__listeners[event.type];
              if (list) {
                list.slice().forEach((fn) => {
                  try { fn.call(this, event); } catch (_) {}
                });
              }
              return true;
            };
            NativeNotification.prototype.close = function() {
              try {
                this.dispatchEvent(new Event('close'));
              } catch (_) {
                if (typeof this.onclose === 'function') { try { this.onclose(); } catch (_) {} }
              }
            };
            Object.defineProperty(window, 'Notification', {
              value: NativeNotification,
              writable: true,
              configurable: true
            });

            // Bridge navigator.permissions.query({ name: 'notifications' }) -> 'granted'
            if (navigator.permissions && typeof navigator.permissions.query === 'function') {
              const originalQuery = navigator.permissions.query.bind(navigator.permissions);
              navigator.permissions.query = function(descriptor) {
                if (descriptor && descriptor.name === 'notifications') {
                  return Promise.resolve({
                    name: 'notifications',
                    state: 'granted',
                    onchange: null,
                    addEventListener: function() {},
                    removeEventListener: function() {},
                    dispatchEvent: function() { return false; }
                  });
                }
                return originalQuery(descriptor);
              };
            }

            // Bridge ServiceWorkerRegistration.prototype.showNotification -> NativeNotification
            if (typeof ServiceWorkerRegistration !== 'undefined' && ServiceWorkerRegistration.prototype) {
              ServiceWorkerRegistration.prototype.showNotification = function(title, options) {
                try {
                  new NativeNotification(title, options);
                } catch (_) {}
                return Promise.resolve();
              };
            }
          } catch (_) {}

          // 2. Inject optional ergonomic CSS tweaks
          window.__teamoraApplyCSS = function(cssText) {
            let style = document.getElementById('teamora-custom-style');
            if (!style) {
              style = document.createElement('style');
              style.id = 'teamora-custom-style';
              (document.head || document.documentElement).appendChild(style);
            }
            style.textContent = cssText || '';
          };
          const applyInitialCSS = () => window.__teamoraApplyCSS(\(cssLiteral));
          if (document.head || document.documentElement) applyInitialCSS();
          document.addEventListener('DOMContentLoaded', applyInitialCSS);

          // 3. Unread counter, call state & presence observer (top frame only so iframes never clobber unread count)
          const isTopFrame = (() => {
            try { return window === window.top; } catch (_) { return false; }
          })();

          let lastUnread = -1;
          let lastCallKey = '';
          let lastTitle = '';

          function computeUnreadCount() {
            const title = document.title || '';
            const match = title.match(/^\\((\\d+)\\+?\\)/);
            if (match) {
              return parseInt(match[1], 10) || 0;
            }
            // Fallback: inspect left-rail badge counters in Teams v2
            let sum = 0;
            const badges = document.querySelectorAll('[data-tid*="unread"], [data-tid*="badge"], .fui-CounterBadge, [aria-label*="unread"]');
            badges.forEach((el) => {
              const txt = (el.textContent || '').trim();
              if (/^\\d+$/.test(txt)) {
                const n = parseInt(txt, 10);
                if (n > 0 && n < 10000) sum = Math.max(sum, n);
              }
            });
            return sum;
          }

          function detectCallState() {
            const hangupBtn = document.querySelector(
              'button[id="hangup-button"], button[data-tid="call-hangup"], button[aria-label*="Leave" i][data-tid*="hangup"], button[aria-label*="Hang up" i]'
            );
            const inCall = Boolean(hangupBtn);
            if (!inCall) {
              return { inCall: false, isMuted: false, isCameraOn: false, title: '' };
            }
            const micBtn = document.querySelector(
              'button[id="microphone-button"], button[data-tid="toggle-mute"], button[aria-label*="Mute" i], button[aria-label*="Unmute" i]'
            );
            const camBtn = document.querySelector(
              'button[id="video-button"], button[data-tid="toggle-video"], button[aria-label*="camera" i]'
            );
            const micLabel = (micBtn && (micBtn.getAttribute('aria-label') || micBtn.title) || '').toLowerCase();
            const camLabel = (camBtn && (camBtn.getAttribute('aria-label') || camBtn.title) || '').toLowerCase();
            const isMuted = micLabel.includes('unmute') || (micBtn && micBtn.getAttribute('aria-pressed') === 'false' && micLabel.includes('mic'));
            const isCameraOn = camLabel.includes('turn camera off') || camLabel.includes('turn off camera') || (camBtn && camBtn.getAttribute('aria-pressed') === 'true');
            const heading = (document.querySelector('[data-tid="call-title"], [data-tid="meeting-title"]') || {}).textContent || document.title || 'Active Call';
            return { inCall: true, isMuted: Boolean(isMuted), isCameraOn: Boolean(isCameraOn), title: heading.trim() };
          }

          function pollState() {
            try {
              const title = document.title || '';
              if (title !== lastTitle) {
                lastTitle = title;
                post({ type: 'title', title });
              }
              const unread = computeUnreadCount();
              if (unread !== lastUnread) {
                lastUnread = unread;
                post({ type: 'unread', count: unread });
              }
              const call = detectCallState();
              const callKey = JSON.stringify(call);
              if (callKey !== lastCallKey) {
                lastCallKey = callKey;
                post({ type: 'callState', ...call });
              }
            } catch (_) {}
          }

          if (isTopFrame) {
            setInterval(pollState, 1800);
            window.addEventListener('focus', pollState);
            document.addEventListener('visibilitychange', pollState);

            // Immediately observe <title> mutations so unread updates fire even when WebKit throttles background intervals
            const observeTitleElement = () => {
              try {
                const titleEl = document.querySelector('title');
                if (titleEl && !titleEl.__teamoraObserved && typeof MutationObserver !== 'undefined') {
                  titleEl.__teamoraObserved = true;
                  new MutationObserver(pollState).observe(titleEl, {
                    childList: true,
                    characterData: true,
                    subtree: true
                  });
                }
              } catch (_) {}
            };
            if (typeof MutationObserver !== 'undefined') {
              observeTitleElement();
              const headTarget = document.head || document.documentElement;
              if (headTarget) {
                new MutationObserver(() => {
                  observeTitleElement();
                  pollState();
                }).observe(headTarget, { childList: true });
              }
            }
            document.addEventListener('DOMContentLoaded', () => {
              observeTitleElement();
              pollState();
            });
          }

          // 4. Optional Keep-Online gentle activity heartbeat (disabled by default)
          window.__teamoraKeepOnline = \(keepOnlineFlag);
          setInterval(() => {
            if (!window.__teamoraKeepOnline) return;
            try {
              window.dispatchEvent(new Event('mousemove'));
            } catch (_) {}
          }, 120000);
        })();
        """
    }

    public static func buildCSS(tweaks: AppearanceTweaks) -> String {
        var blocks: [String] = []
        if tweaks.hideDesktopUpsellBanners {
            blocks.append("""
            [data-tid="get-desktop-app-banner"],
            [data-tid="download-app-banner"],
            [data-tid="app-bar-download-desktop-app"],
            button[aria-label*="Get the Teams desktop app" i],
            button[aria-label*="Download the desktop app" i],
            a[href*="download-desktop-app"] {
              display: none !important;
            }
            """)
        }
        if tweaks.compactMode {
            blocks.append("""
            [data-tid="chat-pane-item"] {
              padding-top: 2px !important;
              padding-bottom: 2px !important;
            }
            """)
        }
        let custom = tweaks.customCSS.trimmingCharacters(in: .whitespacesAndNewlines)
        if !custom.isEmpty {
            blocks.append(custom)
        }
        return blocks.joined(separator: "\n")
    }

    /// Generates JS to click the matching section button in Teams' left app rail.
    public static func makeNavigateSectionScript(_ section: TeamsSection) -> String {
        let keywordsJSON = section.ariaKeywords.map { encodeJSString($0) }.joined(separator: ", ")
        return """
        (function() {
          const keywords = [\(keywordsJSON)];
          const buttons = Array.from(document.querySelectorAll('nav button, [role="navigation"] button, [data-tid*="app-bar"] button, button[aria-label]'));
          for (const kw of keywords) {
            const match = buttons.find((b) => {
              const label = ((b.getAttribute('aria-label') || '') + ' ' + (b.textContent || '')).toLowerCase();
              return label.includes(kw);
            });
            if (match) {
              match.click();
              return true;
            }
          }
          return false;
        })();
        """
    }

    /// Generates JS to execute call controls (Mute, Camera, Raise Hand, Leave Call) inside an active Teams call.
    public static func makeCallCommandScript(_ command: TeamsCallCommand) -> String {
        let selectors: [String]
        switch command {
        case .toggleMute:
            selectors = [
                "button[id=\"microphone-button\"]",
                "button[data-tid=\"toggle-mute\"]",
                "button[aria-label*=\"Mute\" i]",
                "button[aria-label*=\"Unmute\" i]"
            ]
        case .toggleCamera:
            selectors = [
                "button[id=\"video-button\"]",
                "button[data-tid=\"toggle-video\"]",
                "button[aria-label*=\"Turn camera\" i]",
                "button[aria-label*=\"camera\" i]"
            ]
        case .toggleRaiseHand:
            selectors = [
                "button[id=\"raisehands-button\"]",
                "button[data-tid=\"raise-hand-button\"]",
                "button[aria-label*=\"Raise\" i]",
                "button[aria-label*=\"Lower hand\" i]"
            ]
        case .leaveCall:
            selectors = [
                "button[id=\"hangup-button\"]",
                "button[data-tid=\"call-hangup\"]",
                "button[aria-label*=\"Leave\" i]",
                "button[aria-label*=\"Hang up\" i]"
            ]
        }
        let selectorList = selectors.map { encodeJSString($0) }.joined(separator: ", ")
        return """
        (function() {
          const selectors = [\(selectorList)];
          for (const sel of selectors) {
            const el = document.querySelector(sel);
            if (el) {
              el.click();
              return true;
            }
          }
          return false;
        })();
        """
    }

    public static func makeUpdateCSSScript(tweaks: AppearanceTweaks) -> String {
        "window.__teamoraApplyCSS && window.__teamoraApplyCSS(\(encodeJSString(buildCSS(tweaks: tweaks))));"
    }

    public static func makeKeepOnlineScript(enabled: Bool) -> String {
        "window.__teamoraKeepOnline = \(enabled ? "true" : "false");"
    }

    public static func encodeJSString(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [value]),
              let encoded = String(data: data, encoding: .utf8),
              encoded.count >= 2 else {
            return "\"\""
        }
        return String(encoded.dropFirst().dropLast())
    }
}
