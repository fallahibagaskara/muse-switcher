(() => {
  try {
    const isVis = (el, minW = 14, minH = 14) => {
      if (!el || !el.isConnected) return false;
      const r = el.getBoundingClientRect();
      if (r.width < minW || r.height < minH) return false;
      try {
        const st = getComputedStyle(el);
        if (st.display === 'none' || st.visibility === 'hidden' || parseFloat(st.opacity) < 0.05) return false;
      } catch (_) {}
      return true;
    };
    const clean = (s) => String(s || '').replace(/\s+/g, ' ').trim();
    const labelOf = (el) => clean((el.innerText || '').split(/\r?\n/)[0] || '')
      || clean(el.getAttribute('aria-label') || el.getAttribute('title') || '');
    const ariaOf = (el) => clean(el.getAttribute('aria-label') || el.getAttribute('title') || '');
    // Drawer/section entries only. Bare 副聊天室/副聊天室選項/聊天室 opens
    // the side-chat list; 新副聊天室 is a create action and 主要聊天室 is
    // main-chat navigation, so neither is ever clicked here. Existing chat
    // titles never match these anchored labels.
    const NEW_SIDE_RE = /^(?:(?:副聊天室|旁聊)\s*[+＋]|[+＋]\s*(?:副聊天室|旁聊)|(?:新建|建立|新增|开始|開始|发起|發起|开启|開啟|创建|創建|开|開)\s*新?(?:副聊天室|旁聊)|新(?:副聊天室|旁聊)|(?:new|create|start|open)\s+side\s+(?:chat|conversation|thread))\s*[+＋›>]?$/i;
    const DRAWER_ENTRIES = [
      { kind: 'side_chat_options', re: /^(?:副聊天室選項|副聊天室选项|旁聊選項|旁聊选项|side\s*chat\s*options?)$/i },
      { kind: 'side_chat_section', re: /^(?:副聊天室|旁聊|子对话|子對話|侧边对话|側邊對話|全部旁聊|全部副聊天室|Side\s*chats?|Side\s*threads?|Threads?)$/i },
      { kind: 'chat_section', re: /^(?:聊天室|聊天室選項|聊天室选项|Chats?)$/i },
    ];
    const MENU_BTN_RE = /(?:副聊天室|聊天室|旁聊|side\s*chat|thread|sidebar|drawer|menu|侧边栏|側邊欄|菜单|選單|会话列表|對話列表)/i;
    const clickEl = (el) => {
      const rect = el.getBoundingClientRect();
      const base = { bubbles: true, cancelable: true, view: window,
        clientX: rect.width > 0 ? Math.round(rect.left + rect.width / 2) : 1,
        clientY: rect.height > 0 ? Math.round(rect.top + rect.height / 2) : 1, button: 0 };
      try { el.scrollIntoView({ block: 'center', inline: 'center' }); } catch (_) {}
      try { el.focus(); } catch (_) {}
      try {
        if (typeof PointerEvent === 'function') {
          el.dispatchEvent(new PointerEvent('pointerdown', { ...base, pointerId: 1, pointerType: 'mouse', isPrimary: true, buttons: 1 }));
        }
      } catch (_) {}
      try { el.dispatchEvent(new MouseEvent('mousedown', { ...base, buttons: 1 })); } catch (_) {}
      try {
        if (typeof PointerEvent === 'function') {
          el.dispatchEvent(new PointerEvent('pointerup', { ...base, pointerId: 1, pointerType: 'mouse', isPrimary: true, buttons: 0 }));
        }
      } catch (_) {}
      try { el.dispatchEvent(new MouseEvent('mouseup', { ...base, buttons: 0 })); } catch (_) {}
      try {
        if (typeof el.click === 'function') el.click();
        else el.dispatchEvent(new MouseEvent('click', base));
      } catch (_) {}
    };

    const clickables = Array.from(document.querySelectorAll('button, a, [role="button"], [role="tab"], [role="menuitem"], summary, div[tabindex="0"]'))
      .filter((el) => isVis(el, 16, 16) && !el.disabled && el.getAttribute('aria-disabled') !== 'true');
    // If a create entry is already visible, the drawer/section is open;
    // clicking the section toggle again could close it.
    const newSideBtn = clickables.find((el) => NEW_SIDE_RE.test(labelOf(el)) || NEW_SIDE_RE.test(ariaOf(el)));
    if (newSideBtn) {
      return JSON.stringify({ ok: true, clicked: false, alreadyOpen: true, kind: 'new_side_chat_visible', label: labelOf(newSideBtn) || ariaOf(newSideBtn) });
    }
    for (const entry of DRAWER_ENTRIES) {
      const btn = clickables.find((el) => entry.re.test(labelOf(el)) || entry.re.test(ariaOf(el)));
      if (!btn) continue;
      const label = labelOf(btn) || ariaOf(btn);
      if (btn.getAttribute('aria-expanded') === 'true') {
        return JSON.stringify({ ok: true, clicked: false, alreadyOpen: true, kind: entry.kind, label });
      }
      clickEl(btn);
      return JSON.stringify({ ok: true, clicked: true, alreadyOpen: false, kind: entry.kind, label });
    }
    const openDialog = Array.from(document.querySelectorAll('[role="dialog"], [aria-modal="true"]')).find((d) => isVis(d, 160, 160));
    if (openDialog) return JSON.stringify({ ok: true, clicked: false, alreadyOpen: true, kind: 'dialog' });
    const topLeftBtns = clickables.filter((b) => {
      const r = b.getBoundingClientRect();
      return r.width >= 20 && r.width <= 120 && r.height >= 20 && r.height <= 64 && r.left < 140 && r.top < 110;
    });
    const menuBtn = topLeftBtns.find((b) => MENU_BTN_RE.test(clean((b.getAttribute('aria-label') || '') + ' ' + (b.getAttribute('title') || '') + ' ' + (b.innerText || '')))) || topLeftBtns[0];
    if (menuBtn) {
      clickEl(menuBtn);
      return JSON.stringify({ ok: true, clicked: true, alreadyOpen: false, kind: 'menu_btn' });
    }
    return JSON.stringify({ ok: true, clicked: false, alreadyOpen: false, kind: 'not_found' });
  } catch (err) {
    return JSON.stringify({ ok: false, error: String(err && (err.message || err)) });
  }
})();
