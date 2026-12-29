import Foundation

/// Generates document-start `WKUserScript` shims exposing the exact same JS bridge globals
/// (`MuseDownload`, `MuseTask`, `MusePool`, `MuseFuelNative`, `__MuseHostNative`) as upstream Android.
public enum WebViewBridgeShims {

    /// Blocks WebRTC ICE/STUN peer connections across the main page and iframes to prevent
    /// real local/public IP leaks bypassing WKWebView HTTP/SOCKS5 proxies.
    /// Keeps `navigator.mediaDevices.getUserMedia` intact for microphone voice input.
    public static func webRTCBlockScript() -> String {
        """
        (function(){
          var blocked = [
            'RTCPeerConnection',
            'webkitRTCPeerConnection',
            'mozRTCPeerConnection',
            'RTCDataChannel',
            'RTCSessionDescription',
            'RTCIceCandidate',
            'RTCIceGatherer',
            'RTCStatsReport'
          ];
          function lockWindow(win) {
            if (!win) return;
            for (var i = 0; i < blocked.length; i++) {
              var name = blocked[i];
              try {
                Object.defineProperty(win, name, {
                  get: function() { return undefined; },
                  set: function() {},
                  configurable: false,
                  enumerable: false
                });
              } catch (e) {
                try { win[name] = undefined; } catch (e2) {}
              }
            }
          }
          lockWindow(window);
          try {
            var iframeProto = HTMLIFrameElement && HTMLIFrameElement.prototype;
            if (iframeProto) {
              var desc = Object.getOwnPropertyDescriptor(iframeProto, 'contentWindow');
              if (desc && typeof desc.get === 'function') {
                Object.defineProperty(iframeProto, 'contentWindow', {
                  get: function() {
                    var cw = desc.get.call(this);
                    try { lockWindow(cw); } catch (e) {}
                    return cw;
                  },
                  configurable: true
                });
              }
            }
          } catch (e) {}
        })();
        """
    }

    public static func accountBridgeShimScript(navigatorLanguage: String) -> String {
        let jsLang = ScriptResources.jsonQuote(navigatorLanguage)
        return """
        (function(){
          try {
            Object.defineProperty(navigator, 'language', { get: function(){ return \(jsLang); }, configurable: true });
            Object.defineProperty(navigator, 'languages', { get: function(){ return [\(jsLang), 'en-US']; }, configurable: true });
          } catch (e) {}

          function post(handler, payload) {
            try {
              var h = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers[handler];
              if (h && typeof h.postMessage === 'function') h.postMessage(payload);
            } catch (e) {}
          }

          window.__museCancelledDownloads = window.__museCancelledDownloads || new Set();
          window.MuseDownload = {
            isCancelled: function(token) {
              return window.__museCancelledDownloads.has(String(token || ''));
            },
            onBegin: function(token, contentType, contentDisposition, length) {
              post('MuseDownload', { method: 'onBegin', token: String(token||''), contentType: String(contentType||''), contentDisposition: String(contentDisposition||''), length: Number(length||0) });
            },
            onChunk: function(token, base64Chunk) {
              post('MuseDownload', { method: 'onChunk', token: String(token||''), chunk: String(base64Chunk||'') });
            },
            onEnd: function(token) {
              post('MuseDownload', { method: 'onEnd', token: String(token||'') });
            },
            onFetchFailed: function(token, reason) {
              post('MuseDownload', { method: 'onFetchFailed', token: String(token||''), reason: String(reason||'') });
            }
          };

          window.MuseTask = {
            onTaskEvent: function(json) {
              post('MuseTask', { json: String(json||'') });
            }
          };

          window.MusePool = {
            onPoolEvent: function(json) {
              post('MusePool', { method: 'onPoolEvent', json: String(json||'') });
            },
            onMediaBegin: function(token, kind, fileName, mimeType) {
              post('MusePool', { method: 'onMediaBegin', token: String(token||''), kind: String(kind||''), fileName: String(fileName||''), mimeType: String(mimeType||'') });
            },
            onMediaChunk: function(token, base64Chunk) {
              post('MusePool', { method: 'onMediaChunk', token: String(token||''), chunk: String(base64Chunk||'') });
            },
            onMediaEnd: function(token, ok) {
              post('MusePool', { method: 'onMediaEnd', token: String(token||''), ok: !!ok });
            },
            onHandoffStreamConsumed: function(token) {
              post('MusePool', { method: 'onHandoffStreamConsumed', token: String(token||'') });
            },
            onHandoffRevealReady: function(revealToken) {
              post('MusePool', { method: 'onHandoffRevealReady', revealToken: String(revealToken||'') });
            }
          };

          window.MuseFuelNative = {
            onFuelEvent: function(rawJson) {
              post('MuseFuelNative', { json: String(rawJson||'') });
            }
          };

          \(NotificationProbeHelper.buildWebNotificationHookScript())
        })();
        """
    }

