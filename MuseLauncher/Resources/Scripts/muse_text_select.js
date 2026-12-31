/*
 * Muse Chat Bubble "自由选词" (Free Text Select) Injector for 网页多开
 * Preserves Muse's native long-press menu and injects a "自由选词" / "Select Text"
 * option right after "复制" / "Copy". Tapping it intercepts the exact text copied
 * by Muse and opens a native iOS selectable text sheet (UITextView).
 */
(function () {
  if (typeof window === 'undefined' || typeof document === 'undefined') return;
  if (window.__webmultiMuseTextSelectInstalled === true) return;
  window.__webmultiMuseTextSelectInstalled = true;

  var ITEM_ATTR = 'data-webmulti-select-item';
  var MENU_ATTR = 'data-webmulti-select-menu';
  var COPY_LABELS = new Set(['复制', 'copy', '复制文本', 'copy text', 'copy message']);
  var CUE_LABELS = ['回复', 'reply', '共享页面', 'share', '查看来源', 'view sources', 'sources', '转发', 'forward', '删除', 'delete'];
  var EMOJI_CUES = ['👍', '❤', '😂', '😮', '😢', '🙏'];

  var lastBubbleText = '';
  var lastBubbleTs = 0;
  var scanTimer = null;

  function labelText() {
    return window.__webmultiMuseTextSelectLang === 'en' ? 'Select Text' : '自由选词';
  }

  function normText(s) {
    return String(s || '').replace(/\s+/g, ' ').trim();
  }

  function isInsideMenu(el) {
    if (!el || !el.closest) return false;
    return Boolean(el.closest('[' + ITEM_ATTR + '="1"], [' + MENU_ATTR + '="1"], [role="menu"], [role="dialog"]'));
  }

  function isGoodBubbleElement(el) {
    if (!el || el.nodeType !== 1) return false;
    var tag = (el.tagName || '').toUpperCase();
    if (tag === 'BODY' || tag === 'HTML' || tag === 'MAIN' || tag === 'HEADER' || tag === 'NAV' || tag === 'FOOTER') {
      return false;
    }
    var txt = normText(el.innerText || el.textContent);
    if (!txt || txt.length > 16000) return false;
    var rect;
    try {
      rect = el.getBoundingClientRect();
    } catch (_) {
      return false;
    }
    if (!rect || rect.width < 20 || rect.height < 14) return false;
    var vh = window.innerHeight || 800;
    if (rect.height > vh * 2.5) return false;
    return true;
  }

  function findNearbyBubbleText(target) {
    if (!target || target.nodeType !== 1) return '';
    // If user tapped a small "..." more button below a bubble, inspect preceding siblings/ancestors.
    var btn = target.closest ? target.closest('button, [role="button"]') : null;
    if (btn) {
      var btnTxt = normText(btn.innerText || btn.textContent);
      if (btnTxt === '' || btnTxt === '...' || btnTxt === '…' || btnTxt === '⋯') {
        var cur = btn;
        for (var d = 0; d < 5 && cur; d++) {
          var prev = cur.previousElementSibling;
          while (prev) {
            if (!isInsideMenu(prev) && isGoodBubbleElement(prev)) {
              var pt = String(prev.innerText || prev.textContent || '').trim();
              if (pt.length >= 2) return pt;
            }
            prev = prev.previousElementSibling;
          }
          cur = cur.parentElement;
        }
      }
    }

    var el = target;
    for (var depth = 0; depth < 10 && el; depth++) {
      if (isGoodBubbleElement(el)) {
        var t = String(el.innerText || el.textContent || '').trim();
        if (t.length >= 2) return t;
      }
      el = el.parentElement;
    }
    return '';
  }

  function recordTouchTarget(e) {
    if (!e || !e.target) return;
    if (isInsideMenu(e.target)) return;
    var txt = findNearbyBubbleText(e.target);
    if (txt) {
      lastBubbleText = txt;
      lastBubbleTs = Date.now();
    }
    scheduleScan(80);
    scheduleScan(280);
    scheduleScan(560);
  }

  function menuHasMuseCue(container) {
    var txt = normText(container.innerText || container.textContent);
    if (!txt || txt.length > 600) return false;
    var lower = txt.toLowerCase();
    for (var i = 0; i < CUE_LABELS.length; i++) {
      if (lower.indexOf(CUE_LABELS[i]) !== -1) return true;
    }
    for (var j = 0; j < EMOJI_CUES.length; j++) {
      if (txt.indexOf(EMOJI_CUES[j]) !== -1) return true;
    }
    return false;
  }

  function findMenuContainer(copyItem) {
    var cur = copyItem.parentElement;
    for (var depth = 0; depth < 5 && cur; depth++) {
      var tag = (cur.tagName || '').toUpperCase();
      if (tag === 'BODY' || tag === 'HTML' || tag === 'MAIN') break;
      if (menuHasMuseCue(cur)) {
        return cur;
      }
      cur = cur.parentElement;
    }
    return null;
  }

  function replaceLabelText(root, newLabel) {
    var walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT, null);
    var node;
    var replaced = false;
    while ((node = walker.nextNode())) {
      var t = normText(node.nodeValue);
      if (t && COPY_LABELS.has(t.toLowerCase())) {
        node.nodeValue = newLabel;
        replaced = true;
        break;
      }
    }
    if (!replaced) {
      var fallback = document.createElement('span');
      fallback.textContent = newLabel;
      root.appendChild(fallback);
    }
  }

  function replaceIconSvg(root) {
    var oldSvg = root.querySelector ? root.querySelector('svg') : null;
    if (!oldSvg) return;
    var ns = 'http://www.w3.org/2000/svg';
    var svg = document.createElementNS(ns, 'svg');
    svg.setAttribute('viewBox', '0 0 24 24');
    svg.setAttribute('fill', 'none');
    svg.setAttribute('stroke', 'currentColor');
    svg.setAttribute('stroke-width', '2');
    svg.setAttribute('stroke-linecap', 'round');
    svg.setAttribute('stroke-linejoin', 'round');
    svg.setAttribute('aria-hidden', 'true');
    var w = oldSvg.getAttribute('width');
    var h = oldSvg.getAttribute('height');
    var cls = oldSvg.getAttribute('class');
    if (w) svg.setAttribute('width', w);
    if (h) svg.setAttribute('height', h);
    if (cls) svg.setAttribute('class', cls);
    svg.style.cssText = oldSvg.style ? oldSvg.style.cssText : '';

    var paths = [
      'M4 7V5a1 1 0 0 1 1-1h2',
      'M17 4h2a1 1 0 0 1 1 1v2',
      'M20 17v2a1 1 0 0 1-1 1h-2',
      'M7 20H5a1 1 0 0 1-1-1v-2',
      'M9 9h6',
      'M9 13h6',
      'M9 17h4'
    ];
    for (var i = 0; i < paths.length; i++) {
      var p = document.createElementNS(ns, 'path');
      p.setAttribute('d', paths[i]);
      svg.appendChild(p);
    }
    if (oldSvg.parentNode) {
      oldSvg.parentNode.replaceChild(svg, oldSvg);
    }
  }

  function postTextToNative(text) {
    var clean = String(text || '').trim();
    if (!clean) return false;
    try {
      if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.MuseTextSelect) {
        window.webkit.messageHandlers.MuseTextSelect.postMessage({ text: clean });
        return true;
      }
    } catch (_) {}
    return false;
  }

  function closeMenuViaEscape() {
    try {
      var opts = { key: 'Escape', code: 'Escape', keyCode: 27, which: 27, bubbles: true, cancelable: true };
      document.dispatchEvent(new KeyboardEvent('keydown', opts));
      document.dispatchEvent(new KeyboardEvent('keyup', opts));
    } catch (_) {}
  }

  function captureAndOpenSheet(copyBtn, menuContainer) {
    var sent = false;
    var finished = false;
    var origWriteText = null;
    var origClipboard = navigator.clipboard;
    var origExecCommand = document.execCommand;
    var copyHandler = null;
    var fallbackTimer = null;

    function restore() {
      if (finished) return;
      finished = true;
      if (fallbackTimer) {
        clearTimeout(fallbackTimer);
        fallbackTimer = null;
      }
      if (origClipboard && origWriteText !== null) {
        try {
          origClipboard.writeText = origWriteText;
        } catch (_) {}
      }
      if (origExecCommand) {
        try {
          document.execCommand = origExecCommand;
        } catch (_) {}
      }
      if (copyHandler) {
        try {
          document.removeEventListener('copy', copyHandler, true);
        } catch (_) {}
      }
    }

    function deliver(text) {
      if (sent) return;
      var clean = String(text || '').trim();
      if (!clean) return;
      sent = true;
      restore();
      postTextToNative(clean);
    }

    // 1. Intercept navigator.clipboard.writeText temporarily so user clipboard is untouched.
    if (origClipboard && typeof origClipboard.writeText === 'function') {
      origWriteText = origClipboard.writeText;
      try {
        origClipboard.writeText = function (val) {
          var s = String(val == null ? '' : val);
          if (s.trim()) {
            deliver(s);
            return Promise.resolve();
          }
          return origWriteText.apply(origClipboard, arguments);
        };
      } catch (_) {
        origWriteText = null;
      }
    }

    // 2. Intercept legacy copy event / execCommand('copy') fallback.
    copyHandler = function (ev) {
      try {
        var sel = window.getSelection ? String(window.getSelection()) : '';
        if (sel && sel.trim()) {
          ev.preventDefault();
          deliver(sel);
        }
      } catch (_) {}
    };
    try {
      document.addEventListener('copy', copyHandler, true);
    } catch (_) {}

    if (typeof origExecCommand === 'function') {
      try {
        document.execCommand = function (cmd) {
          if (String(cmd || '').toLowerCase() === 'copy') {
            var sel = window.getSelection ? String(window.getSelection()) : '';
            if (sel && sel.trim()) {
              deliver(sel);
              return true;
            }
          }
          return origExecCommand.apply(document, arguments);
        };
      } catch (_) {}
    }

    // 3. Click Muse's original Copy item to close menu cleanly & extract exact text.
    try {
      copyBtn.click();
    } catch (_) {}

    // 4. Fallback if Muse didn't call clipboard APIs within 250ms.
    fallbackTimer = setTimeout(function () {
      var fallbackText = '';
      if (lastBubbleText && (Date.now() - lastBubbleTs) < 15000) {
        fallbackText = lastBubbleText;
      }
      restore();
      if (!sent && fallbackText) {
        sent = true;
        postTextToNative(fallbackText);
      }
      if (menuContainer && menuContainer.isConnected) {
        closeMenuViaEscape();
      }
    }, 250);

    // Hard safety restore after 350ms regardless.
    setTimeout(restore, 350);
  }

  function injectIntoMenu(copyItem, container) {
    if (!copyItem || !container) return;
    if (container.querySelector('[' + ITEM_ATTR + '="1"]')) return;
    container.setAttribute(MENU_ATTR, '1');

    var clone = copyItem.cloneNode(true);
    clone.setAttribute(ITEM_ATTR, '1');
    clone.removeAttribute('id');
    replaceLabelText(clone, labelText());
    replaceIconSvg(clone);

    function onActivate(ev) {
      ev.preventDefault();
      ev.stopPropagation();
      if (typeof ev.stopImmediatePropagation === 'function') {
        ev.stopImmediatePropagation();
      }
      captureAndOpenSheet(copyItem, container);
    }

    clone.addEventListener('click', onActivate, true);
    copyItem.insertAdjacentElement('afterend', clone);
  }

  function scanMenus() {
    if (!document.body) return;
    var candidates = document.querySelectorAll('button, [role="menuitem"], [role="button"], li');
    for (var i = 0; i < candidates.length; i++) {
      var el = candidates[i];
      if (el.getAttribute && el.getAttribute(ITEM_ATTR) === '1') continue;
      var txt = normText(el.innerText || el.textContent).toLowerCase();
      if (!COPY_LABELS.has(txt)) continue;
      var rect;
      try {
        rect = el.getBoundingClientRect();
      } catch (_) {
        continue;
      }
      if (!rect || rect.width < 30 || rect.height < 18 || rect.height > 88) continue;
      var container = findMenuContainer(el);
      if (container) {
        injectIntoMenu(el, container);
      }
    }
  }

  function scheduleScan(delay) {
    if (scanTimer) clearTimeout(scanTimer);
    scanTimer = setTimeout(function () {
      scanTimer = null;
      scanMenus();
    }, delay || 40);
  }

  document.addEventListener('touchstart', recordTouchTarget, { passive: true, capture: true });
  document.addEventListener('pointerdown', recordTouchTarget, { passive: true, capture: true });
  document.addEventListener('contextmenu', recordTouchTarget, { passive: true, capture: true });
  document.addEventListener('click', function (e) {
    if (!isInsideMenu(e.target)) {
      recordTouchTarget(e);
    }
  }, { passive: true, capture: true });

  var observer = new MutationObserver(function () {
    scheduleScan(40);
  });
  function startObserve() {
    if (document.body) {
      observer.observe(document.body, { childList: true, subtree: true });
      scheduleScan(120);
    } else {
      setTimeout(startObserve, 100);
    }
  }
  startObserve();
})();
