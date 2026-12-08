(function(){const e=document.createElement("link").relList;if(e&&e.supports&&e.supports("modulepreload"))return;for(const c of document.querySelectorAll('link[rel="modulepreload"]'))s(c);new MutationObserver(c=>{for(const o of c)if(o.type==="childList")for(const a of o.addedNodes)a.tagName==="LINK"&&a.rel==="modulepreload"&&s(a)}).observe(document,{childList:!0,subtree:!0});function n(c){const o={};return c.integrity&&(o.integrity=c.integrity),c.referrerPolicy&&(o.referrerPolicy=c.referrerPolicy),c.crossOrigin==="use-credentials"?o.credentials="include":c.crossOrigin==="anonymous"?o.credentials="omit":o.credentials="same-origin",o}function s(c){if(c.ep)return;c.ep=!0;const o=n(c);fetch(c.href,o)}})();const ie="muse_mobile_relay_conn_v1";function Be(t){const e=t.length%4===0?"":"=".repeat(4-t.length%4),n=(t+e).replace(/-/g,"+").replace(/_/g,"/"),s=atob(n),c=new Uint8Array(s.length);for(let o=0;o<s.length;o++)c[o]=s.charCodeAt(o);return c}function re(t){let e="";for(let n=0;n<t.length;n++)e+=String.fromCharCode(t[n]);return btoa(e)}function ce(t){const e=atob(t),n=new Uint8Array(e.length);for(let s=0;s<e.length;s++)n[s]=e.charCodeAt(s);return n}function he(t,e){const n=(t||"").trim();if(!n)return null;let s="",c=e||"";if(n.includes("#")){const E=n.indexOf("#"),b=n.slice(0,E);if(s=n.slice(E+1),/^https?:\/\//i.test(b))try{c=new URL(b).origin}catch{}}else if(n.includes("?")){const E=n.indexOf("?"),b=n.slice(0,E);if(s=n.slice(E+1),/^https?:\/\//i.test(b))try{c=new URL(b).origin}catch{}}else if(n.includes("="))s=n;else return null;const o=new URLSearchParams(s),a=(o.get("relay")||"").trim(),i=(o.get("room")||"").trim(),u=(o.get("key")||"").trim();if(a&&i&&u)return{mode:"relay",relayUrl:a.replace(/\/+$/,""),roomId:i,e2eeKey:u};const f=(o.get("pair")||o.get("token")||"").trim(),g=(o.get("host")||c||"").trim().replace(/\/+$/,"");return f&&g&&/^https?:\/\//i.test(g)?{mode:"lan",hostUrl:g,token:f}:null}function Le(){try{const t=localStorage.getItem(ie);if(!t)return null;const e=JSON.parse(t);if(e&&e.mode==="lan"&&e.hostUrl&&e.token||e&&e.mode==="relay"&&e.relayUrl&&e.roomId&&e.e2eeKey)return e}catch{}return null}function pe(t){return t.mode==="relay"?`#relay=${encodeURIComponent(t.relayUrl)}&room=${encodeURIComponent(t.roomId)}&key=${encodeURIComponent(t.e2eeKey)}`:typeof window<"u"&&window.location.origin===t.hostUrl?`#pair=${encodeURIComponent(t.token)}`:`#host=${encodeURIComponent(t.hostUrl)}&pair=${encodeURIComponent(t.token)}`}function Ie(t){return`${typeof window<"u"?`${window.location.origin}${window.location.pathname}`:"https://lucaisgrowing.github.io/muse-switcher/mobile/"}${pe(t)}`}function ve(t){try{const e=pe(t);window.location.hash!==e&&window.history.replaceState(null,"",`${window.location.pathname}${window.location.search}${e}`)}catch{}}function ge(t){try{localStorage.setItem(ie,JSON.stringify(t))}catch{}ve(t)}function Ce(){try{localStorage.removeItem(ie)}catch{}try{window.history.replaceState(null,"",window.location.pathname+window.location.search)}catch{}}function Me(){const t=window.location.hash||"";if(!t||t.length<4)return null;const e=he(window.location.href,window.location.origin);return e&&ge(e),e}class Te{constructor(e,n){this.ws=null,this.cryptoKey=null,this.pending=new Map,this.reconnectTimer=null,this.pingTimer=null,this.destroyed=!1,this.status={connected:!1,hostOnline:!1,latencyMs:null,error:null},this.cfg=e,this.onStatusChange=n}get config(){return this.cfg}emitStatus(e){this.status={...this.status,...e},this.onStatusChange(this.status)}async connect(){if(this.cfg.mode==="lan"){this.emitStatus({connected:!0,hostOnline:!0,error:null});return}if(!this.cryptoKey){const e=Be(this.cfg.e2eeKey);if(e.length!==32){this.emitStatus({connected:!1,hostOnline:!1,error:"Invalid pairing key format (must be 32 bytes)"});return}const n=e.buffer.slice(e.byteOffset,e.byteOffset+e.byteLength);this.cryptoKey=await crypto.subtle.importKey("raw",n,"AES-GCM",!1,["encrypt","decrypt"])}this.openWebSocket()}openWebSocket(){if(this.destroyed||this.cfg.mode!=="relay"||this.ws&&(this.ws.readyState===WebSocket.OPEN||this.ws.readyState===WebSocket.CONNECTING))return;const n=`${this.cfg.relayUrl.replace(/^http:\/\//i,"ws://").replace(/^https:\/\//i,"wss://")}/ws?room=${encodeURIComponent(this.cfg.roomId)}&role=client`;try{const s=new WebSocket(n);this.ws=s,s.onopen=()=>{this.emitStatus({connected:!0,error:null}),this.pingTimer&&window.clearInterval(this.pingTimer),this.pingTimer=window.setInterval(()=>{this.ws&&this.ws.readyState===WebSocket.OPEN&&this.ws.send(JSON.stringify({type:"ping",ts:Date.now()}))},22e3)},s.onmessage=c=>{this.handleWsMessage(String(c.data||""))},s.onerror=()=>{this.emitStatus({error:"Relay connection error — retrying…"})},s.onclose=()=>{this.emitStatus({connected:!1,hostOnline:!1}),this.pingTimer&&(window.clearInterval(this.pingTimer),this.pingTimer=null),this.destroyed||(this.reconnectTimer=window.setTimeout(()=>this.openWebSocket(),2500))}}catch(s){this.emitStatus({connected:!1,hostOnline:!1,error:s instanceof Error?s.message:"Could not establish a WebSocket connection"})}}async handleWsMessage(e){let n;try{n=JSON.parse(e)}catch{return}if(n.type==="presence"||n.type==="pong"){this.emitStatus({connected:!0,hostOnline:!!n.hostOnline,error:n.hostOnline?null:"Muse Switcher on the desktop is offline"});return}if(n.type==="error"){const s=typeof n.id=="string"?n.id:"",c=n.message==="host_offline"?"Muse Switcher on the desktop is offline — make sure the app is open on the computer and Phone Link is on":String(n.message||"Relay returned an error");if(s&&this.pending.has(s)){const o=this.pending.get(s);window.clearTimeout(o.timer),this.pending.delete(s),o.reject(new Error(c))}else this.emitStatus({hostOnline:n.message!=="host_offline",error:c});return}if(n.type==="e2ee"&&typeof n.iv=="string"&&typeof n.ct=="string"&&this.cryptoKey)try{const s=ce(n.iv),c=ce(n.ct),o=s.buffer.slice(s.byteOffset,s.byteOffset+s.byteLength),a=c.buffer.slice(c.byteOffset,c.byteOffset+c.byteLength),i=await crypto.subtle.decrypt({name:"AES-GCM",iv:o},this.cryptoKey,a),u=new TextDecoder().decode(i),f=JSON.parse(u);if(f.id&&this.pending.has(f.id)){const g=this.pending.get(f.id);window.clearTimeout(g.timer),this.pending.delete(f.id),f.ok?g.resolve(f.data):g.reject(new Error(f.error||"Desktop execution failed"))}}catch{}}async rpc(e,n={},s=25e3){const c=performance.now();if(this.cfg.mode==="lan"){const g=new AbortController,E=window.setTimeout(()=>g.abort(),s);try{const b=await fetch(`${this.cfg.hostUrl}/api/rpc`,{method:"POST",headers:{"Content-Type":"application/json",Authorization:`Bearer ${this.cfg.token}`},body:JSON.stringify({method:e,params:n}),signal:g.signal});if(window.clearTimeout(E),b.status===401)throw new Error("Pairing token expired — scan the QR code on the desktop to pair again");const B=await b.json(),Z=Math.round(performance.now()-c);if(!B.ok)throw new Error(B.error||`Request failed (${b.status})`);return this.emitStatus({connected:!0,hostOnline:!0,latencyMs:Z,error:null}),B.data}catch(b){window.clearTimeout(E);const B=b instanceof Error&&b.name==="AbortError"?"Request timed out — check that your phone and computer are on the same network":b instanceof Error?b.message:"Failed to connect to the computer";throw this.emitStatus({connected:!1,hostOnline:!1,error:B}),new Error(B)}}if(this.cryptoKey||await this.connect(),!this.ws||this.ws.readyState!==WebSocket.OPEN)throw this.openWebSocket(),new Error("Connecting to the public encrypted relay — please retry in a moment…");const o=`m_${Date.now().toString(36)}_${Math.random().toString(36).slice(2,8)}`,a=new TextEncoder().encode(JSON.stringify({id:o,method:e,params:n})),i=crypto.getRandomValues(new Uint8Array(12)),u=await crypto.subtle.encrypt({name:"AES-GCM",iv:i},this.cryptoKey,a),f={v:1,type:"e2ee",id:o,iv:re(i),ct:re(new Uint8Array(u))};return new Promise((g,E)=>{const b=window.setTimeout(()=>{this.pending.delete(o),E(new Error("Remote response timed out — check that the desktop is online"))},s);this.pending.set(o,{resolve:B=>{this.emitStatus({connected:!0,hostOnline:!0,latencyMs:Math.round(performance.now()-c),error:null}),g(B)},reject:E,timer:b}),this.ws.send(JSON.stringify(f))})}destroy(){this.destroyed=!0,this.reconnectTimer&&window.clearTimeout(this.reconnectTimer),this.pingTimer&&window.clearInterval(this.pingTimer);for(const e of this.pending.values())window.clearTimeout(e.timer),e.reject(new Error("Connection closed"));this.pending.clear();try{this.ws?.close()}catch{}this.ws=null}}const fe="muse_mobile_last_account_v1",me="https://github.com/lucaisgrowing/muse-switcher",Ae='<svg width="14" height="14" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M12 .5C5.65.5.5 5.65.5 12c0 5.08 3.29 9.39 7.86 10.91.57.1.78-.25.78-.55v-1.94c-3.2.7-3.87-1.54-3.87-1.54-.52-1.33-1.28-1.68-1.28-1.68-1.04-.71.08-.7.08-.7 1.15.08 1.76 1.18 1.76 1.18 1.03 1.76 2.69 1.25 3.35.96.1-.74.4-1.25.73-1.54-2.55-.29-5.23-1.28-5.23-5.68 0-1.25.45-2.28 1.18-3.08-.12-.29-.51-1.46.11-3.04 0 0 .97-.31 3.17 1.18a10.9 10.9 0 0 1 5.76 0c2.2-1.49 3.17-1.18 3.17-1.18.62 1.58.23 2.75.11 3.04.74.8 1.18 1.83 1.18 3.08 0 4.41-2.69 5.39-5.25 5.67.41.36.78 1.06.78 2.13v3.16c0 .31.21.66.79.55A11.5 11.5 0 0 0 23.5 12C23.5 5.65 18.35.5 12 .5Z"/></svg>';let d=null,w={connected:!1,hostOnline:!1,latencyMs:null,error:null},m=null,p="account_chat",r=null,$=null,y=!1,k=!1,se=!1,F=!1,O=!1,M=new Map,z=new Map,V=new Map,D=new Map,H=new Map,A=!1,K=null,X=null,ee=null,x="",G="",q="";function l(t){return String(t??"").replace(/&/g,"&amp;").replace(/</g,"&lt;").replace(/>/g,"&gt;").replace(/"/g,"&quot;")}function be(t){let e=l(t);return e=e.replace(/```([\s\S]*?)```/g,(n,s)=>`<pre><code>${s.trim()}</code></pre>`),e=e.replace(/`([^`\n]+)`/g,"<code>$1</code>"),e=e.replace(/\*\*([^*\n]+)\*\*/g,"<strong>$1</strong>"),e=e.replace(/(https?:\/\/[^\s<>"')]+)/g,'<a href="$1" target="_blank" rel="noopener noreferrer">$1</a>'),e}function h(t,e=2200){K=t,le(),X&&window.clearTimeout(X),X=window.setTimeout(()=>{K=null,le()},e)}function le(){let t=document.getElementById("muse-mobile-toast");if(!K){t?.remove();return}t||(t=document.createElement("div"),t.id="muse-mobile-toast",t.className="toast",document.body.appendChild(t)),t.textContent=K}function N(t){return(t||"M").trim().slice(0,1).toUpperCase()}function _e(t){try{localStorage.setItem(fe,t)}catch{}}function qe(){try{return localStorage.getItem(fe)}catch{return null}}function oe(){return[...m?.accounts??[]].sort((e,n)=>+!!n.pinned-+!!e.pinned)}function R(){const t=oe();if(t.length===0){r=null;return}if(r&&t.some(n=>n.id===r))return;const e=qe();if(e&&t.some(n=>n.id===e)){r=e;return}if(m?.activeAccountId&&t.some(n=>n.id===m.activeAccountId)){r=m.activeAccountId;return}r=t[0].id}function P(){return d?w.connected&&w.hostOnline?"ok":w.connected?"warn":"err":""}function J(t){return t.botState==="needs_auth"?"warn":t.botState==="working"?"working":t.authState==="authenticated"?"ok":t.authState==="logged_out"?"err":""}function Q(t){const e=t.quotaDetail;if(e){const s=e.planUsedPercent??t.quotaPercent??0;return s>=99&&e.extraLabel?{pct:e.extraUsedPercent??0,label:`Base full · Extra ${e.extraUsedPercent??0}%`,isExtra:!0}:{pct:s,label:`${e.planLabel||"Base"} ${s}%`,isExtra:!1}}const n=t.quotaPercent??0;return{pct:n,label:t.quotaText||(t.quotaPercent!=null?`Used ${n}%`:"Online"),isExtra:!1}}function T(t){t.style.height="auto",t.style.height=`${Math.min(118,Math.max(32,t.scrollHeight))}px`}function we(t){const e=M.get(t.id),n=D.get(t.id),s=[...e?.messages??[]];n&&Date.now()-n.atMs<45e3&&(s.some(g=>g.role==="user"&&g.content.trim()===n.text.trim())||s.push({role:"user",content:n.text}));const c=!!(e?.isGenerating||t.botState==="working"),o=!!(e?.hasPendingApproval||t.botState==="needs_auth"),a=`${t.id}|${c?1:0}|${o?1:0}|${s.length}|${s[s.length-1]?.content.slice(-80)||""}|${e?1:0}`;if(!e&&s.length===0)return{fp:a,isWorking:c,needsApproval:o,html:`
        <div class="skeleton-wrap">
          <div class="skel-bubble" style="width:68%;align-self:flex-start"></div>
          <div class="skel-bubble" style="width:52%;align-self:flex-end"></div>
          <div class="skel-bubble" style="width:76%;align-self:flex-start;height:66px"></div>
        </div>
      `};const i=s.length===0?`<div class="empty-state">
          <div>No messages in this chat yet — send one to get started</div>
          <button class="btn sm" id="btn-sync-history-empty" style="margin-top:12px">↻ Re-sync history</button>
        </div>`:`<div class="history-top-bar">
            <button class="history-pill-btn" id="btn-load-earlier">↑ Load earlier history</button>
          </div>`+s.map((f,g)=>{const b=(g>0?s[g-1].role:null)!==f.role,B=Array.isArray(f.images)&&f.images.length>0?`<div class="msg-imgs">${f.images.map(xe=>`<img class="msg-img" src="${l(xe)}" alt="" loading="lazy" />`).join("")}</div>`:"",Z=f.content?be(f.content):"",Se=b?f.role==="assistant"?`<div class="msg-sender">
                    <span class="msg-mini-av">${t.avatarUrl?`<img src="${l(t.avatarUrl)}" alt="" />`:l(N(t.alias))}</span>
                    <span>${l(t.alias)}</span>
                  </div>`:'<div class="msg-sender user-side"><span>Me</span></div>':"";return`
            <div class="msg-row ${f.role}">
              ${Se}
              <div class="bubble">${Z}${B}</div>
            </div>
          `}).join("");return{fp:a,isWorking:c,needsApproval:o,html:i+(c?`<div class="msg-row assistant">
        <div class="bubble" style="display:inline-flex;align-items:center;gap:9px;color:var(--text-muted)">
          <span class="typing-dots"><i></i><i></i><i></i></span>
          <span style="font-size:13.5px">Muse is thinking…</span>
        </div>
      </div>`:"")}}function ye(t){const e=t?.messages??[],n=e[e.length-1],s=`${t?.id||""}|${e.length}|${n?.status||""}|${n?.content.slice(-80)||""}`;if(e.length===0)return{fp:s,html:'<div class="empty-state">No messages in this group chat yet — @ a member below or just send one</div>'};const c=e.map(o=>{const a=o.role==="user",i=o.status==="streaming"||o.status==="pending"?'<span class="badge working"><span class="pulse-dot"></span>Replying…</span>':o.status==="error"||o.status==="needs_auth"?`<span class="badge err">${o.status==="needs_auth"?"Awaiting authorization":"Failed"}</span>`:"";return`
        <div class="msg-row ${a?"user":"assistant"}">
          ${a?"":`<div class="msg-sender">${l(o.senderName)} ${i}</div>`}
          <div class="bubble">${be(o.content||o.error||(o.status==="pending"?"Waiting for a reply…":""))}</div>
        </div>
      `}).join("");return{fp:s,html:c}}function _(){const t=d?w.hostOnline?`${d.config.mode==="relay"?"E2EE":"LAN"}${w.latencyMs!=null?` · ${w.latencyMs}ms`:""}`:w.error?"Reconnecting…":"Connecting…":"Phone Link";return`
    <div class="brand-bar">
      <div class="brand-bar-left">
        <img class="brand-mini-ico" src="./icon-192.png" alt="" />
        <span class="brand-title">Muse Switcher</span>
      </div>
      <div class="brand-bar-right">
        ${d?`<button class="brand-status-pill ${p==="relay_settings"?"active":""}" id="btn-open-relay-settings" title="Relay Phone Link connection settings" aria-label="Relay connection settings">
                <span class="conn-dot ${P()}"></span>
                <span id="brand-status-text">${l(t)}</span>
              </button>`:`<span class="brand-status-pill">
                <span class="conn-dot ${P()}"></span>
                <span>${l(t)}</span>
              </span>`}
        <a class="brand-gh-link" href="${me}" target="_blank" rel="noopener noreferrer" title="Muse Switcher GitHub" aria-label="GitHub open-source repo">
          ${Ae}
        </a>
      </div>
    </div>
  `}function U(){if(!d)return"";const t=m?.groups.length??0,e=p==="account_chat",n=p==="spaces",s=p==="groups"||p==="group_chat",c=p==="account_settings";return`
    <nav class="bottom-tabbar" aria-label="Muse navigation">
      <button class="tabbar-btn ${e?"active":""}" data-nav-tab="account_chat">
        <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"/></svg>
        <span>Chat</span>
      </button>
      <button class="tabbar-btn ${n?"active":""}" data-nav-tab="spaces">
        <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect width="7" height="7" x="3" y="3" rx="1.5"/><rect width="7" height="7" x="14" y="3" rx="1.5"/><rect width="7" height="7" x="14" y="14" rx="1.5"/><rect width="7" height="7" x="3" y="14" rx="1.5"/></svg>
        <span>Spaces</span>
      </button>
      <button class="tabbar-btn ${s?"active":""}" data-nav-tab="groups">
        <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M17 21v-2a4 4 0 0 0-4-4H5a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M23 21v-2a4 4 0 0 0-3-3.87"/><path d="M16 3.13a4 4 0 0 1 0 7.75"/></svg>
        ${t>0?`<span class="tabbar-badge">${t}</span>`:""}
        <span>Group chat</span>
      </button>
      <button class="tabbar-btn ${c?"active":""}" data-nav-tab="account_settings">
        <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 0 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 0 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 0 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 0 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 0 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/></svg>
        <span>Account settings</span>
      </button>
    </nav>
  `}function Oe(){if(!k)return"";const t=r?m?.accounts.find(o=>o.id===r):null,e=r?z.get(r):null,n=e?.threads??[],s=(e?.navTabs??[]).filter(o=>o.pathname!=="/"&&o.label),c=e?.newSideChatLabel?`+ ${e.newSideChatLabel.replace(/^\+\s*/,"")}`:"+ New chat";return`
    <div class="switcher-backdrop" id="threads-backdrop"></div>
    <div class="switcher-sheet" role="dialog" aria-modal="true" aria-label="Side chats & conversations">
      <div class="sheet-grabber-wrap" id="btn-close-threads">
        <div class="sheet-grabber"></div>
      </div>
      <div class="switcher-panel-head">
        <div class="switcher-panel-title">
          <span>Side chats · ${l(t?.alias||"Muse")}</span>
        </div>
        <div style="display:flex;gap:6px;align-items:center">
          <button class="btn sm" id="btn-drawer-new-chat" data-new-side-label="${l(e?.newSideChatLabel||"")}">${l(c)}</button>
          <button class="icon-btn" id="btn-drawer-refresh-threads" style="width:30px;height:30px" title="Refresh side chat list" aria-label="Refresh side chats">
            <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="23 4 23 10 17 10"/><path d="M20.49 15a9 9 0 1 1-2.12-9.36L23 10"/></svg>
          </button>
        </div>
      </div>
      <div class="switcher-list">
        ${se&&n.length===0?'<div class="empty-state" style="padding:24px 12px">Opening and syncing the side chat list from the desktop…</div>':n.length===0?`<div class="empty-state" style="padding:20px 12px">
                  <div>No side chat entries found — tap ↻ at the top right to retry, or use the buttons below to open the main chat, Spaces, or Account settings</div>
                </div>`:n.map((o,a)=>`
                  <button class="thread-item ${o.active?"active":""}" data-select-thread-idx="${a}" data-thread-href="${l(o.href||"")}" data-thread-label="${l(o.title)}">
                    <div class="thread-ico">
                      ${o.isSideChat?'<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="M21 11.5a8.38 8.38 0 0 1-.9 3.8 8.5 8.5 0 0 1-7.6 4.7 8.38 8.38 0 0 1-3.8-.9L3 21l1.9-5.7a8.38 8.38 0 0 1-.9-3.8 8.5 8.5 0 0 1 4.7-7.6 8.38 8.38 0 0 1 3.8-.9h.5a8.48 8.48 0 0 1 8 8v.5z"/></svg>':'<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="m3 9 9-7 9 7v11a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/></svg>'}
                      ${o.unread?'<span class="unread-dot" style="top:-2px;right:-2px"></span>':""}
                    </div>
                    <div class="thread-meta">
                      <div class="thread-title">${l(o.title)}</div>
                      ${o.preview?`<div class="thread-sub">${l(o.preview)}</div>`:""}
                    </div>
                    ${o.active?'<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="var(--primary)" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"><polyline points="20 6 9 17 4 12"/></svg>':""}
                  </button>
                `).join("")}
        ${s.length>0?`<div class="drawer-section-label">${l(t?.alias||"Muse")} web features</div>
               ${s.map(o=>`
                   <button class="thread-item ${o.active?"active":""}" data-open-muse-nav-href="${l(o.href||"")}" data-open-muse-nav-label="${l(o.label)}">
                     <div class="thread-ico">
                       <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="10"/><line x1="2" y1="12" x2="22" y2="12"/><path d="M12 2a15.3 15.3 0 0 1 4 10 15.3 15.3 0 0 1-4 10 15.3 15.3 0 0 1-4-10 15.3 15.3 0 0 1 4-10z"/></svg>
                     </div>
                     <div class="thread-meta">
                       <div class="thread-title">${l(o.label)}</div>
                       ${o.pathname?`<div class="thread-sub">muse.ai${l(o.pathname)}</div>`:""}
                     </div>
                   </button>
                 `).join("")}`:""}
      </div>
      <div class="switcher-foot">
        <button class="sw-foot-btn" id="btn-drawer-go-main">💬 Main chat</button>
        <button class="sw-foot-btn" id="btn-drawer-go-spaces">🗂️ Spaces</button>
        <button class="sw-foot-btn" id="btn-drawer-go-acc-settings">⚙️ Account settings</button>
      </div>
    </div>
  `}function Re(){return`
    <header class="app-header">
      ${_()}
      <div class="header-main-row">
        <div class="header-left">
          <div class="avatar sm" style="background:transparent"><img src="./icon-192.png" alt="Muse Switcher" /></div>
          <div>
            <div class="header-title">Phone Link · Pair computer</div>
            <div class="header-sub">Manage all Muse accounts on your computer from your phone</div>
          </div>
        </div>
      </div>
    </header>
    <main class="main-scroll">
      <div class="card">
        <h2>Scan the QR code or paste a pairing link</h2>
        <p>On the desktop, open Muse Switcher and turn on “Phone Link” in the top bar, then scan the QR code with your phone camera to connect automatically — or paste a pairing link below:</p>
        <div class="field">
          <label for="pair-url-input">Full pairing link (tap “Copy pairing link” on the desktop)</label>
          <textarea id="pair-url-input" rows="3" autocapitalize="none" autocorrect="off" placeholder="Paste the full link copied from the desktop (must contain #pair=... or #relay=...&room=...&key=...)"></textarea>
        </div>
        <button id="btn-pair-submit" class="btn primary" style="width:100%">Connect to desktop</button>
      </div>
      <div class="card">
        <h2>Tips</h2>
        <p>• <strong>LAN / Tailscale direct connection</strong>：Phone and computer on the same Wi-Fi (or Tailscale) connect with zero setup.</p>
        <p style="margin-bottom:0">• <strong>Remote connection over 4G/5G</strong>：Set a free Cloudflare Worker relay address on the desktop — all chats are sent with AES-256-GCM end-to-end encryption.</p>
      </div>
    </main>
  `}function j(){if(!y)return"";const t=oe();return`
    <div class="switcher-backdrop" id="switcher-backdrop"></div>
    <div class="switcher-sheet" role="dialog" aria-modal="true" aria-label="Switch Muse account">
      <div class="sheet-grabber-wrap" id="btn-close-sheet">
        <div class="sheet-grabber"></div>
      </div>
      <div class="switcher-panel-head">
        <div class="switcher-panel-title">
          <span class="conn-dot ${P()}"></span>
          <span>Switch Muse account (${t.length})</span>
        </div>
        <button class="icon-btn" id="btn-sw-refresh" style="width:30px;height:30px" title="Sync status & quota" aria-label="Sync status">
          <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="23 4 23 10 17 10"/><path d="M20.49 15a9 9 0 1 1-2.12-9.36L23 10"/></svg>
        </button>
      </div>
      ${t.length>0?`<div class="avatar-rail">
              ${t.map(e=>`
                    <button class="avatar-rail-btn ${p==="account_chat"&&r===e.id?"active":""}" data-switch-account="${l(e.id)}">
                      <div class="sw-av-wrap">
                        <div class="avatar lg">${e.avatarUrl?`<img src="${l(e.avatarUrl)}" alt="" />`:l(N(e.alias))}</div>
                        <span class="sw-status-dot ${J(e)}"></span>
                      </div>
                      <span class="avatar-rail-name">${l(e.alias)}</span>
                    </button>
                  `).join("")}
            </div>`:""}
      <div class="switcher-list">
        ${t.length===0?'<div class="empty-state" style="padding:20px 10px">No accounts yet — add one on the desktop first</div>':t.map(e=>{const n=p==="account_chat"&&r===e.id,s=Q(e),c=e.botState==="needs_auth"?'<span class="badge warn">Awaiting authorization</span>':e.botState==="working"?'<span class="badge working"><span class="pulse-dot"></span>Working</span>':"";return`
                    <button class="switcher-item ${n?"active":""}" data-switch-account="${l(e.id)}">
                      <div class="sw-meta">
                        <div class="sw-name-row">
                          <span class="sw-name">${e.pinned?"📌 ":""}${l(e.alias)}</span>
                          ${c}
                        </div>
                        <div class="sw-quota-mini">
                          <div class="quota-bar"><div class="quota-fill ${s.isExtra?"extra":s.pct>=98?"full":""}" style="width:${Math.min(100,Math.max(0,s.pct))}%"></div></div>
                          <span>${l(s.label)}</span>
                        </div>
                      </div>
                      ${n?'<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="var(--primary)" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"><polyline points="20 6 9 17 4 12"/></svg>':""}
                    </button>
                  `}).join("")}
      </div>
      <div class="switcher-foot">
        <button class="sw-foot-btn" id="btn-sw-best">⚡ Most quota</button>
        <button class="sw-foot-btn ${p==="account_settings"?"active":""}" id="btn-sw-acc-settings">⚙️ Account settings</button>
        <button class="sw-foot-btn ${p==="relay_settings"?"active":""}" id="btn-sw-relay-conn">🔗 Relay connection</button>
      </div>
    </div>
  `}function ke(){const t=oe(),e=t.find(c=>c.id===r)||t[0]||null,n=t.some(c=>c.botState==="needs_auth"),s=t.length;return`
    <button class="composer-av-btn" data-open-switcher="1" aria-expanded="${y?"true":"false"}" aria-label="Switch Muse account">
      <div class="composer-av-circle">
        ${e?.avatarUrl?`<img src="${l(e.avatarUrl)}" alt="" />`:l(N(e?.alias||"M"))}
      </div>
      ${n?'<span class="composer-av-badge warn">!</span>':s>1?`<span class="composer-av-badge">${s}</span>`:""}
    </button>
  `}function Ue(t){const e=t?m?.accounts.find(u=>u.id===t):null;if(!e)return`
      <header class="app-header">
        ${_()}
        <div class="header-main-row">
          <div class="header-left">
            <span class="conn-dot ${P()}"></span>
            <div>
              <div class="header-title">Syncing accounts</div>
              <div class="header-sub">${l(w.error||"Connecting to the desktop…")}</div>
            </div>
          </div>
          <div class="header-actions">
            <button class="icon-btn" id="btn-refresh-snapshot" aria-label="Refresh">
              <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="23 4 23 10 17 10"/><path d="M20.49 15a9 9 0 1 1-2.12-9.36L23 10"/></svg>
            </button>
          </div>
        </div>
      </header>
      <main class="main-scroll">
        <div class="empty-state">${m?"No Muse accounts added on the desktop yet":"Connecting to Muse Switcher on the desktop…"}</div>
      </main>
      ${U()}
      ${j()}
    `;const n=we(e);x=n.fp;const s=m?.quickPrompts??[],c=Q(e),a=!!z.get(e.id)?.threads?.some(u=>u.unread),i=n.isWorking?"Muse is replying…":w.error?w.error:c.label;return`
    <header class="app-header">
      ${_()}
      <div class="header-main-row">
        <button class="icon-btn hamburger-btn" id="btn-open-threads" title="Side chats & conversations" aria-label="Side chat list">
          <svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><line x1="3" y1="6" x2="21" y2="6"/><line x1="3" y1="12" x2="16" y2="12"/><line x1="3" y1="18" x2="21" y2="18"/></svg>
          ${a?'<span class="unread-dot"></span>':""}
        </button>
        <button class="header-account-btn" data-open-switcher="1" aria-label="Switch Muse account">
          <div class="sw-av-wrap">
            <div class="avatar sm">${e.avatarUrl?`<img src="${l(e.avatarUrl)}" alt="" />`:l(N(e.alias))}</div>
            <span class="sw-status-dot ${J(e)}"></span>
          </div>
          <div style="min-width:0;text-align:left">
            <div class="header-title-row">
              <span class="header-title">${l(e.alias)}</span>
              <svg class="header-chevron ${y?"open":""}" width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="var(--text-muted)" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><polyline points="6 9 12 15 18 9"/></svg>
            </div>
            <div class="header-sub" id="chat-header-sub">${l(i)}</div>
          </div>
        </button>
        <div class="header-actions">
          <button class="btn sm" id="btn-handoff-chat" title="Continue with context on the account with the most quota">↪ Continue</button>
          <button class="icon-btn" id="btn-new-chat" title="New chat" aria-label="New chat">
            <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><line x1="12" y1="5" x2="12" y2="19"/><line x1="5" y1="12" x2="19" y2="12"/></svg>
          </button>
          <button class="icon-btn" id="btn-refresh-chat" title="Refresh messages" aria-label="Refresh messages">
            <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="23 4 23 10 17 10"/><path d="M20.49 15a9 9 0 1 1-2.12-9.36L23 10"/></svg>
          </button>
        </div>
      </div>
    </header>
    <div id="approval-banner-slot">
      ${n.needsApproval?`<div class="approval-banner">
              <span>⚠️ This account has a tool authorization awaiting confirmation</span>
              <button class="btn sm primary" id="btn-approve-pending">Allow all</button>
            </div>`:""}
    </div>
    <div class="chat-messages" id="chat-messages-scroll">${n.html}</div>
    ${O&&s.length?`<div class="quick-chips">
            ${s.map(u=>`<button class="chip" data-quick-prompt="${l(u.content)}">${l(u.label)}</button>`).join("")}
          </div>`:""}
    <div class="composer-bar">
      ${ke()}
      <div class="composer-pill">
        ${s.length?`<button class="composer-inline-btn ${O?"active":""}" id="btn-toggle-prompts" title="Shortcuts" aria-label="Shortcuts">
                <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="m12 3-1.9 5.8a2 2 0 0 1-1.3 1.3L3 12l5.8 1.9a2 2 0 0 1 1.3 1.3L12 21l1.9-5.8a2 2 0 0 1 1.3-1.3L21 12l-5.8-1.9a2 2 0 0 1-1.3-1.3L12 3Z"/></svg>
              </button>`:""}
        <textarea id="chat-input" class="composer-input" rows="1" enterkeyhint="send" placeholder="Message ${l(e.alias)}…"></textarea>
        <button id="btn-send-chat" class="send-btn" ${A?"disabled":""} aria-label="Send">
          <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"><line x1="12" y1="19" x2="12" y2="5"/><polyline points="5 12 12 5 19 12"/></svg>
        </button>
      </div>
    </div>
    ${U()}
    ${Oe()}
    ${j()}
  `}function je(){const t=r?m?.accounts.find(i=>i.id===r):null,e=`${r||""}:spaces`,n=V.get(e),s=n?.items??[],c=n?.actions??[],o=n?.tabs??[],a=(n?.navTabs??[]).filter(i=>!/settings|设置/i.test((i.pathname||"")+" "+i.label));return`
    <header class="app-header">
      ${_()}
      <div class="header-main-row">
        <button class="header-account-btn" data-open-switcher="1" aria-label="Switch Muse account">
          <div class="sw-av-wrap">
            <div class="avatar sm">${t?.avatarUrl?`<img src="${l(t.avatarUrl)}" alt="" />`:l(N(t?.alias||"M"))}</div>
            ${t?`<span class="sw-status-dot ${J(t)}"></span>`:""}
          </div>
          <div style="min-width:0;text-align:left">
            <div class="header-title-row">
              <span class="header-title">${l(n?.title||"Spaces")} · ${l(t?.alias||"Muse")}</span>
              <svg class="header-chevron ${y?"open":""}" width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="var(--text-muted)" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><polyline points="6 9 12 15 18 9"/></svg>
            </div>
            <div class="header-sub">${l(n?.url?n.url.replace(/^https?:\/\//,""):"muse.ai/spaces")}</div>
          </div>
        </button>
        <div class="header-actions">
          <button class="icon-btn" id="btn-refresh-spaces" title="Refresh Spaces" aria-label="Refresh Spaces">
            <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="23 4 23 10 17 10"/><path d="M20.49 15a9 9 0 1 1-2.12-9.36L23 10"/></svg>
          </button>
        </div>
      </div>
    </header>
    <main class="main-scroll">
      ${a.length>0?`<div class="sub-tabs">
              ${a.map(i=>`<button class="sub-tab ${i.active?"active":""}" data-open-space-href="${l(i.href||"")}" data-open-space-label="${l(i.label)}">${l(i.label)}</button>`).join("")}
            </div>`:""}
      ${o.length>0?`<div class="sub-tabs">
              ${o.map(i=>`<button class="sub-tab ${i.active?"active":""}" data-open-space-href="${l(i.href||"")}" data-open-space-label="${l(i.label)}">${l(i.label)}</button>`).join("")}
            </div>`:""}
      ${c.length>0?`<div class="action-pills">
              ${c.slice(0,6).map(i=>`<button class="chip" data-section-action="${l(i.label)}">${l(i.label)}</button>`).join("")}
            </div>`:""}
      ${F&&!n?`<div class="skeleton-wrap">
              <div class="skel-bubble" style="width:100%;height:68px"></div>
              <div class="skel-bubble" style="width:100%;height:68px"></div>
              <div class="skel-bubble" style="width:100%;height:68px"></div>
            </div>`:s.length>0?`<div class="spaces-list">
                ${s.map(i=>`
                  <button class="space-card" data-open-space-href="${l(i.href||"")}" data-open-space-label="${l(i.title)}">
                    <div class="thread-ico">
                      <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect width="7" height="7" x="3" y="3" rx="1.5"/><rect width="7" height="7" x="14" y="3" rx="1.5"/><rect width="7" height="7" x="14" y="14" rx="1.5"/><rect width="7" height="7" x="3" y="14" rx="1.5"/></svg>
                    </div>
                    <div class="space-card-meta">
                      <div class="space-card-title">${l(i.title)}</div>
                      ${i.subtitle?`<div class="space-card-sub">${l(i.subtitle)}</div>`:""}
                    </div>
                    <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="var(--text-muted)" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="9 18 15 12 9 6"/></svg>
                  </button>
                `).join("")}
              </div>`:`<div class="card">
                <h2>${l(n?.title||"Muse Spaces")}</h2>
                <p>Synced the current account’s Muse Spaces page.${n?.summaryText?"":"If the list is empty, tap refresh at the top right or check on the desktop."}</p>
                ${n?.summaryText?`<div class="summary-pre">${l(n.summaryText)}</div>`:""}
                <div style="display:flex;gap:8px;margin-top:12px">
                  <button class="btn primary sm" id="btn-spaces-reload" style="flex:1">↻ Reload Spaces</button>
                  <button class="btn sm" id="btn-spaces-focus-desktop" style="flex:1">🖥️ Show on desktop</button>
                </div>
              </div>`}
    </main>
    ${U()}
    ${j()}
  `}function Pe(){const t=m?.groups??[];return`
    <header class="app-header">
      ${_()}
      <div class="header-main-row">
        <div class="header-left">
          <div>
            <div class="header-title">Multi-account group chat</div>
            <div class="header-sub">Supports @member mentions and @Muse auto account selection</div>
          </div>
        </div>
        <div class="header-actions">
          <button class="icon-btn" id="btn-refresh-snapshot" aria-label="Refresh">
            <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="23 4 23 10 17 10"/><path d="M20.49 15a9 9 0 1 1-2.12-9.36L23 10"/></svg>
          </button>
        </div>
      </div>
    </header>
    <main class="main-scroll">
      ${t.length===0?'<div class="empty-state">No group chats created on the desktop yet — create one in “Group Chat Room” on the desktop</div>':`<div class="section-list">
              ${t.map(e=>`
                  <article class="group-card" data-open-group="${l(e.id)}">
                    <div class="acc-top">
                      <div class="avatar" style="background:linear-gradient(135deg,#6366f1,#8b5cf6)">G</div>
                      <div class="acc-meta">
                        <div class="acc-name-row">
                          <span class="acc-name">${l(e.name)}</span>
                          <span class="badge">${e.members.length} members</span>
                        </div>
                        <div class="acc-email">${l(e.lastPreview||`${e.messageCount} messages`)}</div>
                      </div>
                      <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="var(--text-muted)" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="9 18 15 12 9 6"/></svg>
                    </div>
                  </article>
                `).join("")}
            </div>`}
    </main>
    ${U()}
    ${j()}
  `}function Ne(t){const e=H.get(t)||m?.groups.find(c=>c.id===t),n=ye(e);G=n.fp;const s=e?.members??[];return`
    <header class="app-header">
      ${_()}
      <div class="header-main-row">
        <div class="header-left">
          <button class="icon-btn" id="btn-back-groups" aria-label="Back to group chat list">
            <svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round"><polyline points="15 18 9 12 15 6"/></svg>
          </button>
          <div style="min-width:0">
            <div class="header-title">${l(e?.name||"Group chat")}</div>
            <div class="header-sub">${s.length} members · ${l(e?.workflowMode||"parallel")}</div>
          </div>
        </div>
        <div class="header-actions">
          <button class="icon-btn" id="btn-refresh-group" aria-label="Refresh group chat">
            <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="23 4 23 10 17 10"/><path d="M20.49 15a9 9 0 1 1-2.12-9.36L23 10"/></svg>
          </button>
        </div>
      </div>
    </header>
    <div class="chat-messages" id="chat-messages-scroll">${n.html}</div>
    <div class="quick-chips">
      <button class="chip" data-mention="@Muse ">@Muse auto-select</button>
      ${s.map(c=>`<button class="chip" data-mention="@${l(c.name)} ">@${l(c.name)}</button>`).join("")}
    </div>
    <div class="composer-bar">
      ${ke()}
      <div class="composer-pill">
        <textarea id="group-input" class="composer-input" rows="1" enterkeyhint="send" placeholder="Message the group — @ a member or @Muse…"></textarea>
        <button id="btn-send-group" class="send-btn" ${A?"disabled":""} aria-label="Send">
          <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"><line x1="12" y1="19" x2="12" y2="5"/><polyline points="5 12 12 5 19 12"/></svg>
        </button>
      </div>
    </div>
    ${U()}
    ${j()}
  `}function He(){const t=r?m?.accounts.find(i=>i.id===r):null,e=t?.quotaDetail,n=t?Q(t):null,s=V.get(`${r||""}:settings`),c=s?.tabs??[],o=s?.items??[],a=s?.actions??[];return`
    <header class="app-header">
      ${_()}
      <div class="header-main-row">
        <button class="header-account-btn" data-open-switcher="1" aria-label="Switch Muse account">
          <div class="sw-av-wrap">
            <div class="avatar sm">${t?.avatarUrl?`<img src="${l(t.avatarUrl)}" alt="" />`:l(N(t?.alias||"M"))}</div>
            ${t?`<span class="sw-status-dot ${J(t)}"></span>`:""}
          </div>
          <div style="min-width:0;text-align:left">
            <div class="header-title-row">
              <span class="header-title">${l(t?.alias||"Muse")} · Account settings</span>
              <svg class="header-chevron ${y?"open":""}" width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="var(--text-muted)" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><polyline points="6 9 12 15 18 9"/></svg>
            </div>
            <div class="header-sub">${l(t?.email||"Single-account Muse web settings & quota sync")}</div>
          </div>
        </button>
        <div class="header-actions">
          <button class="icon-btn" id="btn-set-open-muse-settings" title="Re-sync Muse settings" aria-label="Sync settings">
            <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="23 4 23 10 17 10"/><path d="M20.49 15a9 9 0 1 1-2.12-9.36L23 10"/></svg>
          </button>
        </div>
      </div>
    </header>
    <main class="main-scroll">
      ${t?`<div class="card">
              <h2>${l(t.alias)} · Quota & quick controls</h2>
              ${t.email?`<div class="kv-row"><span>Linked email</span><span>${l(t.email)}</span></div>`:""}
              <div class="kv-row"><span>${l(e?.planLabel||"Base quota")}</span><span>${l(e?.planValue||n?.label||"-")}</span></div>
              ${e?.planSubtext?`<div class="kv-row"><span>Reset time</span><span>${l(e.planSubtext)}</span></div>`:""}
              ${e?.extraLabel?`<div class="kv-row"><span>${l(e.extraLabel)}</span><span>${l(e.extraValue||`${e.extraUsedPercent??0}%`)}</span></div>`:""}
              <div class="settings-quick-grid">
                <button class="settings-quick-btn" id="btn-set-refresh-quota">⚡ Sync quota</button>
                <button class="settings-quick-btn" id="btn-set-reload-web">🔄 Refresh page</button>
                <button class="settings-quick-btn" id="btn-set-focus-desktop">🖥️ Show on desktop</button>
                <button class="settings-quick-btn" id="btn-set-go-chat">💬 Back to chat</button>
              </div>
            </div>`:""}
      <div class="card">
        <h2>${l(t?.alias||"Current account")} · Muse web settings</h2>
        <p>${l(s?.url?s.url.replace(/^https?:\/\//,""):"Syncing this account's Muse web settings from the desktop…")}</p>
        ${c.length>0?`<div class="sub-tabs">
                ${c.map(i=>`<button class="sub-tab ${i.active?"active":""}" data-open-settings-href="${l(i.href||"")}" data-open-settings-label="${l(i.label)}">${l(i.label)}</button>`).join("")}
              </div>`:""}
        ${a.length>0?`<div class="action-pills">
                ${a.slice(0,6).map(i=>`<button class="chip" data-open-settings-label="${l(i.label)}">${l(i.label)}</button>`).join("")}
              </div>`:""}
        ${F&&!s?`<div class="skeleton-wrap">
                <div class="skel-bubble" style="width:100%;height:54px"></div>
                <div class="skel-bubble" style="width:100%;height:54px"></div>
              </div>`:o.length>0?`<div class="spaces-list">
                  ${o.slice(0,20).map(i=>`
                    <button class="space-card" data-open-settings-href="${l(i.href||"")}" data-open-settings-label="${l(i.title)}">
                      <div class="space-card-meta">
                        <div class="space-card-title">${l(i.title)}</div>
                        ${i.subtitle?`<div class="space-card-sub">${l(i.subtitle)}</div>`:""}
                      </div>
                      ${i.isToggle?`<span class="badge ${i.checked?"ok":""}">${i.checked?"On":"Off"}</span>`:'<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="var(--text-muted)" stroke-width="2.2"><polyline points="9 18 15 12 9 6"/></svg>'}
                    </button>
                  `).join("")}
                </div>`:s?.summaryText?`<div class="summary-pre">${l(s.summaryText)}</div>`:'<p style="margin-bottom:0">No web settings items found for this account yet — tap ↻ at the top right to retry, or tap “Show on desktop” above to view them directly.</p>'}
      </div>
    </main>
    ${U()}
    ${j()}
  `}function Ge(){const t=d?.config;return`
    <header class="app-header">
      ${_()}
      <div class="header-main-row">
        <div class="header-left">
          <button class="icon-btn" id="btn-back-from-relay" aria-label="Back">
            <svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round"><polyline points="15 18 9 12 15 6"/></svg>
          </button>
          <div>
            <div class="header-title">Muse Relay Link settings</div>
            <div class="header-sub">${w.hostOnline?"Desktop online":w.error||"Waiting to connect"}</div>
          </div>
        </div>
      </div>
    </header>
    <main class="main-scroll">
      <div class="card">
        <h2>Phone Link connection status</h2>
        <div class="kv-row"><span>Connection method</span><span>${t?.mode==="relay"?"Public E2EE relay":"LAN / Tailscale direct connection"}</span></div>
        <div class="kv-row"><span>Target address</span><span>${l(t?.mode==="relay"?t.relayUrl:t?.hostUrl||"-")}</span></div>
        <div class="kv-row"><span>Host computer</span><span>${l(m?.hostName||"-")} (${l(m?.platform||"-")})</span></div>
        <div class="kv-row"><span>Desktop version</span><span>${m?.appVersion?`v${l(m.appVersion)}`:"-"}</span></div>
        <div class="kv-row"><span>Round-trip latency</span><span>${w.latencyMs!=null?`${w.latencyMs} ms`:"-"}</span></div>
        <div style="display:flex;gap:8px;margin-top:14px;flex-wrap:wrap">
          <button id="btn-copy-pair-url" class="btn" style="flex:1">Copy pairing link</button>
          <button id="btn-reconnect" class="btn primary" style="flex:1">Reconnect</button>
          <button id="btn-unpair" class="btn danger" style="flex:1">Unpair</button>
        </div>
      </div>
      <div class="card">
        <h2>About Muse Switcher</h2>
        <p style="margin-bottom:0">• <strong>iPhone Safari</strong>：Tap “Share” at the bottom → “Add to Home Screen” to open full-screen instantly and remember the pairing.<br/>• <strong>Open source</strong>：<a href="${me}" target="_blank" rel="noopener noreferrer" style="color:var(--primary);font-weight:600">github.com/lucaisgrowing/muse-switcher</a></p>
      </div>
    </main>
    ${U()}
    ${j()}
  `}function Y(t){if(p!=="account_chat"||r!==t)return!1;const e=m?.accounts.find(i=>i.id===t),n=document.getElementById("chat-messages-scroll");if(!e||!n)return!1;const s=we(e);if(s.fp===x)return!0;const c=n.scrollHeight-n.scrollTop-n.clientHeight<120;x=s.fp,n.innerHTML=s.html,Ee(),c&&(n.scrollTop=n.scrollHeight);const o=document.getElementById("chat-header-sub");if(o){const i=Q(e);o.textContent=s.isWorking?"Muse is replying…":`${i.label}${w.latencyMs!=null?` · ${w.latencyMs}ms`:""}`}const a=document.getElementById("approval-banner-slot");return a&&(a.innerHTML=s.needsApproval?`<div class="approval-banner">
          <span>⚠️ This account has a tool authorization awaiting confirmation</span>
          <button class="btn sm primary" id="btn-approve-pending">Allow all</button>
        </div>`:"",document.getElementById("btn-approve-pending")?.addEventListener("click",()=>void $e())),!0}function De(t){if(p!=="group_chat"||$!==t)return!1;const e=document.getElementById("chat-messages-scroll");if(!e)return!1;const n=H.get(t)||m?.groups.find(o=>o.id===t),s=ye(n);if(s.fp===G)return!0;const c=e.scrollHeight-e.scrollTop-e.clientHeight<120;return G=s.fp,e.innerHTML=s.html,c&&(e.scrollTop=e.scrollHeight),!0}function v(t=!1){const e=document.getElementById("app");if(!e)return;const n=document.activeElement,s=n?.id||"",c=n&&(s==="chat-input"||s==="group-input"||s==="pair-url-input")?n.value:null;if(d?p==="group_chat"&&$?e.innerHTML=Ne($):p==="groups"?e.innerHTML=Pe():p==="spaces"?(R(),e.innerHTML=je()):p==="account_settings"?(R(),e.innerHTML=He()):p==="relay_settings"?e.innerHTML=Ge():(R(),e.innerHTML=Ue(r)):e.innerHTML=Re(),c!==null&&s){const a=document.getElementById(s);a&&(a.value=c,a instanceof HTMLTextAreaElement&&T(a),a.focus())}const o=document.getElementById("chat-messages-scroll");o&&t&&(o.scrollTop=o.scrollHeight),Ke()}async function C(t=!0){if(d)try{const e=r,n=await d.rpc("relay.snapshot"),s=JSON.stringify({a:n.accounts.map(o=>[o.id,o.alias,o.authState,o.botState,o.quotaPercent,o.quotaText]),g:n.groups.map(o=>[o.id,o.messageCount])});m=n,R();const c=!e&&!!r;c||!y&&s!==q&&p!=="account_chat"?(q=s,v(c)):s!==q&&(q=s,r&&!Y(r)&&!y&&v(!1)),p==="account_chat"&&r&&(!M.has(r)||r!==e)&&I(r,!0)}catch(e){t||h(e instanceof Error?e.message:"Refresh failed")}}async function I(t,e=!0){if(d)try{const n=M.has(t),s=await d.rpc("relay.getChat",{accountId:t});if(M.set(t,s),p==="account_chat"&&r===t){if(!Y(t))v(!n);else if(!n){const c=document.getElementById("chat-messages-scroll");c&&(c.scrollTop=c.scrollHeight)}}}catch(n){e||h(n instanceof Error?n.message:"Failed to load chat")}}async function W(t,e=!0){if(d)try{const n=H.has(t),s=await d.rpc("relay.getGroup",{groupId:t});H.set(t,s),p==="group_chat"&&$===t&&(De(t)||v(!n))}catch(n){e||h(n instanceof Error?n.message:"Failed to load group chat")}}function We(){ee&&window.clearInterval(ee);let t=0;ee=window.setInterval(()=>{!d||document.hidden||(t+=1,p==="account_chat"&&r?(I(r,!0),t%4===0&&C(!0)):p==="group_chat"&&$?W($,!0):C(!0))},2400)}async function ae(t){ve(t),d?.destroy(),d=new Te(t,e=>{w=e;const n=document.getElementById("brand-status-text"),s=document.getElementById("btn-open-relay-settings");if(n&&s){const c=e.hostOnline?`${t.mode==="relay"?"E2EE":"LAN"}${e.latencyMs!=null?` · ${e.latencyMs}ms`:""}`:e.error?"Reconnecting…":"Connecting…";n.textContent=c;const o=s.querySelector(".conn-dot");o&&(o.className=`conn-dot ${P()}`)}else{const c=document.querySelector(".conn-dot");c&&(c.className=`conn-dot ${P()}`)}}),v(!1),await d.connect(),t.mode==="relay"?window.setTimeout(()=>void C(!0),450):await C(!1),We()}function te(t){if(r=t,_e(t),y=!1,k=!1,O=!1,p==="spaces"){v(!1),S(t,"spaces",!1);return}if(p==="account_settings"){v(!1),S(t,"settings",!1);return}p="account_chat",x="",v(!0),I(t,!1)}async function de(t,e=!0){if(d){se=!0,k&&v(!1);try{const n=await d.rpc("relay.listThreads",{accountId:t},18e3);z.set(t,n)}catch(n){e||h(n instanceof Error?n.message:"Failed to sync side chat list")}finally{se=!1,(k||p==="account_chat")&&v(!1)}}}async function ne(t,e){if(!d||!r)return;const n=r;k=!1,p="account_chat",h(`Switching to “${e||"Chat"}”…`,1400),v(!1);try{const s=await d.rpc("relay.selectThread",{accountId:n,href:t||void 0,label:e||void 0},22e3);M.set(n,s),x="",r===n&&p==="account_chat"&&v(!0)}catch(s){h(s instanceof Error?s.message:"Failed to switch side chat")}}async function S(t,e,n=!0,s){if(d){F=!0,(p==="spaces"||p==="account_settings")&&v(!1);try{const c=await d.rpc("relay.navigateSection",{accountId:t,section:e,url:s?.url,clickLabel:s?.clickLabel},22e3),o=s?.targetBucket??(e==="settings"||p==="account_settings"?"settings":"spaces");V.set(`${t}:${o}`,c)}catch(c){n||h(c instanceof Error?c.message:"Failed to load page")}finally{F=!1,v(!1)}}}function L(t){if(y=!1,k=!1,O=!1,t==="groups"){p="groups",$=null,v(!1),C(!0);return}if(t==="spaces"){R(),p="spaces",v(!1),r&&S(r,"spaces",!1,{targetBucket:"spaces"});return}if(t==="account_settings"){R(),p="account_settings",v(!1),r&&S(r,"settings",!1,{targetBucket:"settings"});return}if(t==="relay_settings"){p="relay_settings",v(!1);return}if(R(),p="account_chat",x="",v(!0),r){const e=r;d?.rpc("relay.navigateSection",{accountId:e,section:"chat"}).catch(()=>{}),I(e,!0)}}async function $e(){if(!(!r||!d))try{await d.rpc("relay.approvePending",{accountId:r}),h("Approval sent"),window.setTimeout(()=>r&&void I(r,!0),900)}catch(t){h(t instanceof Error?t.message:"Authorization failed")}}async function Fe(){if(!r||!d)return;const t=r,e=document.getElementById("btn-load-earlier");e&&(e.disabled=!0,e.textContent="Loading earlier history…");try{const n=await d.rpc("relay.loadEarlierChat",{accountId:t},2e4);M.set(t,n),p==="account_chat"&&r===t&&(x="",Y(t))}catch(n){h(n instanceof Error?n.message:"Failed to load earlier history"),e&&(e.disabled=!1,e.textContent="↑ Load earlier history")}}function Ee(){document.getElementById("btn-load-earlier")?.addEventListener("click",()=>void Fe()),document.getElementById("btn-sync-history-empty")?.addEventListener("click",()=>{r&&(h("Syncing this account’s history…",1600),x="",I(r,!1))})}function Ke(){Ee(),document.getElementById("btn-pair-submit")?.addEventListener("click",()=>{const a=document.getElementById("pair-url-input")?.value||"",i=he(a,window.location.origin);if(!i){/^wss?:\/\//i.test(a.trim())||a.includes(".workers.dev")?h("This is a bare relay address — go back to the desktop and tap “Copy public pairing link” (includes room ID and key), then paste it here",4e3):h("Pairing link not recognized — tap “Copy pairing link” on the desktop and paste the full link",3200);return}ge(i),ae(i),h("Paired — connecting to the desktop…")}),document.querySelectorAll("[data-open-switcher]").forEach(a=>{a.addEventListener("click",()=>{k=!1,y=!y,v(!1)})}),document.getElementById("btn-open-threads")?.addEventListener("click",()=>{y=!1,k=!k,v(!1),k&&r&&de(r,!1)}),document.getElementById("threads-backdrop")?.addEventListener("click",()=>{k=!1,v(!1)}),document.getElementById("btn-close-threads")?.addEventListener("click",()=>{k=!1,v(!1)}),document.getElementById("btn-drawer-refresh-threads")?.addEventListener("click",()=>{r&&de(r,!1)}),document.getElementById("btn-open-relay-settings")?.addEventListener("click",()=>{L("relay_settings")}),document.getElementById("btn-back-from-relay")?.addEventListener("click",()=>{L("account_chat")}),document.getElementById("btn-drawer-new-chat")?.addEventListener("click",async a=>{if(!r||!d)return;const i=a.currentTarget?.dataset.newSideLabel||"";k=!1;try{i?(await ne("",i),h("New side chat started")):(await d.rpc("relay.newChat",{accountId:r}),M.delete(r),D.delete(r),x="",h("New chat started"),v(!0),window.setTimeout(()=>r&&void I(r,!0),1200))}catch(u){h(u instanceof Error?u.message:"Failed to start a new chat")}}),document.querySelectorAll("[data-select-thread-idx]").forEach(a=>{a.addEventListener("click",()=>{ne(a.dataset.threadHref||"",a.dataset.threadLabel||"")})}),document.querySelectorAll("[data-open-muse-nav-label]").forEach(a=>{a.addEventListener("click",async()=>{if(!r)return;const i=a.dataset.openMuseNavHref||"",u=a.dataset.openMuseNavLabel||"";k=!1,/spaces|空间/i.test(i+" "+u)?L("spaces"):/settings|设置/i.test(i+" "+u)?L("account_settings"):(p="spaces",v(!1),await S(r,"openItem",!1,{url:i,clickLabel:u,targetBucket:"spaces"}))})}),document.getElementById("btn-drawer-go-main")?.addEventListener("click",()=>{ne("https://muse.ai/","Main chat")}),document.getElementById("btn-drawer-go-spaces")?.addEventListener("click",()=>L("spaces")),document.getElementById("btn-drawer-go-acc-settings")?.addEventListener("click",()=>L("account_settings")),document.querySelectorAll("[data-nav-tab]").forEach(a=>{a.addEventListener("click",()=>{const i=a.dataset.navTab;i&&L(i)})}),document.getElementById("btn-refresh-spaces")?.addEventListener("click",()=>{r&&S(r,"spaces",!1,{targetBucket:"spaces"})}),document.getElementById("btn-spaces-reload")?.addEventListener("click",()=>{r&&S(r,"spaces",!1,{targetBucket:"spaces"})}),document.getElementById("btn-spaces-focus-desktop")?.addEventListener("click",async()=>{!r||!d||(await d.rpc("relay.navigateSection",{accountId:r,section:"focusDesktop"}),h("Switched to this account on the desktop"))}),document.querySelectorAll("[data-open-space-label]").forEach(a=>{a.addEventListener("click",async()=>{if(!r)return;const i=a.dataset.openSpaceHref||"",u=a.dataset.openSpaceLabel||"";h(`Opening “${u}”…`,1400),await S(r,"openItem",!1,{url:i,clickLabel:u,targetBucket:"spaces"})})}),document.querySelectorAll("[data-section-action]").forEach(a=>{a.addEventListener("click",async()=>{if(!r)return;const i=a.dataset.sectionAction||"";h(`Triggered “${i}”`,1400),await S(r,"openItem",!1,{clickLabel:i,targetBucket:"spaces"})})}),document.getElementById("btn-set-refresh-quota")?.addEventListener("click",async()=>{h("Syncing all account quotas…",1400);try{await d?.rpc("relay.refreshQuota",{})}catch{}q="",await C(!1),v(!1)}),document.getElementById("btn-set-reload-web")?.addEventListener("click",async()=>{!r||!d||(h("Refreshing this account’s Muse web page…",1500),await d.rpc("relay.navigateSection",{accountId:r,section:"reload"}),h("Page refreshed"))}),document.getElementById("btn-set-open-muse-settings")?.addEventListener("click",()=>{r&&(h("Syncing this account's Muse web settings…",1500),S(r,"settings",!1,{targetBucket:"settings"}))}),document.getElementById("btn-set-focus-desktop")?.addEventListener("click",async()=>{!r||!d||(await d.rpc("relay.navigateSection",{accountId:r,section:"focusDesktop"}),h("Switched to this account on the desktop"))}),document.getElementById("btn-set-go-chat")?.addEventListener("click",()=>L("account_chat")),document.querySelectorAll("[data-open-settings-label]").forEach(a=>{a.addEventListener("click",async()=>{if(!r)return;const i=a.dataset.openSettingsHref||"",u=a.dataset.openSettingsLabel||"";h(`Syncing “${u}”…`,1400),await S(r,"openItem",!1,{url:i,clickLabel:u,targetBucket:"settings"})})}),document.getElementById("switcher-backdrop")?.addEventListener("click",()=>{y=!1,v(!1)}),document.getElementById("btn-close-sheet")?.addEventListener("click",()=>{y=!1,v(!1)}),document.querySelectorAll("[data-switch-account]").forEach(a=>{a.addEventListener("click",()=>{const i=a.dataset.switchAccount;i&&te(i)})}),document.getElementById("btn-sw-refresh")?.addEventListener("click",async()=>{h("Syncing all account statuses…",1200);try{await d?.rpc("relay.refreshQuota",{})}catch{}q="",await C(!1),v(!1)}),document.getElementById("btn-sw-best")?.addEventListener("click",async()=>{if(d){y=!1;try{const a=await d.rpc("relay.switchBest",{handoff:!1});a?.accountId&&(h(`Switched to the account with the most quota: ${a.alias||""}`),te(a.accountId))}catch(a){h(a instanceof Error?a.message:"Switch failed")}}}),document.getElementById("btn-sw-acc-settings")?.addEventListener("click",()=>L("account_settings")),document.getElementById("btn-sw-relay-conn")?.addEventListener("click",()=>L("relay_settings")),document.getElementById("btn-refresh-snapshot")?.addEventListener("click",async()=>{h("Syncing desktop status…",1200),q="",await C(!1),v(!1)}),document.querySelectorAll("[data-open-group]").forEach(a=>{a.addEventListener("click",()=>{const i=a.dataset.openGroup;i&&($=i,p="group_chat",G="",v(!0),W(i,!1))})}),document.getElementById("btn-back-groups")?.addEventListener("click",()=>{$=null,p="groups",v(!1),C(!0)}),document.getElementById("btn-refresh-chat")?.addEventListener("click",()=>{r&&(x="",I(r,!1))}),document.getElementById("btn-refresh-group")?.addEventListener("click",()=>{$&&(G="",W($,!1))}),document.getElementById("btn-new-chat")?.addEventListener("click",async()=>{if(!(!r||!d))try{await d.rpc("relay.newChat",{accountId:r}),M.delete(r),D.delete(r),x="",h("New chat started"),v(!0),window.setTimeout(()=>r&&void I(r,!0),1200)}catch(a){h(a instanceof Error?a.message:"Failed to start a new chat")}}),document.getElementById("btn-handoff-chat")?.addEventListener("click",async()=>{if(!(!r||!d)){h("Extracting context and switching to the account with the most quota…");try{const a=await d.rpc("relay.switchBest",{currentAccountId:r,handoff:!0});a?.accountId&&(h(`Continued on ${a.alias||"the account with the most quota"}`),te(a.accountId))}catch(a){h(a instanceof Error?a.message:"Failed to continue on another account")}}}),document.getElementById("btn-approve-pending")?.addEventListener("click",()=>void $e()),document.getElementById("btn-toggle-prompts")?.addEventListener("click",()=>{O=!O,v(!1)}),document.querySelectorAll("[data-quick-prompt]").forEach(a=>{a.addEventListener("click",()=>{const i=document.getElementById("chat-input");if(!i)return;i.value=a.dataset.quickPrompt||"",T(i),O=!1,v(!1);const u=document.getElementById("chat-input");u&&(u.value=a.dataset.quickPrompt||"",T(u),u.focus())})}),document.querySelectorAll("[data-mention]").forEach(a=>{a.addEventListener("click",()=>{const i=document.getElementById("group-input");if(!i)return;const u=a.dataset.mention||"";i.value=i.value?`${i.value.trimEnd()} ${u}`:u,T(i),i.focus()})});const t=document.getElementById("chat-input");t?.addEventListener("input",()=>T(t));const e=document.getElementById("group-input");e?.addEventListener("input",()=>T(e));const n=document.getElementById("app"),s=a=>{n?.classList.toggle("kb-open",a)};t?.addEventListener("focus",()=>s(!0)),t?.addEventListener("blur",()=>window.setTimeout(()=>s(!1),120)),e?.addEventListener("focus",()=>s(!0)),e?.addEventListener("blur",()=>window.setTimeout(()=>s(!1),120));const c=async()=>{const a=document.getElementById("chat-input");if(!a||!r||!d||A)return;const i=a.value.trim();if(!i)return;const u=r;A=!0,a.value="",T(a),D.set(u,{text:i,atMs:Date.now()}),Y(u);const f=document.getElementById("btn-send-chat");f&&(f.disabled=!0);try{await d.rpc("relay.sendChat",{accountId:u,text:i},35e3),window.setTimeout(()=>r===u&&void I(u,!0),900)}catch(g){h(g instanceof Error?g.message:"Send failed")}finally{A=!1;const g=document.getElementById("btn-send-chat");g&&(g.disabled=!1)}};document.getElementById("btn-send-chat")?.addEventListener("click",()=>void c()),t?.addEventListener("keydown",a=>{a.key==="Enter"&&!a.shiftKey&&!a.isComposing&&(a.preventDefault(),c())});const o=async()=>{const a=document.getElementById("group-input");if(!a||!$||!d||A)return;const i=a.value.trim();if(!i)return;const u=$;A=!0,a.value="",T(a);const f=document.getElementById("btn-send-group");f&&(f.disabled=!0);try{await d.rpc("relay.sendGroup",{groupId:u,text:i},35e3),await W(u,!0)}catch(g){h(g instanceof Error?g.message:"Failed to send group message")}finally{A=!1;const g=document.getElementById("btn-send-group");g&&(g.disabled=!1)}};document.getElementById("btn-send-group")?.addEventListener("click",()=>void o()),e?.addEventListener("keydown",a=>{a.key==="Enter"&&!a.shiftKey&&!a.isComposing&&(a.preventDefault(),o())}),document.getElementById("btn-copy-pair-url")?.addEventListener("click",async()=>{if(!d)return;const a=Ie(d.config);try{await navigator.clipboard.writeText(a),h("Pairing link copied — open it directly in Safari")}catch{h("Copy the link from the browser address bar instead",2800)}}),document.getElementById("btn-reconnect")?.addEventListener("click",()=>{d&&(ae(d.config),h("Reconnecting…"))}),document.getElementById("btn-unpair")?.addEventListener("click",()=>{d?.destroy(),d=null,m=null,M.clear(),z.clear(),V.clear(),H.clear(),r=null,$=null,y=!1,k=!1,Ce(),h("Unpaired"),v(!1)})}"serviceWorker"in navigator&&window.location.protocol!=="file:"&&window.addEventListener("load",()=>{navigator.serviceWorker.register("./sw.js").catch(()=>{})});const ze=Me(),ue=ze||Le();ue?ae(ue):v(!1);