    /// Document-start browser fingerprint spoofing script aligned with https://ip.cx/claude signals.
    /// Overrides navigator.language(s)/platform/vendor, Intl locale & timeZone, Date.getTimezoneOffset,
    /// and canvas/document.fonts Chinese & domestic vendor font probing.
    public static func fingerprintSpoofScript(for fp: AccountFingerprint) -> String {
        let langsArray = fp.languageList
        let langsJSON = (try? JSONSerialization.data(withJSONObject: langsArray, options: []))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "[\"en-US\",\"en\"]"
        let jsPrimaryLang = ScriptResources.jsonQuote(langsArray.first ?? "en-US")
        let jsLocale = ScriptResources.jsonQuote(fp.intlLocale.isEmpty ? (langsArray.first ?? "en-US") : fp.intlLocale)
        let jsTZ = ScriptResources.jsonQuote(fp.timezone.isEmpty ? "America/Los_Angeles" : fp.timezone)
        let jsPlatform = ScriptResources.jsonQuote(fp.resolvedPlatform)
        let jsVendor = ScriptResources.jsonQuote(fp.browserProfile == .chromeMac || fp.deviceBrand == .googlePixel ? "Google Inc." : "Apple Computer, Inc.")
        let jsOffsetMin = -fp.resolvedUTCOffsetHours * 60
        let isoCNFonts = fp.isolateChineseFonts ? "true" : "false"
        let isoVendorFonts = fp.isolateVendorFonts ? "true" : "false"
        let isChrome = fp.browserProfile == .chromeMac ? "true" : "false"

        return """
        (function(){
          var FP_LANG = \(jsPrimaryLang);
          var FP_LANGS = Object.freeze(\(langsJSON));
          var FP_LOCALE = \(jsLocale);
          var FP_TZ = \(jsTZ);
          var FP_OFFSET_MIN = \(jsOffsetMin);
          var FP_PLATFORM = \(jsPlatform);
          var FP_VENDOR = \(jsVendor);
          var ISO_CN_FONTS = \(isoCNFonts);
          var ISO_VENDOR_FONTS = \(isoVendorFonts);
          var IS_CHROME = \(isChrome);

          function defineGetter(obj, prop, val) {
            if (!obj) return;
            try {
              Object.defineProperty(obj, prop, {
                get: function() { return val; },
                configurable: true,
                enumerable: true
              });
            } catch (e) {}
          }

          defineGetter(navigator, 'language', FP_LANG);
          defineGetter(navigator, 'languages', FP_LANGS);
          defineGetter(navigator, 'platform', FP_PLATFORM);
          defineGetter(navigator, 'vendor', FP_VENDOR);

          if (IS_CHROME) {
            var fakeUAData = {
              brands: [
                { brand: 'Chromium', version: '132' },
                { brand: 'Google Chrome', version: '132' },
                { brand: 'Not A(Brand', version: '99' }
              ],
              mobile: false,
              platform: 'macOS',
              getHighEntropyValues: function(hints) {
                return Promise.resolve({
                  architecture: 'arm',
                  bitness: '64',
                  brands: fakeUAData.brands,
                  mobile: false,
                  model: '',
                  platform: 'macOS',
                  platformVersion: '14.7.0',
                  uaFullVersion: '132.0.6834.83'
                });
              },
              toJSON: function() {
                return { brands: fakeUAData.brands, mobile: false, platform: 'macOS' };
              }
            };
            defineGetter(navigator, 'userAgentData', fakeUAData);
          }

          // Date timezone offset override
          try {
            var origGetOffset = Date.prototype.getTimezoneOffset;
            Date.prototype.getTimezoneOffset = function() {
              return FP_OFFSET_MIN;
            };
            void origGetOffset;

            function formatGmtLabel(offsetMin) {
              var total = -offsetMin;
              var sign = total >= 0 ? '+' : '-';
              var abs = Math.abs(total);
              var hh = String(Math.floor(abs / 60)).padStart(2, '0');
              var mm = String(abs % 60).padStart(2, '0');
              return 'GMT' + sign + hh + mm;
            }
            var gmtTag = formatGmtLabel(FP_OFFSET_MIN);
            var origToTimeString = Date.prototype.toTimeString;
            Date.prototype.toTimeString = function() {
              var s = origToTimeString.call(this);
              return s.replace(/GMT[+-]\\d{4}(\\s*\\([^)]*\\))?/, gmtTag + ' (' + FP_TZ + ')');
            };
            var origToString = Date.prototype.toString;
            Date.prototype.toString = function() {
              var s = origToString.call(this);
              return s.replace(/GMT[+-]\\d{4}(\\s*\\([^)]*\\))?/, gmtTag + ' (' + FP_TZ + ')');
            };
          } catch (e) {}

          // Intl APIs override
          try {
            if (window.Intl) {
              var OrigDTF = Intl.DateTimeFormat;
              function WrappedDTF(locales, options) {
                var loc = locales === undefined ? FP_LOCALE : locales;
                var opts = options ? Object.assign({}, options) : {};
                if (opts.timeZone === undefined) opts.timeZone = FP_TZ;
                return new OrigDTF(loc, opts);
              }
              WrappedDTF.prototype = OrigDTF.prototype;
              WrappedDTF.supportedLocalesOf = OrigDTF.supportedLocalesOf.bind(OrigDTF);
              var origDTFResolved = OrigDTF.prototype.resolvedOptions;
              OrigDTF.prototype.resolvedOptions = function() {
                var res = origDTFResolved.call(this);
                try {
                  return Object.assign({}, res, {
                    locale: res.locale || FP_LOCALE,
                    timeZone: FP_TZ
                  });
                } catch (e) { return res; }
              };
              try {
                Object.defineProperty(Intl, 'DateTimeFormat', { value: WrappedDTF, configurable: true, writable: true });
              } catch (e) {}

              var intlConstructors = ['NumberFormat', 'Collator', 'RelativeTimeFormat', 'PluralRules', 'ListFormat'];
              for (var ci = 0; ci < intlConstructors.length; ci++) {
                (function(name) {
                  var OrigCtor = Intl[name];
                  if (typeof OrigCtor !== 'function') return;
                  function WrappedCtor(locales, options) {
                    var loc = locales === undefined ? FP_LOCALE : locales;
                    return new OrigCtor(loc, options);
                  }
                  WrappedCtor.prototype = OrigCtor.prototype;
                  if (OrigCtor.supportedLocalesOf) {
                    WrappedCtor.supportedLocalesOf = OrigCtor.supportedLocalesOf.bind(OrigCtor);
                  }
                  try {
                    Object.defineProperty(Intl, name, { value: WrappedCtor, configurable: true, writable: true });
                  } catch (e) {}
                })(intlConstructors[ci]);
              }
            }
          } catch (e) {}

          // Canvas & document.fonts Chinese / domestic vendor font isolation
          if (ISO_CN_FONTS || ISO_VENDOR_FONTS) {
            var cnPattern = /pingfang|hiragino sans gb|heiti|stsong|stkaiti|stfangsong|stxihei|stheiti|songti|kaiti|yuanti|weibei|xingkai|baoli|wawati|libian|lingwai|microsoft yahei|msyh|simsun|nsimsun|simhei|kaiti|fangsong|dengxian|source han|noto sans sc|noto sans tc|noto serif sc|noto serif tc|wenquanyi|yahei|malgun|droid sans fallback/i;
            var vendorPattern = /misans|harmonyos|oppo sans|vivo sans|coloros|flyme|fzyao|fzshu|fzhei|fzsong|fzkai|fzfangsong|founder|方正|wps|alibaba|puhuiti|dingtalk|alimama|zcool|站酷|得意黑|smiley sans/i;

            function isBlockedFontToken(token) {
              var clean = String(token || '').replace(/['"]/g, '').trim();
              if (!clean) return false;
              if (ISO_CN_FONTS && cnPattern.test(clean)) return true;
              if (ISO_VENDOR_FONTS && vendorPattern.test(clean)) return true;
              return false;
            }

            function sanitizeFontString(fontStr) {
              var s = String(fontStr || '');
              if (!s) return s;
              var m = s.match(/^((?:[^\\s"']+\\s+)*\\d+(?:\\.\\d+)?(?:px|pt|em|rem|%)?(?:\\/[^\\s]+)?)\\s+(.+)$/);
              if (!m) return s;
              var prefix = m[1];
              var families = m[2].split(',').map(function(f) { return f.trim(); }).filter(function(f) {
                return !isBlockedFontToken(f);
              });
              if (families.length === 0) families = ['sans-serif'];
              return prefix + ' ' + families.join(', ');
            }

            try {
              var ctxProto = window.CanvasRenderingContext2D && window.CanvasRenderingContext2D.prototype;
              if (ctxProto) {
                var fontDesc = Object.getOwnPropertyDescriptor(ctxProto, 'font');
                if (fontDesc && typeof fontDesc.set === 'function') {
                  Object.defineProperty(ctxProto, 'font', {
                    get: function() { return fontDesc.get.call(this); },
                    set: function(v) { return fontDesc.set.call(this, sanitizeFontString(v)); },
                    configurable: true
                  });
                }
              }
            } catch (e) {}

            try {
              if (document.fonts && typeof document.fonts.check === 'function') {
                var origCheck = document.fonts.check.bind(document.fonts);
                document.fonts.check = function(font, text) {
                  if (isBlockedFontToken(font)) return false;
                  return origCheck(font, text);
                };
              }
            } catch (e) {}
          }
        })();
        """
    }

