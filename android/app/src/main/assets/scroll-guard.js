// Reading-history scroll guard (upstream cb5e8d2 desktop, ported to
// mobile): while the user reads older messages, suppress Muse web's
// unsolicited programmatic scroll-to-bottom. Identical script on iOS
// (embedded in WebViewManager.swift, ScrollGuardScript) and Android
// (assets/scroll-guard.js); keep the two copies in sync.
(() => {
  try {
    if (location.protocol !== 'https:') return;
    if (window !== window.top) return;
    const host = (location.hostname || '').toLowerCase();
    if (host !== 'muse.ai' && !host.endsWith('.muse.ai')) return;
  // Reading-history scroll guard: suppresses Muse web's unsolicited scroll-to-bottom yanks while user is reading older messages
  (() => {
    if (window.__museScrollGuardInstalled) return;
    window.__museScrollGuardInstalled = true;
    let userReadingHistory = false;
    let lockedScroller = null;
    let lastUserScrollInputTs = 0;
    let lastUserClickTs = 0;
    let lastPath = location.pathname + location.search;

    const isMainFeedScroller = (el) => {
      if (!el || el.nodeType !== 1 || !el.isConnected) return false;
      if (el === document.body || el === document.documentElement) return false;
      if (el.closest && el.closest('nav, aside, header, footer, form, [role="dialog"], [role="menu"], [contenteditable]')) return false;
      const ch = el.clientHeight || 0;
      const sh = el.scrollHeight || 0;
      if (ch < 200 || sh <= ch + 80) return false;
      try {
        const r = el.getBoundingClientRect();
        if (r.width < 240) return false;
        const st = getComputedStyle(el);
        return /(auto|scroll|overlay)/.test(st.overflowY || st.overflow || '');
      } catch (_) {
        return false;
      }
    };
    const distFromBottom = (el) => Math.max(0, (el.scrollHeight || 0) - (el.scrollTop || 0) - (el.clientHeight || 0));
    const findFeedFromTarget = (node) => {
      let cur = node && node.nodeType === 1 ? node : node?.parentElement;
      for (let d = 0; cur && d < 18; d++, cur = cur.parentElement) {
        if (isMainFeedScroller(cur)) return cur;
      }
      return null;
    };
    const resetIfRouteChanged = () => {
      const curPath = location.pathname + location.search;
      if (curPath !== lastPath) {
        lastPath = curPath;
        userReadingHistory = false;
        lockedScroller = null;
      }
    };

    document.addEventListener('wheel', (ev) => {
      resetIfRouteChanged();
      lastUserScrollInputTs = Date.now();
      const sc = findFeedFromTarget(ev.target);
      if (!sc) return;
      if (ev.deltaY < 0) {
        if (distFromBottom(sc) > 60) {
          userReadingHistory = true;
          lockedScroller = sc;
        }
      } else if (ev.deltaY > 0 && distFromBottom(sc) < 48) {
        userReadingHistory = false;
      }
    }, { capture: true, passive: true });

    document.addEventListener('touchmove', () => {
      lastUserScrollInputTs = Date.now();
    }, { capture: true, passive: true });

    document.addEventListener('pointerdown', (ev) => {
      lastUserScrollInputTs = Date.now();
      lastUserClickTs = Date.now();
      const btn = ev.target && ev.target.closest ? ev.target.closest('button, [role="button"]') : null;
      if (btn) {
        const lbl = ((btn.getAttribute('aria-label') || '') + ' ' + (btn.getAttribute('title') || '') + ' ' + (btn.textContent || '')).toLowerCase();
        if (/send|submit|bottom|latest|发送|提交|回到底部|最新/.test(lbl)) {
          userReadingHistory = false;
        }
      }
    }, { capture: true, passive: true });

    document.addEventListener('keydown', (ev) => {
      const t = ev.target;
      const inInput = Boolean(t && (t.tagName === 'TEXTAREA' || t.tagName === 'INPUT' || t.isContentEditable));
      if (inInput && ev.key === 'Enter' && !ev.shiftKey) {
        userReadingHistory = false;
        return;
      }
      if (!inInput && (ev.key === 'PageUp' || ev.key === 'ArrowUp' || ev.key === 'Home')) {
        lastUserScrollInputTs = Date.now();
      }
    }, { capture: true, passive: true });

    document.addEventListener('scroll', (ev) => {
      resetIfRouteChanged();
      const sc = ev.target;
      if (!isMainFeedScroller(sc)) return;
      const d = distFromBottom(sc);
      if (d < 48) {
        userReadingHistory = false;
      } else if (d > 140 && Date.now() - lastUserScrollInputTs < 450) {
        userReadingHistory = true;
        lockedScroller = sc;
      }
    }, { capture: true, passive: true });

    const shouldBlockProgrammaticScroll = (targetEl, isDownward) => {
      resetIfRouteChanged();
      if (!userReadingHistory) return false;
      if (Date.now() - lastUserClickTs < 240) return false;
      if (!lockedScroller || !lockedScroller.isConnected) {
        userReadingHistory = false;
        lockedScroller = null;
        return false;
      }
      if (distFromBottom(lockedScroller) < 60) {
        userReadingHistory = false;
        return false;
      }
      if (!isDownward) return false;
      return targetEl === lockedScroller || lockedScroller.contains(targetEl);
    };

    const origScrollIntoView = Element.prototype.scrollIntoView;
    if (typeof origScrollIntoView === 'function') {
      Element.prototype.scrollIntoView = function(...args) {
        if (shouldBlockProgrammaticScroll(this, true)) return;
        return origScrollIntoView.apply(this, args);
      };
    }
    const origScrollTo = Element.prototype.scrollTo;
    if (typeof origScrollTo === 'function') {
      Element.prototype.scrollTo = function(...args) {
        let targetTop = null;
        if (args.length >= 2 && typeof args[1] === 'number') targetTop = args[1];
        else if (args[0] && typeof args[0] === 'object' && typeof args[0].top === 'number') targetTop = args[0].top;
        const isDownward = targetTop !== null && targetTop > (this.scrollTop || 0) + 40;
        if (shouldBlockProgrammaticScroll(this, isDownward)) return;
        return origScrollTo.apply(this, args);
      };
    }
  })();
  } catch (_) {}
})();
