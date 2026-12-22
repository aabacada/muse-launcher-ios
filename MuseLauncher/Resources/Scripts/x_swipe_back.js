/*
 * X.com Mid-Screen Swipe-Right Back Gesture for 网页多开 (WebMultiOpen)
 * Triggers the top-left Back button when swiping right anywhere in the middle of the screen,
 * with a translucent left-edge arrow pill indicator and conflict guards for scrolling,
 * carousels, zoom gestures, text selection, and inputs.
 */
(function () {
  if (typeof window === 'undefined' || typeof document === 'undefined') return;
  if (window.__webmultiXSwipeBackInstalled === true) return;
  window.__webmultiXSwipeBackInstalled = true;
  if (typeof window.__webmultiXSwipeBackEnabled !== 'boolean') {
    window.__webmultiXSwipeBackEnabled = true;
  }

  const EDGE_GUARD_PX = 20;
  const LOCK_DIST_PX = 12;
  const SHOW_PILL_PX = 18;
  const TRIGGER_PX = 86;
  const FLICK_MIN_PX = 52;
  const FLICK_VELOCITY = 0.55; // px/ms

  let pill = null;
  let pillSvg = null;
  let active = false;
  let locked = false;
  let rejected = false;
  let startX = 0;
  let startY = 0;
  let startTime = 0;
  let lastX = 0;
  let backBtn = null;
  let hideTimer = null;

  function isDarkPage() {
    try {
      const bg = window.getComputedStyle(document.body || document.documentElement).backgroundColor || '';
      const m = bg.match(/rgba?\((\d+),\s*(\d+),\s*(\d+)/);
      if (m) {
        const lum = 0.299 * Number(m[1]) + 0.587 * Number(m[2]) + 0.114 * Number(m[3]);
        return lum < 128;
      }
    } catch (_) {}
    return window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches;
  }

  function ensurePill() {
    if (pill && pill.isConnected) return pill;
    pill = document.createElement('div');
    pill.id = 'webmulti-x-swipe-pill';
    pill.setAttribute('aria-hidden', 'true');
    Object.assign(pill.style, {
      position: 'fixed',
      left: '0',
      top: '50%',
      width: '42px',
      height: '48px',
      borderRadius: '0 24px 24px 0',
      display: 'flex',
      alignItems: 'center',
      justifyContent: 'center',
      pointerEvents: 'none',
      zIndex: '2147483640',
      opacity: '0',
      transform: 'translate3d(-48px, -50%, 0) scale(0.9)',
      transition: 'none',
      backdropFilter: 'blur(12px)',
      WebkitBackdropFilter: 'blur(12px)',
      boxShadow: '0 4px 16px rgba(0, 0, 0, 0.18)',
      border: '1px solid rgba(128, 128, 128, 0.22)',
      borderLeft: 'none'
    });

    const ns = 'http://www.w3.org/2000/svg';
    pillSvg = document.createElementNS(ns, 'svg');
    pillSvg.setAttribute('width', '20');
    pillSvg.setAttribute('height', '20');
    pillSvg.setAttribute('viewBox', '0 0 24 24');
    pillSvg.setAttribute('fill', 'none');
    pillSvg.setAttribute('stroke', 'currentColor');
    pillSvg.setAttribute('stroke-width', '2.5');
    pillSvg.setAttribute('stroke-linecap', 'round');
    pillSvg.setAttribute('stroke-linejoin', 'round');

    const path = document.createElementNS(ns, 'path');
    path.setAttribute('d', 'M15 18l-6-6 6-6');
    pillSvg.appendChild(path);
    pill.appendChild(pillSvg);

    const parent = document.body || document.documentElement;
    if (parent) parent.appendChild(pill);
    return pill;
  }

  function updatePill(dx, ready) {
    const el = ensurePill();
    if (hideTimer) {
      clearTimeout(hideTimer);
      hideTimer = null;
    }
    const dark = isDarkPage();
    const progress = Math.max(0, Math.min(1, (dx - SHOW_PILL_PX) / (TRIGGER_PX - SHOW_PILL_PX)));
    const translateX = -46 + progress * 46;
    const scale = ready ? 1.06 : (0.9 + progress * 0.1);

    el.style.transition = 'none';
    el.style.opacity = String(Math.min(1, progress * 1.15));
    el.style.transform = `translate3d(${translateX.toFixed(1)}px, -50%, 0) scale(${scale.toFixed(3)})`;
    if (ready) {
      el.style.background = 'rgba(29, 155, 240, 0.90)';
      el.style.color = '#ffffff';
    } else if (dark) {
      el.style.background = 'rgba(32, 35, 39, 0.80)';
      el.style.color = '#e7e9ea';
    } else {
      el.style.background = 'rgba(255, 255, 255, 0.86)';
      el.style.color = '#0f1419';
    }
  }

  function hidePill(animated) {
    if (!pill) return;
    if (hideTimer) {
      clearTimeout(hideTimer);
      hideTimer = null;
    }
    if (animated) {
      pill.style.transition = 'transform 180ms cubic-bezier(0.22, 1, 0.36, 1), opacity 160ms ease';
      pill.style.opacity = '0';
      pill.style.transform = 'translate3d(-48px, -50%, 0) scale(0.9)';
    } else {
      pill.style.transition = 'none';
      pill.style.opacity = '0';
      pill.style.transform = 'translate3d(-48px, -50%, 0) scale(0.9)';
    }
  }

  function isVisibleTopLeft(el) {
    if (!el || !el.isConnected) return false;
    try {
      const style = window.getComputedStyle(el);
      if (style.visibility === 'hidden' || style.display === 'none' || style.opacity === '0') return false;
      const r = el.getBoundingClientRect();
      return r.width > 0 && r.height > 0 && r.top >= -4 && r.top < 160 && r.left >= -4 && r.left < 160;
    } catch (_) {
      return false;
    }
  }

  function isElementAttached(el) {
    if (!el || !el.isConnected) return false;
    try {
      const style = window.getComputedStyle(el);
      return style.visibility !== 'hidden' && style.display !== 'none';
    } catch (_) {
      return false;
    }
  }

  const BACK_SELECTORS = [
    'button[data-testid="app-bar-back"]',
    '[data-testid="app-bar-close"]',
    '[data-testid="TopNavBar"] button[aria-label="Back"]',
    '[data-testid="TopNavBar"] button[aria-label="返回"]',
    'header button[aria-label="Back"]',
    'header button[aria-label="返回"]',
    '[role="dialog"] button[aria-label="Back"]',
    '[role="dialog"] button[aria-label="返回"]',
    '[role="dialog"] button[aria-label="Close"]',
    '[role="dialog"] button[aria-label="关闭"]',
    '[role="button"][aria-label="Back"]',
    '[role="button"][aria-label="返回"]',
    '[role="button"][aria-label="Close"]',
    '[role="button"][aria-label="关闭"]'
  ];

  function findBackButton(allowOffscreen) {
    for (let i = 0; i < BACK_SELECTORS.length; i++) {
      const list = document.querySelectorAll(BACK_SELECTORS[i]);
      for (let j = 0; j < list.length; j++) {
        const el = list[j];
        if (isVisibleTopLeft(el)) return el;
        if (allowOffscreen && isElementAttached(el)) return el;
      }
    }
    return null;
  }

  function canGoBackFallback() {
    if (!window.history || window.history.length <= 1) return false;
    const p = (window.location && window.location.pathname) ? window.location.pathname : '/';
    if (p === '/' || p === '/home' || p === '/explore' || p === '/notifications' || p === '/messages') {
      return false;
    }
    return true;
  }

  function isInteractiveTarget(target) {
    if (!target || target.nodeType !== 1) return false;
    try {
      if (target.closest('input, textarea, select, [contenteditable="true"], [role="slider"], input[type="range"]')) {
        return true;
      }
      if (window.getSelection && String(window.getSelection()).trim().length > 0) {
        return true;
      }
      // Avoid fighting multi-image carousels when viewing 2nd-4th photo
      if (/\/photo\/[2-4](?:$|[/?#])/.test(window.location.pathname || '')) {
        if (target.closest('[data-testid="swipe-to-dismiss"], [role="dialog"]')) {
          return true;
        }
      }
      // Avoid fighting horizontally scrollable containers that can still scroll left
      let cur = target;
      while (cur && cur !== document.body && cur !== document.documentElement) {
        if (cur.scrollWidth > cur.clientWidth + 4 && cur.scrollLeft > 0) {
          const ox = window.getComputedStyle(cur).overflowX;
          if (ox === 'auto' || ox === 'scroll') return true;
        }
        cur = cur.parentElement;
      }
    } catch (_) {}
    return false;
  }

  function resetState() {
    active = false;
    locked = false;
    rejected = false;
    backBtn = null;
  }

  window.addEventListener('touchstart', (e) => {
    resetState();
    if (!window.__webmultiXSwipeBackEnabled) return;
    if (!e.touches || e.touches.length !== 1) return;
    const t = e.touches[0];
    if (t.clientX < EDGE_GUARD_PX) return;
    if (isInteractiveTarget(e.target)) return;

    const btn = findBackButton(true);
    if (!btn && !canGoBackFallback()) return;

    active = true;
    backBtn = btn;
    startX = t.clientX;
    startY = t.clientY;
    lastX = t.clientX;
    startTime = Date.now();
  }, { passive: true, capture: true });

  window.addEventListener('touchmove', (e) => {
    if (!active || rejected) return;
    if (!e.touches || e.touches.length !== 1) {
      rejected = true;
      hidePill(true);
      return;
    }
    const t = e.touches[0];
    const dx = t.clientX - startX;
    const dy = t.clientY - startY;
    lastX = t.clientX;

    if (!locked) {
      if (Math.hypot(dx, dy) < LOCK_DIST_PX) return;
      if (dx > 0 && dx > Math.abs(dy) * 1.5) {
        locked = true;
      } else {
        rejected = true;
        return;
      }
    }

    if (dx <= SHOW_PILL_PX) {
      hidePill(false);
      return;
    }
    const elapsed = Math.max(1, Date.now() - startTime);
    const velocity = dx / elapsed;
    const ready = dx >= TRIGGER_PX || (dx >= FLICK_MIN_PX && velocity > FLICK_VELOCITY);
    updatePill(dx, ready);
  }, { passive: true, capture: true });

  window.addEventListener('touchend', () => {
    if (!active) return;
    const dx = lastX - startX;
    const elapsed = Math.max(1, Date.now() - startTime);
    const velocity = dx / elapsed;
    const shouldTrigger = locked && !rejected && (dx >= TRIGGER_PX || (dx >= FLICK_MIN_PX && velocity > FLICK_VELOCITY));
    const btn = backBtn;
    resetState();

    if (shouldTrigger) {
      hidePill(true);
      const liveBtn = (btn && isElementAttached(btn)) ? btn : findBackButton(true);
      if (liveBtn && typeof liveBtn.click === 'function') {
        liveBtn.click();
      } else if (window.history && window.history.length > 1) {
        window.history.back();
      }
    } else {
      hidePill(true);
    }
  }, { passive: true, capture: true });

  window.addEventListener('touchcancel', () => {
    resetState();
    hidePill(true);
  }, { passive: true, capture: true });
})();