    /// Synchronous JS shim for sandboxed plugin WebViews backed by pre-hydrated Swift state.
    public static func pluginHostNativeShimScript(
        contextJSON: String,
        storageSnapshot: [String: String],
        voicesJSON: String,
        ttsAvailable: Bool,
        sttAvailable: Bool,
        fuelMode: String
    ) -> String {
        let storageJSON = (try? JSONSerialization.data(withJSONObject: storageSnapshot, options: []))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        let safeCtx = contextJSON.isEmpty ? "{}" : contextJSON
        let safeVoices = voicesJSON.isEmpty ? "[]" : voicesJSON
        let jsFuelMode = ScriptResources.jsonQuote(fuelMode)

        return """
        (function(){
          var _ctx = \(ScriptResources.jsonQuote(safeCtx));
          var _store = \(storageJSON);
          var _voices = \(ScriptResources.jsonQuote(safeVoices));
          function post(method, args) {
            try {
              var h = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.MusePluginHost;
              if (h && typeof h.postMessage === 'function') h.postMessage({ method: method, args: args || {} });
            } catch (e) {}
          }
          window.__MuseHostNative = {
            _updateContext: function(json) { _ctx = String(json || '{}'); },
            getContextJson: function() { return _ctx; },
            startSession: function(optsJson) {
              post('startSession', { optsJson: String(optsJson || '{}') });
              return JSON.stringify({ ok: true, fuelMode: \(jsFuelMode) });
            },
            sendTurn: function(requestId, prompt, newChat) {
              post('sendTurnWithMarker', { requestId: String(requestId||''), prompt: String(prompt||''), newChat: !!newChat, stopMarker: '' });
            },
            sendTurnWithMarker: function(requestId, prompt, newChat, stopMarker) {
              post('sendTurnWithMarker', { requestId: String(requestId||''), prompt: String(prompt||''), newChat: !!newChat, stopMarker: String(stopMarker||'') });
            },
            cancelTurn: function() { post('cancelTurn', {}); },
            peekMuseChat: function() { post('peekMuseChat', {}); },
            openFuelPicker: function() { post('openFuelPicker', {}); },
            closePlugin: function() { post('closePlugin', {}); },
            storageGet: function(key) {
              var k = String(key || '');
              return Object.prototype.hasOwnProperty.call(_store, k) ? _store[k] : null;
            },
            storageSet: function(key, value) {
              var k = String(key || '');
              _store[k] = String(value == null ? '' : value);
              post('storageSet', { key: k, value: _store[k] });
              return true;
            },
            storageRemove: function(key) {
              var k = String(key || '');
              delete _store[k];
              post('storageRemove', { key: k });
              return true;
            },
            storageClear: function() {
              _store = {};
              post('storageClear', {});
              return true;
            },
            ttsIsAvailable: function() { return \(ttsAvailable ? "true" : "false"); },
            ttsListVoicesJson: function() { return _voices; },
            ttsSpeak: function(utteranceId, text, optsJson) {
              post('ttsSpeak', { utteranceId: String(utteranceId||''), text: String(text||''), optsJson: String(optsJson||'{}') });
              return true;
            },
            ttsStop: function() { post('ttsStop', {}); },
            sttIsAvailable: function() { return \(sttAvailable ? "true" : "false"); },
            sttStart: function(langTag) {
              post('sttStart', { langTag: String(langTag||'') });
              return true;
            },
            sttStop: function() { post('sttStop', {}); }
          };
        })();
        """
    }

