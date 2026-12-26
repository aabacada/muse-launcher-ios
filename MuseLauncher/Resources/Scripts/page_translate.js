/*
 * Whole-page Microsoft Translate engine for 网页多开 (WebMultiOpen)
 * Inspired by airhunter/OnlyTranslate. Supports direct in-place replacement (default)
 * and bilingual side-by-side/stacked mode, with debounced MutationObserver and instant restore.
 */
(function () {
  if (typeof window === 'undefined' || typeof document === 'undefined') return;
  if (window.__webmultiPageTranslate) return;

  const STYLE_ID = 'webmulti-tr-style';
  const BI_ATTR = 'data-webmulti-tr';
  const MAX_BATCH_ITEMS = 18;
  const MAX_BATCH_CHARS = 3200;

  const SKIP_TAGS = new Set([
    'SCRIPT', 'STYLE', 'NOSCRIPT', 'TEMPLATE', 'CODE', 'PRE', 'KBD', 'SAMP', 'VAR',
    'SVG', 'MATH', 'CANVAS', 'IFRAME', 'OBJECT', 'TEXTAREA', 'INPUT', 'SELECT',
    'OPTION', 'AUDIO', 'VIDEO'
  ]);

  const SKIP_SELECTORS = [
    '[contenteditable=""]',
    '[contenteditable="true"]',
    '.notranslate',
    '[translate="no"]',
    '[data-webmulti-tr="1"]',
    '.blob-code',
    '.blob-code-inner',
    '.react-code-lines',
    '.react-code-text',
    '.highlight',
    '.cm-editor',
    '.material-icons',
    '.material-icons-outlined',
    '.material-icons-round',
    '.material-icons-sharp',
    '.material-icons-two-tone',
    '.material-symbols',
    '.material-symbols-outlined',
    '.material-symbols-rounded',
    '.material-symbols-sharp',
    '.google-symbols',
    '.google-material-icons',
    '[class*="material-symbols"]',
    '[class*="material-icons"]',
    '[class*="google-symbols"]',
    '[class*="codicon"]',
    'mat-icon',
    'mwc-icon',
    'md-icon',
    'google-icon'
  ].join(',');

  const ICON_FONT_RE = /material\s*(?:symbols|icons)|google\s*(?:symbols|material\s*icons)|symbols\s*(?:outlined|rounded|sharp)|codicon|icomoon|font\s*awesome|fontawesome/i;

  const BLOCK_TAGS = new Set([
    'P', 'LI', 'H1', 'H2', 'H3', 'H4', 'H5', 'H6', 'BLOCKQUOTE',
    'TD', 'TH', 'DT', 'DD', 'FIGCAPTION', 'SUMMARY', 'DIV', 'ARTICLE',
    'SECTION', 'HEADER', 'FOOTER', 'NAV', 'ASIDE', 'MAIN', 'UL', 'OL',
    'DL', 'TABLE', 'TBODY', 'THEAD', 'TR', 'FORM', 'FIELDSET'
  ]);

  const BI_CANDIDATE_TAGS = new Set([
    'P', 'LI', 'H1', 'H2', 'H3', 'H4', 'H5', 'H6', 'BLOCKQUOTE',
    'TD', 'TH', 'DT', 'DD', 'FIGCAPTION', 'SUMMARY', 'SPAN', 'A', 'DIV'
  ]);

  let active = false;
  let translating = false;
  let currentTargetLang = 'zh-Hans';
  let currentBilingual = false;
  let sessionToken = 0;
  let reqSeq = 0;
  let observer = null;
  let mutationTimer = null;
  let pendingRoots = [];

  const pendingRequests = new Map();
  let modifiedTexts = []; // [{ node, orig }]
  let modifiedTextSet = new WeakSet();
  let bilingualNodes = []; // [Element]
  let translatedBiElements = new WeakSet();

  function postMessage(payload) {
    try {
      if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.MuseTranslate) {
        window.webkit.messageHandlers.MuseTranslate.postMessage(payload);
        return true;
      }
    } catch (_) {}
    return false;
  }

  function emitStatus(errMsg) {
    const payload = {
      method: 'status',
      active: active,
      translating: translating
    };
    if (errMsg) payload.error = String(errMsg);
    postMessage(payload);
  }

  function ensureStyle() {
    if (document.getElementById(STYLE_ID)) return;
    const style = document.createElement('style');
    style.id = STYLE_ID;
    style.textContent = [
      '.webmulti-tr-bi{',
      '  display:block;',
      '  margin-top:3px;',
      '  font-size:0.94em;',
      '  line-height:1.45;',
      '  opacity:0.92;',
      '  font-weight:inherit;',
      '  word-break:break-word;',
      '}',
      'a > .webmulti-tr-bi, button > .webmulti-tr-bi, span > .webmulti-tr-bi{',
      '  margin-top:2px;',
      '}'
    ].join('');
    const parent = document.head || document.documentElement;
    if (parent) parent.appendChild(style);
  }

  function removeStyle() {
    const style = document.getElementById(STYLE_ID);
    if (style && style.parentNode) style.parentNode.removeChild(style);
  }

  function isIconFontElement(el) {
    if (!el || el.nodeType !== 1) return false;
    try {
      if (typeof window.getComputedStyle === 'function') {
        const ff = window.getComputedStyle(el).fontFamily || '';
        if (ff && ICON_FONT_RE.test(ff)) return true;
      }
    } catch (_) {}
    return false;
  }

  function shouldSkipElement(el) {
    if (!el || el.nodeType !== 1) return true;
    if (SKIP_TAGS.has(el.tagName)) return true;
    try {
      if (el.matches && el.matches(SKIP_SELECTORS)) return true;
    } catch (_) {}
    if (isIconFontElement(el)) return true;
    return false;
  }

  function isInsideSkipped(node) {
    let el = node && node.nodeType === 1 ? node : (node && node.parentElement);
    while (el) {
      if (shouldSkipElement(el)) return true;
      el = el.parentElement;
    }
    return false;
  }

  function shouldTranslateText(raw, targetLang) {
    const trimmed = String(raw || '').replace(/\s+/g, ' ').trim();
    if (trimmed.length < 2) return false;
    if (/^https?:\/\//i.test(trimmed)) return false;
    if (/^[\w.+-]+@[\w-]+\.[\w.]+$/.test(trimmed)) return false;
    if (/^[@#]\S+$/.test(trimmed)) return false;
    if (/^[0-9a-f]{7,40}$/i.test(trimmed)) return false;
    if (/^[\d\s.,:%+\-*/=<>()[\]{}|\\!?'"`~^&$_#@]+$/.test(trimmed)) return false;

    const letters = trimmed.match(/[\p{L}]/gu) || [];
    if (letters.length < 2) return false;

    const cjkCount = (trimmed.match(/[\u4e00-\u9fff\u3400-\u4dbf]/g) || []).length;
    const latinCount = (trimmed.match(/[A-Za-z]/g) || []).length;
    const isZhTarget = /^zh/i.test(targetLang);

    if (isZhTarget) {
      if (latinCount === 0) return false;
      const ratio = cjkCount / letters.length;
      if (ratio >= 0.45 && latinCount < 16) return false;
      return true;
    }
    if (/^en/i.test(targetLang)) {
      if (cjkCount === 0 && /^[\x00-\x7F]+$/.test(trimmed)) return false;
      return true;
    }
    return true;
  }

  function hasBlockChild(el) {
    if (!el || !el.children) return false;
    for (let i = 0; i < el.children.length; i++) {
      const child = el.children[i];
      if (BLOCK_TAGS.has(child.tagName)) return true;
    }
    return false;
  }

  function hasDirectMeaningfulText(el, targetLang) {
    let direct = '';
    for (let i = 0; i < el.childNodes.length; i++) {
      const ch = el.childNodes[i];
      if (ch.nodeType === 3) direct += ch.nodeValue || '';
    }
    if (direct.trim().length >= 2) return shouldTranslateText(direct, targetLang);
    return false;
  }

  function collectDirectTextNodes(root) {
    const result = [];
    if (!root) return result;
    if (root.nodeType === 3) {
      if (!modifiedTextSet.has(root) && !isInsideSkipped(root) && shouldTranslateText(root.nodeValue, currentTargetLang)) {
        result.push(root);
      }
      return result;
    }
    const startEl = root.nodeType === 9 ? root.body || root.documentElement : root;
    if (!startEl || startEl.nodeType !== 1) return result;

    const walker = document.createTreeWalker(
      startEl,
      NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT,
      {
        acceptNode: function (node) {
          if (node.nodeType === 1) {
            return shouldSkipElement(node) ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_ACCEPT;
          }
          if (modifiedTextSet.has(node)) return NodeFilter.FILTER_REJECT;
          return shouldTranslateText(node.nodeValue, currentTargetLang)
            ? NodeFilter.FILTER_ACCEPT
            : NodeFilter.FILTER_REJECT;
        }
      }
    );

    let cur = walker.nextNode();
    while (cur) {
      if (cur.nodeType === 3) result.push(cur);
      cur = walker.nextNode();
    }
    return result;
  }

  function collectBilingualElements(root) {
    const result = [];
    const seen = new Set();
    const startEl = root && root.nodeType === 9 ? root.body || root.documentElement : root;
    if (!startEl || startEl.nodeType !== 1) return result;

    const maybeAdd = function (el) {
      if (!el || el.nodeType !== 1 || seen.has(el) || translatedBiElements.has(el)) return;
      if (!BI_CANDIDATE_TAGS.has(el.tagName)) return;
      if (shouldSkipElement(el) || isInsideSkipped(el)) return;
      if (el.querySelector && el.querySelector('[' + BI_ATTR + '="1"]')) return;

      const text = (el.textContent || '').replace(/\s+/g, ' ').trim();
      if (!shouldTranslateText(text, currentTargetLang)) return;

      if (el.tagName === 'DIV' || el.tagName === 'SPAN' || el.tagName === 'A') {
        if (hasBlockChild(el)) return;
        if (!hasDirectMeaningfulText(el, currentTargetLang)) return;
        if (el.tagName === 'SPAN' || el.tagName === 'A') {
          const p = el.parentElement;
          if (p && seen.has(p)) return;
        }
      } else {
        if (hasBlockChild(el) && !hasDirectMeaningfulText(el, currentTargetLang)) return;
      }

      if (text.length > 1500) return;
      seen.add(el);
      result.push(el);
    };

    maybeAdd(startEl);
    const walker = document.createTreeWalker(
      startEl,
      NodeFilter.SHOW_ELEMENT,
      {
        acceptNode: function (node) {
          return shouldSkipElement(node) ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_ACCEPT;
        }
      }
    );
    let cur = walker.nextNode();
    while (cur) {
      maybeAdd(cur);
      cur = walker.nextNode();
    }
    return result;
  }

  function requestBatch(texts, token) {
    return new Promise(function (resolve, reject) {
      const requestId = 'tr_' + (++reqSeq) + '_' + Date.now();
      const timer = setTimeout(function () {
        if (pendingRequests.has(requestId)) {
          pendingRequests.delete(requestId);
          reject(new Error('Translation timeout'));
        }
      }, 25000);

      pendingRequests.set(requestId, {
        token: token,
        resolve: function (arr) {
          clearTimeout(timer);
          resolve(arr);
        },
        reject: function (err) {
          clearTimeout(timer);
          reject(err);
        }
      });

      const ok = postMessage({
        method: 'translateBatch',
        requestId: requestId,
        targetLang: currentTargetLang,
        texts: texts
      });
      if (!ok) {
        clearTimeout(timer);
        pendingRequests.delete(requestId);
        reject(new Error('MuseTranslate bridge unavailable'));
      }
    });
  }

  function chunkItems(items, getText) {
    const batches = [];
    let cur = [];
    let chars = 0;
    for (let i = 0; i < items.length; i++) {
      const t = getText(items[i]);
      if (cur.length > 0 && (cur.length >= MAX_BATCH_ITEMS || chars + t.length > MAX_BATCH_CHARS)) {
        batches.push(cur);
        cur = [];
        chars = 0;
      }
      cur.push(items[i]);
      chars += t.length;
    }
    if (cur.length) batches.push(cur);
    return batches;
  }

  async function processRoots(roots, token) {
    if (!active || token !== sessionToken) return;
    translating = true;
    emitStatus();

    try {
      if (currentBilingual) {
        ensureStyle();
        const targets = [];
        for (let i = 0; i < roots.length; i++) {
          const found = collectBilingualElements(roots[i]);
          for (let j = 0; j < found.length; j++) targets.push(found[j]);
        }
        const batches = chunkItems(targets, function (el) {
          return (el.textContent || '').replace(/\s+/g, ' ').trim();
        });
        for (let b = 0; b < batches.length; b++) {
          if (!active || token !== sessionToken) return;
          const batch = batches[b];
          const texts = batch.map(function (el) {
            return (el.textContent || '').replace(/\s+/g, ' ').trim();
          });
          const translated = await requestBatch(texts, token);
          if (!active || token !== sessionToken) return;
          for (let k = 0; k < batch.length; k++) {
            const el = batch[k];
            const tr = translated && typeof translated[k] === 'string' ? translated[k].trim() : '';
            if (!tr || tr === texts[k] || translatedBiElements.has(el)) continue;
            const span = document.createElement('span');
            span.className = 'webmulti-tr-bi';
            span.setAttribute(BI_ATTR, '1');
            span.textContent = tr;
            if (el.tagName === 'A' || el.tagName === 'SPAN') {
              if (el.parentNode) {
                el.parentNode.insertBefore(span, el.nextSibling);
              }
            } else {
              el.appendChild(span);
            }
            translatedBiElements.add(el);
            bilingualNodes.push(span);
          }
        }
      } else {
        const nodes = [];
        for (let i = 0; i < roots.length; i++) {
          const found = collectDirectTextNodes(roots[i]);
          for (let j = 0; j < found.length; j++) nodes.push(found[j]);
        }
        const batches = chunkItems(nodes, function (n) {
          return (n.nodeValue || '').replace(/\s+/g, ' ').trim();
        });
        for (let b = 0; b < batches.length; b++) {
          if (!active || token !== sessionToken) return;
          const batch = batches[b];
          const rawList = batch.map(function (n) { return n.nodeValue || ''; });
          const trimmedList = rawList.map(function (r) { return r.replace(/\s+/g, ' ').trim(); });
          const translated = await requestBatch(trimmedList, token);
          if (!active || token !== sessionToken) return;
          for (let k = 0; k < batch.length; k++) {
            const node = batch[k];
            const tr = translated && typeof translated[k] === 'string' ? translated[k].trim() : '';
            if (!tr || tr === trimmedList[k] || modifiedTextSet.has(node)) continue;
            const orig = rawList[k];
            const match = orig.match(/^(\s*)([\s\S]*?)(\s*)$/);
            const nextVal = match ? (match[1] + tr + match[3]) : tr;
            modifiedTexts.push({ node: node, orig: orig });
            modifiedTextSet.add(node);
            node.nodeValue = nextVal;
          }
        }
      }
      if (active && token === sessionToken) {
        translating = false;
        emitStatus();
      }
    } catch (err) {
      if (token === sessionToken) {
        translating = false;
        emitStatus(err && err.message ? err.message : String(err));
      }
    }
  }

  function disconnectObserver() {
    if (mutationTimer) {
      clearTimeout(mutationTimer);
      mutationTimer = null;
    }
    pendingRoots = [];
    if (observer) {
      observer.disconnect();
      observer = null;
    }
  }

  function installObserver(token) {
    if (observer || typeof MutationObserver !== 'function') return;
    observer = new MutationObserver(function (mutations) {
      if (!active || token !== sessionToken) return;
      for (let i = 0; i < mutations.length; i++) {
        const added = mutations[i].addedNodes;
        if (!added) continue;
        for (let j = 0; j < added.length; j++) {
          const n = added[j];
          if (n.nodeType === 1 && n.getAttribute && n.getAttribute(BI_ATTR) === '1') continue;
          if (n.nodeType === 1 || n.nodeType === 3) pendingRoots.push(n);
        }
      }
      if (pendingRoots.length && !mutationTimer) {
        mutationTimer = setTimeout(function () {
          mutationTimer = null;
          if (!active || token !== sessionToken) return;
          const batch = pendingRoots.splice(0, pendingRoots.length);
          const capped = batch.length > 120 ? [document.body || document] : batch;
          if (!translating) {
            processRoots(capped, token);
          }
        }, 400);
      }
    });
    const root = document.body || document.documentElement;
    if (root) {
      observer.observe(root, { childList: true, subtree: true });
    }
  }

  function cancelPendingRequests() {
    pendingRequests.forEach(function (entry) {
      try { entry.reject(new Error('Cancelled')); } catch (_) {}
    });
    pendingRequests.clear();
  }

  function restore() {
    sessionToken += 1;
    active = false;
    translating = false;
    disconnectObserver();
    cancelPendingRequests();

    for (let i = 0; i < modifiedTexts.length; i++) {
      const rec = modifiedTexts[i];
      try {
        if (rec.node && rec.node.parentNode) {
          rec.node.nodeValue = rec.orig;
        }
      } catch (_) {}
    }
    modifiedTexts = [];
    modifiedTextSet = new WeakSet();

    for (let i = 0; i < bilingualNodes.length; i++) {
      const el = bilingualNodes[i];
      try {
        if (el && el.parentNode) el.parentNode.removeChild(el);
      } catch (_) {}
    }
    bilingualNodes = [];
    translatedBiElements = new WeakSet();
    removeStyle();
    emitStatus();
  }

  function start(opts) {
    const nextLang = (opts && opts.targetLang) || 'zh-Hans';
    const nextBi = !!(opts && opts.bilingual);
    if (active) {
      restore();
    }
    currentTargetLang = nextLang;
    currentBilingual = nextBi;
    active = true;
    const token = ++sessionToken;
    installObserver(token);
    const root = document.body || document.documentElement;
    processRoots(root ? [root] : [], token);
  }

  function setBilingual(b) {
    const nextBi = !!b;
    if (nextBi === currentBilingual) return;
    if (!active) {
      currentBilingual = nextBi;
      return;
    }
    const lang = currentTargetLang;
    restore();
    start({ targetLang: lang, bilingual: nextBi });
  }

  window.__webmultiTranslateResolve = function (requestId, translations, error) {
    const entry = pendingRequests.get(requestId);
    if (!entry) return;
    pendingRequests.delete(requestId);
    if (error) {
      entry.reject(new Error(String(error)));
    } else {
      entry.resolve(Array.isArray(translations) ? translations : []);
    }
  };

  window.__webmultiPageTranslate = {
    start: start,
    restore: restore,
    setBilingual: setBilingual,
    isActive: function () { return active; },
    isTranslating: function () { return translating; }
  };
})();
