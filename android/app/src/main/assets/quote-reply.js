// Floating quote-reply pill on text selection in the muse.ai chat
// (upstream cd98a53 desktop, adapted for touch): select text in a
// message, tap the pill, the selection lands in the composer as a
// "> " quote block — nothing is sent. Identical script on iOS
// (embedded in WebViewManager.swift, QuoteReplyScript) and Android
// (assets/quote-reply.js); keep the two copies in sync.
// Touch adaptation vs desktop: mouseup/keyup never fire for a
// long-press selection, so the pill is driven by touchend /
// pointerup + a debounced selectionchange, sits BELOW the selection
// when there is room (the native Copy callout owns the space above),
// and is a 44px-class touch target. The native selection callout
// still appears; the pill is an extra action, not a replacement.
(() => {
  try {
    if (location.protocol !== 'https:') return;
    if (window !== window.top) return;
    const host = (location.hostname || '').toLowerCase();
    if (host !== 'muse.ai' && !host.endsWith('.muse.ai')) return;
    if (window.__museQuotePopInstalled) return;
    window.__museQuotePopInstalled = true;
    let __qText = '';
    let __qTimer = null;
    const ensureQuotePop = () => {
      let btn = document.getElementById('__muse_quote_pop__');
      if (btn) return btn;
      btn = document.createElement('button');
      btn.id = '__muse_quote_pop__';
      btn.type = 'button';
      btn.textContent = '↩ Quote';
      Object.assign(btn.style, {
        position: 'fixed', zIndex: '2147483645', display: 'none', alignItems: 'center', gap: '4px',
        padding: '10px 16px', minHeight: '44px', borderRadius: '999px',
        border: '1px solid rgba(255,255,255,0.16)',
        background: 'rgba(20, 23, 31, 0.94)', color: '#ffffff', fontSize: '14px', fontWeight: '500',
        lineHeight: '1.2', cursor: 'pointer', boxShadow: '0 8px 24px rgba(0,0,0,0.28)',
        userSelect: 'none', WebkitUserSelect: 'none', transform: 'translateX(-50%)',
        WebkitTapHighlightColor: 'transparent', touchAction: 'manipulation',
        fontFamily: '-apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif'
      });
      // Keep the selection alive until the click lands: a tap that
      // first collapses the selection would quote nothing.
      const keepSelection = (ev) => { ev.preventDefault(); ev.stopPropagation(); };
      btn.addEventListener('touchstart', keepSelection, { passive: false });
      btn.addEventListener('pointerdown', keepSelection);
      btn.addEventListener('mousedown', keepSelection);
      btn.addEventListener('click', (ev) => {
        ev.preventDefault();
        ev.stopPropagation();
        const text = __qText;
        hideQuotePop();
        if (text) insertQuotedText(text);
      });
      document.documentElement.appendChild(btn);
      return btn;
    };
    const hideQuotePop = () => {
      __qText = '';
      const btn = document.getElementById('__muse_quote_pop__');
      if (btn && btn.style.display !== 'none') btn.style.display = 'none';
    };
    const isInsideEditable = (node) => {
      let cur = node && node.nodeType === 1 ? node : (node ? node.parentElement : null);
      while (cur) {
        if (cur.id === '__muse_quote_pop__' || cur.id === '__muse_slash_palette__') return true;
        const tag = (cur.tagName || '').toUpperCase();
        if (tag === 'INPUT' || tag === 'TEXTAREA') return true;
        if (cur.getAttribute && (cur.getAttribute('contenteditable') === 'true'
            || cur.getAttribute('role') === 'textbox')) return true;
        cur = cur.parentElement;
      }
      return false;
    };
    const findComposer = () => {
      const cands = Array.from(document.querySelectorAll(
        'textarea:not([disabled]):not([readonly]), [contenteditable="true"][role="textbox"], [contenteditable="true"]'));
      let best = null;
      let bestScore = -1;
      for (const el of cands) {
        if (el.closest && el.closest('#__muse_quote_pop__, #__muse_slash_palette__')) continue;
        const r = el.getBoundingClientRect();
        if (r.width < 80 || r.height < 18 || r.bottom <= 0 || r.top >= window.innerHeight) continue;
        const score = r.top * 2 + r.width;
        if (score > bestScore) { bestScore = score; best = el; }
      }
      return best;
    };
    const insertQuotedText = (raw) => {
      const cleaned = String(raw || '').replace(/\r\n/g, '\n')
        .split('\n').map((l) => l.trim()).filter(Boolean).join('\n');
      if (!cleaned) return;
      const clipped = cleaned.length > 600 ? cleaned.slice(0, 600) + '…' : cleaned;
      const quoteBlock = clipped.split('\n').map((l) => '> ' + l).join('\n') + '\n\n';
      const composer = findComposer();
      if (!composer) return;
      composer.focus();
      if (composer.tagName === 'TEXTAREA') {
        const cur = composer.value || '';
        const nextVal = cur.trim() ? (quoteBlock + cur) : quoteBlock;
        const desc = Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, 'value');
        if (desc && desc.set) desc.set.call(composer, nextVal); else composer.value = nextVal;
        composer.dispatchEvent(new Event('input', { bubbles: true }));
        try { window.getSelection().removeAllRanges(); } catch (_) {}
        try { composer.setSelectionRange(nextVal.length, nextVal.length); } catch (_) {}
      } else {
        const cur = (composer.innerText || composer.textContent || '').trim();
        const nextVal = cur ? (quoteBlock + cur) : quoteBlock;
        let applied = false;
        try {
          document.execCommand('selectAll', false, null);
          applied = document.execCommand('insertText', false, nextVal);
        } catch (_) {}
        if (!applied || !(composer.textContent || '').includes(clipped.slice(0, 12))) {
          composer.textContent = nextVal;
          composer.dispatchEvent(new Event('input', { bubbles: true }));
        }
        try {
          const range = document.createRange();
          range.selectNodeContents(composer);
          range.collapse(false);
          const sel = window.getSelection();
          if (sel) { sel.removeAllRanges(); sel.addRange(range); }
        } catch (_) {}
      }
    };
    const quoteLabel = () => {
      const lang = (document.documentElement.lang || navigator.language || '').toLowerCase();
      if (lang.startsWith('id')) return '↩ Kutip';
      if (lang.startsWith('zh-tw') || lang.startsWith('zh-hk') || lang.startsWith('zh-hant')) return '↩ 引用回覆';
      if (lang.startsWith('zh')) return '↩ 引用回复';
      return '↩ Quote';
    };
    const updateQuotePop = () => {
      try {
        const sel = window.getSelection();
        if (!sel || sel.isCollapsed || sel.rangeCount === 0) { hideQuotePop(); return; }
        if (isInsideEditable(sel.anchorNode) || isInsideEditable(sel.focusNode)) { hideQuotePop(); return; }
        const text = (sel.toString() || '').trim();
        if (text.length < 2 || text.length > 2000) { hideQuotePop(); return; }
        const rect = sel.getRangeAt(0).getBoundingClientRect();
        if (!rect || (rect.width < 2 && rect.height < 2)) { hideQuotePop(); return; }
        __qText = text;
        const btn = ensureQuotePop();
        btn.textContent = quoteLabel();
        btn.setAttribute('aria-label', quoteLabel().replace(/^↩\s*/, ''));
        const cx = Math.max(64, Math.min(window.innerWidth - 64, rect.left + rect.width / 2));
        // Below the selection when it fits (native callout is above);
        // above only near the bottom of the viewport.
        const top = (rect.bottom + 56 < window.innerHeight)
          ? (rect.bottom + 8)
          : Math.max(8, rect.top - 52);
        btn.style.left = Math.round(cx) + 'px';
        btn.style.top = Math.round(top) + 'px';
        btn.style.display = 'inline-flex';
      } catch (_) {
        hideQuotePop();
      }
    };
    const scheduleQuotePop = (delay) => {
      if (__qTimer) clearTimeout(__qTimer);
      __qTimer = setTimeout(() => { __qTimer = null; updateQuotePop(); }, delay || 60);
    };
    const isPillEvent = (ev) => Boolean(ev.target && ev.target.closest
      && ev.target.closest('#__muse_quote_pop__'));
    document.addEventListener('touchend', (ev) => {
      if (isPillEvent(ev)) return;
      scheduleQuotePop(250);
    }, { passive: true });
    document.addEventListener('pointerup', (ev) => {
      if (isPillEvent(ev)) return;
      scheduleQuotePop(120);
    });
    document.addEventListener('mouseup', (ev) => {
      if (isPillEvent(ev)) return;
      scheduleQuotePop(60);
    });
    document.addEventListener('keyup', (ev) => {
      if (ev.key === 'Escape') { hideQuotePop(); return; }
      if (ev.shiftKey) scheduleQuotePop(60);
    });
    document.addEventListener('pointerdown', (ev) => {
      if (isPillEvent(ev)) return;
      hideQuotePop();
    });
    document.addEventListener('scroll', hideQuotePop, true);
    window.addEventListener('resize', hideQuotePop);
    window.addEventListener('popstate', hideQuotePop);
    window.addEventListener('hashchange', hideQuotePop);
    document.addEventListener('selectionchange', () => {
      try {
        const sel = window.getSelection();
        if (!sel || sel.isCollapsed) hideQuotePop();
        else scheduleQuotePop(350);
      } catch (_) {}
    });
  } catch (_) {}
})();