    /// JavaScript helper to fetch `blob:` / `data:` / `http(s):` media and stream chunks to Swift.
    public static func blobDownloadScript(token: String, url: String, mimeType: String, contentDisposition: String) -> String {
        let jsTok = ScriptResources.jsonQuote(token)
        let jsUrl = ScriptResources.jsonQuote(url)
        let jsMime = ScriptResources.jsonQuote(mimeType)
        let jsCD = ScriptResources.jsonQuote(contentDisposition)
        return """
        (async function(){
          var token = \(jsTok), url = \(jsUrl);
          try {
            var resp = await fetch(url, { credentials: 'include' });
            if (!resp.ok) throw new Error('HTTP ' + resp.status);
            var ct = resp.headers.get('content-type') || \(jsMime);
            var cd = resp.headers.get('content-disposition') || \(jsCD);
            var len = Number(resp.headers.get('content-length') || 0);
            window.MuseDownload.onBegin(token, ct, cd, len);
            var blob = await resp.blob();
            var CHUNK = 262144;
            for (var off = 0; off < blob.size; off += CHUNK) {
              if (window.MuseDownload.isCancelled(token)) return;
              var ab = await blob.slice(off, Math.min(off + CHUNK, blob.size)).arrayBuffer();
              var u8 = new Uint8Array(ab), parts = [];
              for (var i = 0; i < u8.length; i += 8192) {
                parts.push(String.fromCharCode.apply(null, u8.subarray(i, Math.min(i + 8192, u8.length))));
              }
              window.MuseDownload.onChunk(token, btoa(parts.join('')));
            }
            window.MuseDownload.onEnd(token);
          } catch (e) {
            window.MuseDownload.onFetchFailed(token, String(e && e.message || e));
          }
        })();
        """
    }
}
