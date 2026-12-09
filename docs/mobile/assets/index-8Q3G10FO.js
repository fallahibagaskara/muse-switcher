(function(){const e=document.createElement("link").relList;if(e&&e.supports&&e.supports("modulepreload"))return;for(const i of document.querySelectorAll('link[rel="modulepreload"]'))a(i);new MutationObserver(i=>{for(const r of i)if(r.type==="childList")for(const s of r.addedNodes)s.tagName==="LINK"&&s.rel==="modulepreload"&&a(s)}).observe(document,{childList:!0,subtree:!0});function n(i){const r={};return i.integrity&&(r.integrity=i.integrity),i.referrerPolicy&&(r.referrerPolicy=i.referrerPolicy),i.crossOrigin==="use-credentials"?r.credentials="include":i.crossOrigin==="anonymous"?r.credentials="omit":r.credentials="same-origin",r}function a(i){if(i.ep)return;i.ep=!0;const r=n(i);fetch(i.href,r)}})();const de="muse_mobile_relay_conn_v1";function _e(t){const e=t.length%4===0?"":"=".repeat(4-t.length%4),n=(t+e).replace(/-/g,"+").replace(/_/g,"/"),a=atob(n),i=new Uint8Array(a.length);for(let r=0;r<a.length;r++)i[r]=a.charCodeAt(r);return i}function ve(t){let e="";for(let n=0;n<t.length;n++)e+=String.fromCharCode(t[n]);return btoa(e)}function me(t){const e=atob(t),n=new Uint8Array(e.length);for(let a=0;a<e.length;a++)n[a]=e.charCodeAt(a);return n}function ye(t,e){const n=(t||"").trim();if(!n)return null;let a="",i=e||"";if(n.includes("#")){const y=n.indexOf("#"),f=n.slice(0,y);if(a=n.slice(y+1),/^https?:\/\//i.test(f))try{i=new URL(f).origin}catch{}}else if(n.includes("?")){const y=n.indexOf("?"),f=n.slice(0,y);if(a=n.slice(y+1),/^https?:\/\//i.test(f))try{i=new URL(f).origin}catch{}}else if(n.includes("="))a=n;else return null;const r=new URLSearchParams(a),s=(r.get("relay")||"").trim(),c=(r.get("room")||"").trim(),u=(r.get("key")||"").trim();if(s&&c&&u)return{mode:"relay",relayUrl:s.replace(/\/+$/,""),roomId:c,e2eeKey:u};const v=(r.get("pair")||r.get("token")||"").trim(),m=(r.get("host")||i||"").trim().replace(/\/+$/,"");return v&&m&&/^https?:\/\//i.test(m)?{mode:"lan",hostUrl:m,token:v}:null}function Re(){try{const t=localStorage.getItem(de);if(!t)return null;const e=JSON.parse(t);if(e&&e.mode==="lan"&&e.hostUrl&&e.token||e&&e.mode==="relay"&&e.relayUrl&&e.roomId&&e.e2eeKey)return e}catch{}return null}function ke(t){return t.mode==="relay"?`#relay=${encodeURIComponent(t.relayUrl)}&room=${encodeURIComponent(t.roomId)}&key=${encodeURIComponent(t.e2eeKey)}`:typeof window<"u"&&window.location.origin===t.hostUrl?`#pair=${encodeURIComponent(t.token)}`:`#host=${encodeURIComponent(t.hostUrl)}&pair=${encodeURIComponent(t.token)}`}function qe(t){return`${typeof window<"u"?`${window.location.origin}${window.location.pathname}`:"https://lucaisgrowing.github.io/muse-switcher/mobile/"}${ke(t)}`}function $e(t){try{const e=ke(t);window.location.hash!==e&&window.history.replaceState(null,"",`${window.location.pathname}${window.location.search}${e}`)}catch{}}function Ee(t){try{localStorage.setItem(de,JSON.stringify(t))}catch{}$e(t)}function Oe(){try{localStorage.removeItem(de)}catch{}try{window.history.replaceState(null,"",window.location.pathname+window.location.search)}catch{}}function Ue(){const t=window.location.hash||"";if(!t||t.length<4)return null;const e=ye(window.location.href,window.location.origin);return e&&Ee(e),e}class je{constructor(e,n){this.ws=null,this.cryptoKey=null,this.pending=new Map,this.reconnectTimer=null,this.pingTimer=null,this.destroyed=!1,this.status={connected:!1,hostOnline:!1,latencyMs:null,error:null},this.cfg=e,this.onStatusChange=n}get config(){return this.cfg}emitStatus(e){this.status={...this.status,...e},this.onStatusChange(this.status)}async connect(){if(this.cfg.mode==="lan"){this.emitStatus({connected:!0,hostOnline:!0,error:null});return}if(!this.cryptoKey){const e=_e(this.cfg.e2eeKey);if(e.length!==32){this.emitStatus({connected:!1,hostOnline:!1,error:"Invalid pairing key format (must be 32 bytes)"});return}const n=e.buffer.slice(e.byteOffset,e.byteOffset+e.byteLength);this.cryptoKey=await crypto.subtle.importKey("raw",n,"AES-GCM",!1,["encrypt","decrypt"])}this.openWebSocket()}openWebSocket(){if(this.destroyed||this.cfg.mode!=="relay"||this.ws&&(this.ws.readyState===WebSocket.OPEN||this.ws.readyState===WebSocket.CONNECTING))return;const n=`${this.cfg.relayUrl.replace(/^http:\/\//i,"ws://").replace(/^https:\/\//i,"wss://")}/ws?room=${encodeURIComponent(this.cfg.roomId)}&role=client`;try{const a=new WebSocket(n);this.ws=a,a.onopen=()=>{this.emitStatus({connected:!0,error:null}),this.pingTimer&&window.clearInterval(this.pingTimer),this.pingTimer=window.setInterval(()=>{this.ws&&this.ws.readyState===WebSocket.OPEN&&this.ws.send(JSON.stringify({type:"ping",ts:Date.now()}))},22e3)},a.onmessage=i=>{this.handleWsMessage(String(i.data||""))},a.onerror=()=>{this.emitStatus({error:"Relay connection error — retrying…"})},a.onclose=()=>{this.emitStatus({connected:!1,hostOnline:!1}),this.pingTimer&&(window.clearInterval(this.pingTimer),this.pingTimer=null),this.destroyed||(this.reconnectTimer=window.setTimeout(()=>this.openWebSocket(),2500))}}catch(a){this.emitStatus({connected:!1,hostOnline:!1,error:a instanceof Error?a.message:"Could not establish a WebSocket connection"})}}async handleWsMessage(e){let n;try{n=JSON.parse(e)}catch{return}if(n.type==="presence"||n.type==="pong"){this.emitStatus({connected:!0,hostOnline:!!n.hostOnline,error:n.hostOnline?null:"Muse Switcher on the desktop is offline"});return}if(n.type==="error"){const a=typeof n.id=="string"?n.id:"",i=n.message==="host_offline"?"Muse Switcher on the desktop is offline — make sure the app is open on the computer and Phone Link is on":String(n.message||"Relay returned an error");if(a&&this.pending.has(a)){const r=this.pending.get(a);window.clearTimeout(r.timer),this.pending.delete(a),r.reject(new Error(i))}else this.emitStatus({hostOnline:n.message!=="host_offline",error:i});return}if(n.type==="e2ee"&&typeof n.iv=="string"&&typeof n.ct=="string"&&this.cryptoKey)try{const a=me(n.iv),i=me(n.ct),r=a.buffer.slice(a.byteOffset,a.byteOffset+a.byteLength),s=i.buffer.slice(i.byteOffset,i.byteOffset+i.byteLength),c=await crypto.subtle.decrypt({name:"AES-GCM",iv:r},this.cryptoKey,s),u=new TextDecoder().decode(c),v=JSON.parse(u);if(v.id&&this.pending.has(v.id)){const m=this.pending.get(v.id);window.clearTimeout(m.timer),this.pending.delete(v.id),v.ok?m.resolve(v.data):m.reject(new Error(v.error||"Desktop execution failed"))}}catch{}}async rpc(e,n={},a=25e3){const i=performance.now();if(this.cfg.mode==="lan"){const m=new AbortController,y=window.setTimeout(()=>m.abort(),a);try{const f=await fetch(`${this.cfg.hostUrl}/api/rpc`,{method:"POST",headers:{"Content-Type":"application/json",Authorization:`Bearer ${this.cfg.token}`},body:JSON.stringify({method:e,params:n}),signal:m.signal});if(window.clearTimeout(y),f.status===401)throw new Error("Pairing token expired — scan the QR code on the desktop to pair again");const $=await f.json(),b=Math.round(performance.now()-i);if(!$.ok)throw new Error($.error||`Request failed (${f.status})`);return this.emitStatus({connected:!0,hostOnline:!0,latencyMs:b,error:null}),$.data}catch(f){window.clearTimeout(y);const $=f instanceof Error&&f.name==="AbortError"?"Request timed out — check that your phone and computer are on the same network":f instanceof Error?f.message:"Failed to connect to the computer";throw this.emitStatus({connected:!1,hostOnline:!1,error:$}),new Error($)}}if(this.cryptoKey||await this.connect(),!this.ws||this.ws.readyState!==WebSocket.OPEN)throw this.openWebSocket(),new Error("Connecting to the public encrypted relay — please retry in a moment…");const r=`m_${Date.now().toString(36)}_${Math.random().toString(36).slice(2,8)}`,s=new TextEncoder().encode(JSON.stringify({id:r,method:e,params:n})),c=crypto.getRandomValues(new Uint8Array(12)),u=await crypto.subtle.encrypt({name:"AES-GCM",iv:c},this.cryptoKey,s),v={v:1,type:"e2ee",id:r,iv:ve(c),ct:ve(new Uint8Array(u))};return new Promise((m,y)=>{const f=window.setTimeout(()=>{this.pending.delete(r),y(new Error("Remote response timed out — check that the desktop is online"))},a);this.pending.set(r,{resolve:$=>{this.emitStatus({connected:!0,hostOnline:!0,latencyMs:Math.round(performance.now()-i),error:null}),m($)},reject:y,timer:f}),this.ws.send(JSON.stringify(v))})}destroy(){this.destroyed=!0,this.reconnectTimer&&window.clearTimeout(this.reconnectTimer),this.pingTimer&&window.clearInterval(this.pingTimer);for(const e of this.pending.values())window.clearTimeout(e.timer),e.reject(new Error("Connection closed"));this.pending.clear();try{this.ws?.close()}catch{}this.ws=null}}const Se="muse_mobile_last_account_v1",xe="https://github.com/lucaisgrowing/muse-switcher",Ne='<svg width="14" height="14" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M12 .5C5.65.5.5 5.65.5 12c0 5.08 3.29 9.39 7.86 10.91.57.1.78-.25.78-.55v-1.94c-3.2.7-3.87-1.54-3.87-1.54-.52-1.33-1.28-1.68-1.28-1.68-1.04-.71.08-.7.08-.7 1.15.08 1.76 1.18 1.76 1.18 1.03 1.76 2.69 1.25 3.35.96.1-.74.4-1.25.73-1.54-2.55-.29-5.23-1.28-5.23-5.68 0-1.25.45-2.28 1.18-3.08-.12-.29-.51-1.46.11-3.04 0 0 .97-.31 3.17 1.18a10.9 10.9 0 0 1 5.76 0c2.2-1.49 3.17-1.18 3.17-1.18.62 1.58.23 2.75.11 3.04.74.8 1.18 1.83 1.18 3.08 0 4.41-2.69 5.39-5.25 5.67.41.36.78 1.06.78 2.13v3.16c0 .31.21.66.79.55A11.5 11.5 0 0 0 23.5 12C23.5 5.65 18.35.5 12 .5Z"/></svg>';let d=null,k={connected:!1,hostOnline:!1,latencyMs:null,error:null},w=null,h="account_chat",o=null,x=null,E=!1,S=!1,ce=!1,A=!1,P=!1,M=new Map,V=new Map,ee=new Map,B=null,ue="mirror",O=!1,pe=new Map,Q=new Map,K=new Map,q=!1,Z=null,ae=null,ie=null,L="",z="",N="";function l(t){return String(t??"").replace(/&/g,"&amp;").replace(/</g,"&lt;").replace(/>/g,"&gt;").replace(/"/g,"&quot;")}function he(t){let e=l(t);return e=e.replace(/```([\s\S]*?)```/g,(n,a)=>`<pre><code>${a.trim()}</code></pre>`),e=e.replace(/`([^`\n]+)`/g,"<code>$1</code>"),e=e.replace(/\*\*([^*\n]+)\*\*/g,"<strong>$1</strong>"),e=e.replace(/(https?:\/\/[^\s<>"')]+)/g,'<a href="$1" target="_blank" rel="noopener noreferrer">$1</a>'),e}function g(t,e=2200){Z=t,fe(),ae&&window.clearTimeout(ae),ae=window.setTimeout(()=>{Z=null,fe()},e)}function fe(){let t=document.getElementById("muse-mobile-toast");if(!Z){t?.remove();return}t||(t=document.createElement("div"),t.id="muse-mobile-toast",t.className="toast",document.body.appendChild(t)),t.textContent=Z}function D(t){return(t||"M").trim().slice(0,1).toUpperCase()}function Pe(t){try{localStorage.setItem(Se,t)}catch{}}function He(){try{return localStorage.getItem(Se)}catch{return null}}function ge(){return[...w?.accounts??[]].sort((e,n)=>+!!n.pinned-+!!e.pinned)}function H(){const t=ge();if(t.length===0){o=null;return}if(o&&t.some(n=>n.id===o))return;const e=He();if(e&&t.some(n=>n.id===e)){o=e;return}if(w?.activeAccountId&&t.some(n=>n.id===w.activeAccountId)){o=w.activeAccountId;return}o=t[0].id}function G(){return d?k.connected&&k.hostOnline?"ok":k.connected?"warn":"err":""}function te(t){return t.botState==="needs_auth"?"warn":t.botState==="working"?"working":t.authState==="authenticated"?"ok":t.authState==="logged_out"?"err":""}function ne(t){const e=t.quotaDetail;if(e){const a=e.planUsedPercent??t.quotaPercent??0;return a>=99&&e.extraLabel?{pct:e.extraUsedPercent??0,label:`Base full · Extra ${e.extraUsedPercent??0}%`,isExtra:!0}:{pct:a,label:`${e.planLabel||"Base"} ${a}%`,isExtra:!1}}const n=t.quotaPercent??0;return{pct:n,label:t.quotaText||(t.quotaPercent!=null?`Used ${n}%`:"Online"),isExtra:!1}}function R(t){t.style.height="auto",t.style.height=`${Math.min(118,Math.max(32,t.scrollHeight))}px`}function Be(t){const e=M.get(t.id),n=Q.get(t.id),a=[...e?.messages??[]];n&&Date.now()-n.atMs<45e3&&(a.some(m=>m.role==="user"&&m.content.trim()===n.text.trim())||a.push({role:"user",content:n.text}));const i=!!(e?.isGenerating||t.botState==="working"),r=!!(e?.hasPendingApproval||t.botState==="needs_auth"),s=`${t.id}|${i?1:0}|${r?1:0}|${a.length}|${a[a.length-1]?.content.slice(-80)||""}|${e?1:0}`;if(!e&&a.length===0)return{fp:s,isWorking:i,needsApproval:r,html:`
        <div class="skeleton-wrap">
          <div class="skel-bubble" style="width:68%;align-self:flex-start"></div>
          <div class="skel-bubble" style="width:52%;align-self:flex-end"></div>
          <div class="skel-bubble" style="width:76%;align-self:flex-start;height:66px"></div>
        </div>
      `};const c=a.length===0?`<div class="empty-state">
          <div>No messages in this chat yet — send one to get started</div>
          <button class="btn sm" id="btn-sync-history-empty" style="margin-top:12px">↻ Re-sync history</button>
        </div>`:`<div class="history-top-bar">
            <button class="history-pill-btn" id="btn-load-earlier">↑ Load earlier history</button>
          </div>`+a.map((v,m)=>{const f=(m>0?a[m-1].role:null)!==v.role,$=Array.isArray(v.images)&&v.images.length>0?`<div class="msg-imgs">${v.images.map(Ae=>`<img class="msg-img" src="${l(Ae)}" alt="" loading="lazy" />`).join("")}</div>`:"",b=v.content?he(v.content):"",Te=f?v.role==="assistant"?`<div class="msg-sender">
                    <span class="msg-mini-av">${t.avatarUrl?`<img src="${l(t.avatarUrl)}" alt="" />`:l(D(t.alias))}</span>
                    <span>${l(t.alias)}</span>
                  </div>`:'<div class="msg-sender user-side"><span>Me</span></div>':"";return`
            <div class="msg-row ${v.role}">
              ${Te}
              <div class="bubble">${b}${$}</div>
            </div>
          `}).join("");return{fp:s,isWorking:i,needsApproval:r,html:c+(i?`<div class="msg-row assistant">
        <div class="bubble" style="display:inline-flex;align-items:center;gap:9px;color:var(--text-muted)">
          <span class="typing-dots"><i></i><i></i><i></i></span>
          <span style="font-size:13.5px">Muse is thinking…</span>
        </div>
      </div>`:"")}}function Le(t){const e=t?.messages??[],n=e[e.length-1],a=`${t?.id||""}|${e.length}|${n?.status||""}|${n?.content.slice(-80)||""}`;if(e.length===0)return{fp:a,html:'<div class="empty-state">No messages in this group chat yet — @ a member below or just send one</div>'};const i=e.map(r=>{const s=r.role==="user",c=r.status==="streaming"||r.status==="pending"?'<span class="badge working"><span class="pulse-dot"></span>Replying…</span>':r.status==="error"||r.status==="needs_auth"?`<span class="badge err">${r.status==="needs_auth"?"Awaiting authorization":"Failed"}</span>`:"";return`
        <div class="msg-row ${s?"user":"assistant"}">
          ${s?"":`<div class="msg-sender">${l(r.senderName)} ${c}</div>`}
          <div class="bubble">${he(r.content||r.error||(r.status==="pending"?"Waiting for a reply…":""))}</div>
        </div>
      `}).join("");return{fp:a,html:i}}function _(){const t=d?k.hostOnline?`${d.config.mode==="relay"?"E2EE":"LAN"}${k.latencyMs!=null?` · ${k.latencyMs}ms`:""}`:k.error?"Reconnecting…":"Connecting…":"Phone Link";return`
    <div class="brand-bar">
      <div class="brand-bar-left">
        <img class="brand-mini-ico" src="./icon-192.png" alt="" />
        <span class="brand-title">Muse Switcher</span>
      </div>
      <div class="brand-bar-right">
        ${d?`<button class="brand-status-pill ${h==="relay_settings"?"active":""}" id="btn-open-relay-settings" title="Relay Phone Link connection settings" aria-label="Relay connection settings">
                <span class="conn-dot ${G()}"></span>
                <span id="brand-status-text">${l(t)}</span>
              </button>`:`<span class="brand-status-pill">
                <span class="conn-dot ${G()}"></span>
                <span>${l(t)}</span>
              </span>`}
        <a class="brand-gh-link" href="${xe}" target="_blank" rel="noopener noreferrer" title="Muse Switcher GitHub" aria-label="GitHub open-source repo">
          ${Ne}
        </a>
      </div>
    </div>
  `}function U(){if(!d)return"";const t=w?.groups.length??0,e=h==="account_chat",n=h==="spaces",a=h==="groups"||h==="group_chat",i=h==="account_settings";return`
    <nav class="bottom-tabbar" aria-label="Muse navigation">
      <button class="tabbar-btn ${e?"active":""}" data-nav-tab="account_chat">
        <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"/></svg>
        <span>Chat</span>
      </button>
      <button class="tabbar-btn ${n?"active":""}" data-nav-tab="spaces">
        <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect width="7" height="7" x="3" y="3" rx="1.5"/><rect width="7" height="7" x="14" y="3" rx="1.5"/><rect width="7" height="7" x="14" y="14" rx="1.5"/><rect width="7" height="7" x="3" y="14" rx="1.5"/></svg>
        <span>Spaces</span>
      </button>
      <button class="tabbar-btn ${a?"active":""}" data-nav-tab="groups">
        <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M17 21v-2a4 4 0 0 0-4-4H5a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M23 21v-2a4 4 0 0 0-3-3.87"/><path d="M16 3.13a4 4 0 0 1 0 7.75"/></svg>
        ${t>0?`<span class="tabbar-badge">${t}</span>`:""}
        <span>Group chat</span>
      </button>
      <button class="tabbar-btn ${i?"active":""}" data-nav-tab="account_settings">
        <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 0 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 0 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 0 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 0 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 0 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/></svg>
        <span>Account settings</span>
      </button>
    </nav>
  `}function Ge(){if(!S)return"";const t=o?w?.accounts.find(i=>i.id===o):null,e=o?V.get(o):null,n=e?.threads??[],a=e?.newSideChatLabel?`+ ${e.newSideChatLabel.replace(/^\+\s*/,"")}`:"+ New chat";return`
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
          <button class="btn sm" id="btn-drawer-new-chat" data-new-side-label="${l(e?.newSideChatLabel||"")}">${l(a)}</button>
          <button class="icon-btn" id="btn-drawer-refresh-threads" style="width:30px;height:30px" title="Refresh side chat list" aria-label="Refresh side chats">
            <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="23 4 23 10 17 10"/><path d="M20.49 15a9 9 0 1 1-2.12-9.36L23 10"/></svg>
          </button>
        </div>
      </div>
      <div class="switcher-list">
        ${ce&&n.length===0?'<div class="empty-state" style="padding:24px 12px">Opening and syncing the side chat list from the desktop…</div>':n.length===0?`<div class="empty-state" style="padding:20px 12px">
                  <div>No side chat entries found — tap ↻ at the top right to retry, or use the buttons below to open the main chat, Spaces, or Account settings</div>
                </div>`:n.map((i,r)=>`
                  <button class="thread-item ${i.active?"active":""}" data-select-thread-idx="${r}" data-thread-href="${l(i.href||"")}" data-thread-label="${l(i.title)}">
                    <div class="thread-ico">
                      ${i.isSideChat?'<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="M21 11.5a8.38 8.38 0 0 1-.9 3.8 8.5 8.5 0 0 1-7.6 4.7 8.38 8.38 0 0 1-3.8-.9L3 21l1.9-5.7a8.38 8.38 0 0 1-.9-3.8 8.5 8.5 0 0 1 4.7-7.6 8.38 8.38 0 0 1 3.8-.9h.5a8.48 8.48 0 0 1 8 8v.5z"/></svg>':'<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="m3 9 9-7 9 7v11a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/></svg>'}
                      ${i.unread?'<span class="unread-dot" style="top:-2px;right:-2px"></span>':""}
                    </div>
                    <div class="thread-meta">
                      <div class="thread-title">${l(i.title)}</div>
                      ${i.preview?`<div class="thread-sub">${l(i.preview)}</div>`:""}
                    </div>
                    ${i.active?'<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="var(--primary)" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"><polyline points="20 6 9 17 4 12"/></svg>':""}
                  </button>
                `).join("")}
      </div>
      <div class="switcher-foot">
        <button class="sw-foot-btn" id="btn-drawer-go-main">💬 Main chat</button>
        <button class="sw-foot-btn" id="btn-drawer-go-spaces">🗂️ Spaces</button>
        <button class="sw-foot-btn" id="btn-drawer-go-acc-settings">⚙️ Account settings</button>
      </div>
    </div>
  `}function De(){return`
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
  `}function j(){if(!E)return"";const t=ge();return`
    <div class="switcher-backdrop" id="switcher-backdrop"></div>
    <div class="switcher-sheet" role="dialog" aria-modal="true" aria-label="Switch Muse account">
      <div class="sheet-grabber-wrap" id="btn-close-sheet">
        <div class="sheet-grabber"></div>
      </div>
      <div class="switcher-panel-head">
        <div class="switcher-panel-title">
          <span class="conn-dot ${G()}"></span>
          <span>Switch Muse account (${t.length})</span>
        </div>
        <button class="icon-btn" id="btn-sw-refresh" style="width:30px;height:30px" title="Sync status & quota" aria-label="Sync status">
          <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="23 4 23 10 17 10"/><path d="M20.49 15a9 9 0 1 1-2.12-9.36L23 10"/></svg>
        </button>
      </div>
      ${t.length>0?`<div class="avatar-rail">
              ${t.map(e=>`
                    <button class="avatar-rail-btn ${h==="account_chat"&&o===e.id?"active":""}" data-switch-account="${l(e.id)}">
                      <div class="sw-av-wrap">
                        <div class="avatar lg">${e.avatarUrl?`<img src="${l(e.avatarUrl)}" alt="" />`:l(D(e.alias))}</div>
                        <span class="sw-status-dot ${te(e)}"></span>
                      </div>
                      <span class="avatar-rail-name">${l(e.alias)}</span>
                    </button>
                  `).join("")}
            </div>`:""}
      <div class="switcher-list">
        ${t.length===0?'<div class="empty-state" style="padding:20px 10px">No accounts yet — add one on the desktop first</div>':t.map(e=>{const n=h==="account_chat"&&o===e.id,a=ne(e),i=e.botState==="needs_auth"?'<span class="badge warn">Awaiting authorization</span>':e.botState==="working"?'<span class="badge working"><span class="pulse-dot"></span>Working</span>':"";return`
                    <button class="switcher-item ${n?"active":""}" data-switch-account="${l(e.id)}">
                      <div class="sw-meta">
                        <div class="sw-name-row">
                          <span class="sw-name">${e.pinned?"📌 ":""}${l(e.alias)}</span>
                          ${i}
                        </div>
                        <div class="sw-quota-mini">
                          <div class="quota-bar"><div class="quota-fill ${a.isExtra?"extra":a.pct>=98?"full":""}" style="width:${Math.min(100,Math.max(0,a.pct))}%"></div></div>
                          <span>${l(a.label)}</span>
                        </div>
                      </div>
                      ${n?'<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="var(--primary)" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"><polyline points="20 6 9 17 4 12"/></svg>':""}
                    </button>
                  `}).join("")}
      </div>
      <div class="switcher-foot">
        <button class="sw-foot-btn" id="btn-sw-best">⚡ Most quota</button>
        <button class="sw-foot-btn ${h==="account_settings"?"active":""}" id="btn-sw-acc-settings">⚙️ Account settings</button>
        <button class="sw-foot-btn ${h==="relay_settings"?"active":""}" id="btn-sw-relay-conn">🔗 Relay connection</button>
      </div>
    </div>
  `}function Ie(){const t=ge(),e=t.find(i=>i.id===o)||t[0]||null,n=t.some(i=>i.botState==="needs_auth"),a=t.length;return`
    <button class="composer-av-btn" data-open-switcher="1" aria-expanded="${E?"true":"false"}" aria-label="Switch Muse account">
      <div class="composer-av-circle">
        ${e?.avatarUrl?`<img src="${l(e.avatarUrl)}" alt="" />`:l(D(e?.alias||"M"))}
      </div>
      ${n?'<span class="composer-av-badge warn">!</span>':a>1?`<span class="composer-av-badge">${a}</span>`:""}
    </button>
  `}function Fe(t){const e=t?w?.accounts.find(u=>u.id===t):null;if(!e)return`
      <header class="app-header">
        ${_()}
        <div class="header-main-row">
          <div class="header-left">
            <span class="conn-dot ${G()}"></span>
            <div>
              <div class="header-title">Syncing accounts</div>
              <div class="header-sub">${l(k.error||"Connecting to the desktop…")}</div>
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
        <div class="empty-state">${w?"No Muse accounts added on the desktop yet":"Connecting to Muse Switcher on the desktop…"}</div>
      </main>
      ${U()}
      ${j()}
    `;const n=Be(e);L=n.fp;const a=w?.quickPrompts??[],i=ne(e),s=!!V.get(e.id)?.threads?.some(u=>u.unread),c=n.isWorking?"Muse is replying…":k.error?k.error:i.label;return`
    <header class="app-header">
      ${_()}
      <div class="header-main-row">
        <button class="icon-btn hamburger-btn" id="btn-open-threads" title="Side chats & conversations" aria-label="Side chat list">
          <svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><line x1="3" y1="6" x2="21" y2="6"/><line x1="3" y1="12" x2="16" y2="12"/><line x1="3" y1="18" x2="21" y2="18"/></svg>
          ${s?'<span class="unread-dot"></span>':""}
        </button>
        <button class="header-account-btn" data-open-switcher="1" aria-label="Switch Muse account">
          <div class="sw-av-wrap">
            <div class="avatar sm">${e.avatarUrl?`<img src="${l(e.avatarUrl)}" alt="" />`:l(D(e.alias))}</div>
            <span class="sw-status-dot ${te(e)}"></span>
          </div>
          <div style="min-width:0;text-align:left">
            <div class="header-title-row">
              <span class="header-title">${l(e.alias)}</span>
              <svg class="header-chevron ${E?"open":""}" width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="var(--text-muted)" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><polyline points="6 9 12 15 18 9"/></svg>
            </div>
            <div class="header-sub" id="chat-header-sub">${l(c)}</div>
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
    ${P&&a.length?`<div class="quick-chips">
            ${a.map(u=>`<button class="chip" data-quick-prompt="${l(u.content)}">${l(u.label)}</button>`).join("")}
          </div>`:""}
    <div class="composer-bar">
      ${Ie()}
      <div class="composer-pill">
        ${a.length?`<button class="composer-inline-btn ${P?"active":""}" id="btn-toggle-prompts" title="Shortcuts" aria-label="Shortcuts">
                <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="m12 3-1.9 5.8a2 2 0 0 1-1.3 1.3L3 12l5.8 1.9a2 2 0 0 1 1.3 1.3L12 21l1.9-5.8a2 2 0 0 1 1.3-1.3L21 12l-5.8-1.9a2 2 0 0 1-1.3-1.3L12 3Z"/></svg>
              </button>`:""}
        <textarea id="chat-input" class="composer-input" rows="1" enterkeyhint="send" placeholder="Message ${l(e.alias)}…"></textarea>
        <button id="btn-send-chat" class="send-btn" ${q?"disabled":""} aria-label="Send">
          <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"><line x1="12" y1="19" x2="12" y2="5"/><polyline points="5 12 12 5 19 12"/></svg>
        </button>
      </div>
    </div>
    ${U()}
    ${Ge()}
    ${j()}
  `}function We(){const t=o?w?.accounts.find(s=>s.id===o):null;if(B&&B.accountId===o){const s=B,c=s.tabs??[],u=s.items??[],v=s.actions??[],m=s.messages??[],y=!!s.snapshotDataUrl,f=c.length>0||u.length>0||v.length>0||m.length>0||!!s.summaryText,$=y&&(ue==="mirror"||!f);return`
      <header class="app-header">
        ${_()}
        <div class="header-main-row">
          <div class="header-left">
            <button class="icon-btn" id="btn-back-spaces-list" aria-label="Back to Spaces list">
              <svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round"><polyline points="15 18 9 12 15 6"/></svg>
            </button>
            <div style="min-width:0">
              <div class="header-title">${l(s.title)}</div>
              <div class="header-sub">${l(t?.alias||"Muse")} · ${$?"Live page sync":"Space content"}</div>
            </div>
          </div>
          <div class="header-actions">
            ${s.hasComposer||m.length>0?'<button class="btn sm primary" id="btn-space-open-chat">💬 Go to chat</button>':""}
            <button class="icon-btn" id="btn-refresh-space-detail" title="Refresh space content" aria-label="Refresh space content">
              <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="23 4 23 10 17 10"/><path d="M20.49 15a9 9 0 1 1-2.12-9.36L23 10"/></svg>
            </button>
          </div>
        </div>
      </header>
      <main class="main-scroll">
        ${y&&f?`<div class="space-mode-pills">
                <button class="space-mode-pill ${$?"active":""}" data-space-mode="mirror">🖥️ Live page</button>
                <button class="space-mode-pill ${$?"":"active"}" data-space-mode="cards">📄 Text cards</button>
              </div>`:""}
        ${$?`<div class="space-mirror-card">
                <div class="space-mirror-stage" id="space-mirror-stage">
                  <img class="space-mirror-img" id="space-mirror-img" src="${s.snapshotDataUrl}" alt="${l(s.title)}" draggable="false" />
                  ${O||A?'<div class="space-mirror-busy"><span class="space-mirror-busy-pill">Syncing the page view…</span></div>':""}
                </div>
                <div class="space-mirror-bar">
                  <span class="space-mirror-hint">Tap the view to control the page</span>
                  <div class="space-mirror-controls">
                    <button class="btn sm" id="btn-space-scroll-up" ${O?"disabled":""}>↑ Scroll up</button>
                    <button class="btn sm" id="btn-space-scroll-down" ${O?"disabled":""}>↓ Scroll down</button>
                    <button class="btn sm" id="btn-space-snap-refresh" ${O?"disabled":""}>↻ Refresh</button>
                  </div>
                </div>
              </div>`:""}
        ${$?"":`${c.length>0?`<div class="sub-tabs">
                      ${c.map(b=>`<button class="sub-tab ${b.active?"active":""}" data-open-space-href="${l(b.href||"")}" data-open-space-label="${l(b.label)}">${l(b.label)}</button>`).join("")}
                    </div>`:""}
              ${v.length>0?`<div class="action-pills">
                      ${v.slice(0,6).map(b=>`<button class="chip" data-space-action="${l(b.label)}">${l(b.label)}</button>`).join("")}
                    </div>`:""}
              ${u.length>0?`<div class="spaces-list" style="margin-bottom:12px">
                      ${u.map(b=>`
                        <button class="space-card" data-open-space-href="${l(b.href||"")}" data-open-space-label="${l(b.title)}">
                          <div class="space-card-meta">
                            <div class="space-card-title">${l(b.title)}</div>
                            ${b.subtitle?`<div class="space-card-sub">${l(b.subtitle)}</div>`:""}
                          </div>
                          <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="var(--text-muted)" stroke-width="2.2"><polyline points="9 18 15 12 9 6"/></svg>
                        </button>
                      `).join("")}
                    </div>`:""}
              ${m.length>0?`<div class="card">
                      <h2>Recent activity in this Space</h2>
                      <div style="display:flex;flex-direction:column;gap:8px;margin-top:8px">
                        ${m.slice(-8).map(b=>`
                          <div class="msg-row ${b.role}" style="max-width:100%">
                            <div class="msg-sender ${b.role==="user"?"user-side":""}"><span>${b.role==="user"?"Me":l(t?.alias||"Muse")}</span></div>
                            <div class="bubble">${he(b.content)}</div>
                          </div>
                        `).join("")}
                      </div>
                    </div>`:s.summaryText?`<div class="card">
                        <h2>${l(s.title)}</h2>
                        <div class="summary-pre">${l(s.summaryText)}</div>
                      </div>`:`<div class="card">
                        <h2>${l(s.title)}</h2>
                        <p style="margin-bottom:10px">${s.hasCrossOriginIframe?"This Space is an interactive mini web page generated by Muse (embedded isolated canvas). Update to the latest version on the macOS desktop to enable “Live page sync”, or view it directly on the desktop.":"This Space has no readable text yet. Tap ↻ at the top right to refresh, or view it on the desktop."}</p>
                        <button class="btn sm" id="btn-spaces-focus-desktop">🖥️ Show on desktop</button>
                      </div>`}`}
      </main>
      ${U()}
      ${j()}
    `}const e=o?ee.get(o):null,n=o?V.get(o)?.spaces??[]:[],a=e?.items&&e.items.length>0?e.items.filter(s=>!s.isToggle&&s.title&&s.title.length>=2).slice(0,24).map((s,c)=>({id:s.href||`sp_item_${c}`,title:s.title,preview:s.subtitle||"",href:s.href||""})):[],i=(e?.spaces&&e.spaces.length>0?e.spaces:n.length>0?n:a)??[],r=e?.newSpaceLabel||"";return`
    <header class="app-header">
      ${_()}
      <div class="header-main-row">
        <button class="header-account-btn" data-open-switcher="1" aria-label="Switch Muse account">
          <div class="sw-av-wrap">
            <div class="avatar sm">${t?.avatarUrl?`<img src="${l(t.avatarUrl)}" alt="" />`:l(D(t?.alias||"M"))}</div>
            ${t?`<span class="sw-status-dot ${te(t)}"></span>`:""}
          </div>
          <div style="min-width:0;text-align:left">
            <div class="header-title-row">
              <span class="header-title">Spaces · ${l(t?.alias||"Muse")}</span>
              <svg class="header-chevron ${E?"open":""}" width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="var(--text-muted)" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><polyline points="6 9 12 15 18 9"/></svg>
            </div>
            <div class="header-sub">${i.length>0?`${i.length} spaces · tap to sync the page`:"Sync this account’s Muse Spaces"}</div>
          </div>
        </button>
        <div class="header-actions">
          ${r?`<button class="btn sm" id="btn-new-space" data-new-space-label="${l(r)}">+ New</button>`:""}
          <button class="icon-btn" id="btn-refresh-spaces" title="Refresh Spaces" aria-label="Refresh Spaces">
            <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="23 4 23 10 17 10"/><path d="M20.49 15a9 9 0 1 1-2.12-9.36L23 10"/></svg>
          </button>
        </div>
      </div>
    </header>
    <main class="main-scroll">
      ${A&&i.length===0?`<div class="skeleton-wrap">
              <div class="skel-bubble" style="width:100%;height:64px"></div>
              <div class="skel-bubble" style="width:100%;height:64px"></div>
              <div class="skel-bubble" style="width:100%;height:64px"></div>
            </div>`:i.length>0?`<div class="spaces-list">
                ${i.map(s=>`
                  <button class="space-card" data-open-space-href="${l(s.href||"")}" data-open-space-label="${l(s.title)}">
                    <div class="thread-ico">
                      <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect width="7" height="7" x="3" y="3" rx="1.5"/><rect width="7" height="7" x="14" y="3" rx="1.5"/><rect width="7" height="7" x="14" y="14" rx="1.5"/><rect width="7" height="7" x="3" y="14" rx="1.5"/></svg>
                      ${s.unread?'<span class="unread-dot" style="top:-2px;right:-2px"></span>':""}
                    </div>
                    <div class="space-card-meta">
                      <div class="space-card-title">${l(s.title)}</div>
                      ${s.preview?`<div class="space-card-sub">${l(s.preview)}</div>`:""}
                    </div>
                    <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="var(--text-muted)" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="9 18 15 12 9 6"/></svg>
                  </button>
                `).join("")}
              </div>`:`<div class="card">
                <h2>${l(t?.alias||"Current account")} · Spaces</h2>
                <p>No spaces found in the sidebar yet. Sync again, or view the live page currently open on the desktop.</p>
                <div style="display:flex;gap:8px;margin-top:12px;flex-wrap:wrap">
                  <button class="btn primary sm" id="btn-spaces-reload" style="flex:1">↻ Reload Spaces</button>
                  <button class="btn sm" id="btn-spaces-live-current" style="flex:1">🖥️ View live desktop page</button>
                </div>
                <div style="margin-top:8px">
                  <button class="btn sm" id="btn-spaces-focus-desktop" style="width:100%">Switch to this account on the desktop</button>
                </div>
              </div>`}
    </main>
    ${U()}
    ${j()}
  `}function Ke(){const t=w?.groups??[];return`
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
  `}function ze(t){const e=K.get(t)||w?.groups.find(i=>i.id===t),n=Le(e);z=n.fp;const a=e?.members??[];return`
    <header class="app-header">
      ${_()}
      <div class="header-main-row">
        <div class="header-left">
          <button class="icon-btn" id="btn-back-groups" aria-label="Back to group chat list">
            <svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round"><polyline points="15 18 9 12 15 6"/></svg>
          </button>
          <div style="min-width:0">
            <div class="header-title">${l(e?.name||"Group chat")}</div>
            <div class="header-sub">${a.length} members · ${l(e?.workflowMode||"parallel")}</div>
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
      ${a.map(i=>`<button class="chip" data-mention="@${l(i.name)} ">@${l(i.name)}</button>`).join("")}
    </div>
    <div class="composer-bar">
      ${Ie()}
      <div class="composer-pill">
        <textarea id="group-input" class="composer-input" rows="1" enterkeyhint="send" placeholder="Message the group — @ a member or @Muse…"></textarea>
        <button id="btn-send-group" class="send-btn" ${q?"disabled":""} aria-label="Send">
          <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"><line x1="12" y1="19" x2="12" y2="5"/><polyline points="5 12 12 5 19 12"/></svg>
        </button>
      </div>
    </div>
    ${U()}
    ${j()}
  `}function Ve(){const t=o?w?.accounts.find(c=>c.id===o):null,e=t?.quotaDetail,n=t?ne(t):null,a=pe.get(`${o||""}:settings`),i=a?.tabs??[],r=a?.items??[],s=a?.actions??[];return`
    <header class="app-header">
      ${_()}
      <div class="header-main-row">
        <button class="header-account-btn" data-open-switcher="1" aria-label="Switch Muse account">
          <div class="sw-av-wrap">
            <div class="avatar sm">${t?.avatarUrl?`<img src="${l(t.avatarUrl)}" alt="" />`:l(D(t?.alias||"M"))}</div>
            ${t?`<span class="sw-status-dot ${te(t)}"></span>`:""}
          </div>
          <div style="min-width:0;text-align:left">
            <div class="header-title-row">
              <span class="header-title">${l(t?.alias||"Muse")} · Account settings</span>
              <svg class="header-chevron ${E?"open":""}" width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="var(--text-muted)" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><polyline points="6 9 12 15 18 9"/></svg>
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
        <p>${l(a?.url?a.url.replace(/^https?:\/\//,""):"Syncing this account's Muse web settings from the desktop…")}</p>
        ${i.length>0?`<div class="sub-tabs">
                ${i.map(c=>`<button class="sub-tab ${c.active?"active":""}" data-open-settings-href="${l(c.href||"")}" data-open-settings-label="${l(c.label)}">${l(c.label)}</button>`).join("")}
              </div>`:""}
        ${s.length>0?`<div class="action-pills">
                ${s.slice(0,6).map(c=>`<button class="chip" data-open-settings-label="${l(c.label)}">${l(c.label)}</button>`).join("")}
              </div>`:""}
        ${A&&!a?`<div class="skeleton-wrap">
                <div class="skel-bubble" style="width:100%;height:54px"></div>
                <div class="skel-bubble" style="width:100%;height:54px"></div>
              </div>`:r.length>0?`<div class="spaces-list">
                  ${r.slice(0,20).map(c=>`
                    <button class="space-card" data-open-settings-href="${l(c.href||"")}" data-open-settings-label="${l(c.title)}">
                      <div class="space-card-meta">
                        <div class="space-card-title">${l(c.title)}</div>
                        ${c.subtitle?`<div class="space-card-sub">${l(c.subtitle)}</div>`:""}
                      </div>
                      ${c.isToggle?`<span class="badge ${c.checked?"ok":""}">${c.checked?"On":"Off"}</span>`:'<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="var(--text-muted)" stroke-width="2.2"><polyline points="9 18 15 12 9 6"/></svg>'}
                    </button>
                  `).join("")}
                </div>`:a?.summaryText?`<div class="summary-pre">${l(a.summaryText)}</div>`:'<p style="margin-bottom:0">No web settings items found for this account yet — tap ↻ at the top right to retry, or tap “Show on desktop” above to view them directly.</p>'}
      </div>
    </main>
    ${U()}
    ${j()}
  `}function Je(){const t=d?.config;return`
    <header class="app-header">
      ${_()}
      <div class="header-main-row">
        <div class="header-left">
          <button class="icon-btn" id="btn-back-from-relay" aria-label="Back">
            <svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round"><polyline points="15 18 9 12 15 6"/></svg>
          </button>
          <div>
            <div class="header-title">Muse Relay Link settings</div>
            <div class="header-sub">${k.hostOnline?"Desktop online":k.error||"Waiting to connect"}</div>
          </div>
        </div>
      </div>
    </header>
    <main class="main-scroll">
      <div class="card">
        <h2>Phone Link connection status</h2>
        <div class="kv-row"><span>Connection method</span><span>${t?.mode==="relay"?"Public E2EE relay":"LAN / Tailscale direct connection"}</span></div>
        <div class="kv-row"><span>Target address</span><span>${l(t?.mode==="relay"?t.relayUrl:t?.hostUrl||"-")}</span></div>
        <div class="kv-row"><span>Host computer</span><span>${l(w?.hostName||"-")} (${l(w?.platform||"-")})</span></div>
        <div class="kv-row"><span>Desktop version</span><span>${w?.appVersion?`v${l(w.appVersion)}`:"-"}</span></div>
        <div class="kv-row"><span>Round-trip latency</span><span>${k.latencyMs!=null?`${k.latencyMs} ms`:"-"}</span></div>
        <div style="display:flex;gap:8px;margin-top:14px;flex-wrap:wrap">
          <button id="btn-copy-pair-url" class="btn" style="flex:1">Copy pairing link</button>
          <button id="btn-reconnect" class="btn primary" style="flex:1">Reconnect</button>
          <button id="btn-unpair" class="btn danger" style="flex:1">Unpair</button>
        </div>
      </div>
      <div class="card">
        <h2>About Muse Switcher</h2>
        <p style="margin-bottom:0">• <strong>iPhone Safari</strong>：Tap “Share” at the bottom → “Add to Home Screen” to open full-screen instantly and remember the pairing.<br/>• <strong>Open source</strong>：<a href="${xe}" target="_blank" rel="noopener noreferrer" style="color:var(--primary);font-weight:600">github.com/lucaisgrowing/muse-switcher</a></p>
      </div>
    </main>
    ${U()}
    ${j()}
  `}function se(t){if(h!=="account_chat"||o!==t)return!1;const e=w?.accounts.find(c=>c.id===t),n=document.getElementById("chat-messages-scroll");if(!e||!n)return!1;const a=Be(e);if(a.fp===L)return!0;const i=n.scrollHeight-n.scrollTop-n.clientHeight<120;L=a.fp,n.innerHTML=a.html,Ce(),i&&(n.scrollTop=n.scrollHeight);const r=document.getElementById("chat-header-sub");if(r){const c=ne(e);r.textContent=a.isWorking?"Muse is replying…":`${c.label}${k.latencyMs!=null?` · ${k.latencyMs}ms`:""}`}const s=document.getElementById("approval-banner-slot");return s&&(s.innerHTML=a.needsApproval?`<div class="approval-banner">
          <span>⚠️ This account has a tool authorization awaiting confirmation</span>
          <button class="btn sm primary" id="btn-approve-pending">Allow all</button>
        </div>`:"",document.getElementById("btn-approve-pending")?.addEventListener("click",()=>void Me())),!0}function Qe(t){if(h!=="group_chat"||x!==t)return!1;const e=document.getElementById("chat-messages-scroll");if(!e)return!1;const n=K.get(t)||w?.groups.find(r=>r.id===t),a=Le(n);if(a.fp===z)return!0;const i=e.scrollHeight-e.scrollTop-e.clientHeight<120;return z=a.fp,e.innerHTML=a.html,i&&(e.scrollTop=e.scrollHeight),!0}function p(t=!1){const e=document.getElementById("app");if(!e)return;const n=document.activeElement,a=n?.id||"",i=n&&(a==="chat-input"||a==="group-input"||a==="pair-url-input")?n.value:null;if(d?h==="group_chat"&&x?e.innerHTML=ze(x):h==="groups"?e.innerHTML=Ke():h==="spaces"?(H(),e.innerHTML=We()):h==="account_settings"?(H(),e.innerHTML=Ve()):h==="relay_settings"?e.innerHTML=Je():(H(),e.innerHTML=Fe(o)):e.innerHTML=De(),i!==null&&a){const s=document.getElementById(a);s&&(s.value=i,s instanceof HTMLTextAreaElement&&R(s),s.focus())}const r=document.getElementById("chat-messages-scroll");r&&t&&(r.scrollTop=r.scrollHeight),Xe()}async function T(t=!0){if(d)try{const e=o,n=await d.rpc("relay.snapshot"),a=JSON.stringify({a:n.accounts.map(r=>[r.id,r.alias,r.authState,r.botState,r.quotaPercent,r.quotaText]),g:n.groups.map(r=>[r.id,r.messageCount])});w=n,H();const i=!e&&!!o;i||!E&&a!==N&&h!=="account_chat"?(N=a,p(i)):a!==N&&(N=a,o&&!se(o)&&!E&&p(!1)),h==="account_chat"&&o&&(!M.has(o)||o!==e)&&I(o,!0)}catch(e){t||g(e instanceof Error?e.message:"Refresh failed")}}async function I(t,e=!0){if(d)try{const n=M.has(t),a=await d.rpc("relay.getChat",{accountId:t});if(M.set(t,a),h==="account_chat"&&o===t){if(!se(t))p(!n);else if(!n){const i=document.getElementById("chat-messages-scroll");i&&(i.scrollTop=i.scrollHeight)}}}catch(n){e||g(n instanceof Error?n.message:"Failed to load chat")}}async function Y(t,e=!0){if(d)try{const n=K.has(t),a=await d.rpc("relay.getGroup",{groupId:t});K.set(t,a),h==="group_chat"&&x===t&&(Qe(t)||p(!n))}catch(n){e||g(n instanceof Error?n.message:"Failed to load group chat")}}function Ye(){ie&&window.clearInterval(ie);let t=0;ie=window.setInterval(()=>{!d||document.hidden||(t+=1,h==="account_chat"&&o?(I(o,!0),t%4===0&&T(!0)):h==="group_chat"&&x?Y(x,!0):T(!0))},2400)}async function le(t){$e(t),d?.destroy(),d=new je(t,e=>{k=e;const n=document.getElementById("brand-status-text"),a=document.getElementById("btn-open-relay-settings");if(n&&a){const i=e.hostOnline?`${t.mode==="relay"?"E2EE":"LAN"}${e.latencyMs!=null?` · ${e.latencyMs}ms`:""}`:e.error?"Reconnecting…":"Connecting…";n.textContent=i;const r=a.querySelector(".conn-dot");r&&(r.className=`conn-dot ${G()}`)}else{const i=document.querySelector(".conn-dot");i&&(i.className=`conn-dot ${G()}`)}}),p(!1),await d.connect(),t.mode==="relay"?window.setTimeout(()=>void T(!0),450):await T(!1),Ye()}function oe(t){if(o=t,Pe(t),E=!1,S=!1,P=!1,B=null,h==="spaces"){p(!1),X(t,!1);return}if(h==="account_settings"){p(!1),W(t,"settings",!1,{targetBucket:"settings"});return}h="account_chat",L="",p(!0),I(t,!1)}async function be(t,e=!0){if(d){ce=!0,S&&p(!1);try{const n=await d.rpc("relay.listThreads",{accountId:t},18e3);V.set(t,n),Array.isArray(n.spaces)&&n.spaces.length>0&&ee.set(t,{accountId:t,title:"Spaces",url:n.url,spaces:n.spaces,navTabs:n.navTabs,newSpaceLabel:n.newSpaceLabel})}catch(n){e||g(n instanceof Error?n.message:"Failed to sync side chat list")}finally{ce=!1,(S||h==="account_chat")&&p(!1)}}}async function X(t,e=!0){if(d){A=!0,h==="spaces"&&p(!1);try{const n=await d.rpc("relay.listSpaces",{accountId:t},2e4);ee.set(t,n)}catch(n){e||g(n instanceof Error?n.message:"Failed to sync the Spaces list")}finally{A=!1,h==="spaces"&&p(!1)}}}async function J(t,e){if(!d||!o)return;const n=o;A=!0,g(e?`Opening “${e}”…`:"Syncing the current Space page…",1600),B&&p(!1);try{const a=await d.rpc("relay.openSpace",{accountId:n,href:t||void 0,label:e||void 0},28e3);B=a,a.snapshotDataUrl&&(ue="mirror"),a.messages&&a.messages.length>0&&M.set(n,{accountId:n,title:a.title,url:a.url,isGenerating:!!a.isGenerating,hasPendingApproval:!1,messages:a.messages})}catch(a){g(a instanceof Error?a.message:"Failed to open Space")}finally{A=!1,p(!1)}}async function F(t,e){if(!d||!o||!B||O)return;const n=o,a=B.title,i=B.cropRect||void 0;O=!0,p(!1);try{const r=await d.rpc("relay.interactSpace",{accountId:n,action:t,title:a,cropRect:i,rx:e?.rx,ry:e?.ry,deltaY:e?.deltaY},24e3);B=r,r.messages&&r.messages.length>0&&M.set(n,{accountId:n,title:r.title,url:r.url,isGenerating:!!r.isGenerating,hasPendingApproval:!1,messages:r.messages})}catch(r){g(r instanceof Error?r.message:"Failed to sync the page action")}finally{O=!1,p(!1)}}async function re(t,e){if(!d||!o)return;const n=o;S=!1,h="account_chat",g(`Switching to “${e||"Chat"}”…`,1400),p(!1);try{const a=await d.rpc("relay.selectThread",{accountId:n,href:t||void 0,label:e||void 0},22e3);M.set(n,a),L="",o===n&&h==="account_chat"&&p(!0)}catch(a){g(a instanceof Error?a.message:"Failed to switch side chat")}}async function W(t,e,n=!0,a){if(d){A=!0,(h==="spaces"||h==="account_settings")&&p(!1);try{const i=await d.rpc("relay.navigateSection",{accountId:t,section:e,url:a?.url,clickLabel:a?.clickLabel},22e3),r=a?.targetBucket??(e==="settings"||h==="account_settings"?"settings":"spaces");pe.set(`${t}:${r}`,i)}catch(i){n||g(i instanceof Error?i.message:"Failed to load page")}finally{A=!1,p(!1)}}}function C(t){if(E=!1,S=!1,P=!1,t==="groups"){h="groups",x=null,p(!1),T(!0);return}if(t==="spaces"){H(),B=null,h="spaces",p(!1),o&&X(o,!1);return}if(t==="account_settings"){H(),h="account_settings",p(!1),o&&W(o,"settings",!1,{targetBucket:"settings"});return}if(t==="relay_settings"){h="relay_settings",p(!1);return}if(H(),h="account_chat",L="",p(!0),o){const e=o;d?.rpc("relay.navigateSection",{accountId:e,section:"chat"}).catch(()=>{}),I(e,!0)}}async function Me(){if(!(!o||!d))try{await d.rpc("relay.approvePending",{accountId:o}),g("Approval sent"),window.setTimeout(()=>o&&void I(o,!0),900)}catch(t){g(t instanceof Error?t.message:"Authorization failed")}}async function Ze(){if(!o||!d)return;const t=o,e=document.getElementById("btn-load-earlier");e&&(e.disabled=!0,e.textContent="Loading earlier history…");try{const n=await d.rpc("relay.loadEarlierChat",{accountId:t},2e4);M.set(t,n),h==="account_chat"&&o===t&&(L="",se(t))}catch(n){g(n instanceof Error?n.message:"Failed to load earlier history"),e&&(e.disabled=!1,e.textContent="↑ Load earlier history")}}function Ce(){document.getElementById("btn-load-earlier")?.addEventListener("click",()=>void Ze()),document.getElementById("btn-sync-history-empty")?.addEventListener("click",()=>{o&&(g("Syncing this account’s history…",1600),L="",I(o,!1))})}function Xe(){Ce(),document.getElementById("btn-pair-submit")?.addEventListener("click",()=>{const s=document.getElementById("pair-url-input")?.value||"",c=ye(s,window.location.origin);if(!c){/^wss?:\/\//i.test(s.trim())||s.includes(".workers.dev")?g("This is a bare relay address — go back to the desktop and tap “Copy public pairing link” (includes room ID and key), then paste it here",4e3):g("Pairing link not recognized — tap “Copy pairing link” on the desktop and paste the full link",3200);return}Ee(c),le(c),g("Paired — connecting to the desktop…")}),document.querySelectorAll("[data-open-switcher]").forEach(s=>{s.addEventListener("click",()=>{S=!1,E=!E,p(!1)})}),document.getElementById("btn-open-threads")?.addEventListener("click",()=>{E=!1,S=!S,p(!1),S&&o&&be(o,!1)}),document.getElementById("threads-backdrop")?.addEventListener("click",()=>{S=!1,p(!1)}),document.getElementById("btn-close-threads")?.addEventListener("click",()=>{S=!1,p(!1)}),document.getElementById("btn-drawer-refresh-threads")?.addEventListener("click",()=>{o&&be(o,!1)}),document.getElementById("btn-open-relay-settings")?.addEventListener("click",()=>{C("relay_settings")}),document.getElementById("btn-back-from-relay")?.addEventListener("click",()=>{C("account_chat")}),document.getElementById("btn-drawer-new-chat")?.addEventListener("click",async s=>{if(!o||!d)return;const c=s.currentTarget?.dataset.newSideLabel||"";S=!1;try{c?(await re("",c),g("New side chat started")):(await d.rpc("relay.newChat",{accountId:o}),M.delete(o),Q.delete(o),L="",g("New chat started"),p(!0),window.setTimeout(()=>o&&void I(o,!0),1200))}catch(u){g(u instanceof Error?u.message:"Failed to start a new chat")}}),document.querySelectorAll("[data-select-thread-idx]").forEach(s=>{s.addEventListener("click",()=>{re(s.dataset.threadHref||"",s.dataset.threadLabel||"")})}),document.querySelectorAll("[data-open-muse-nav-label]").forEach(s=>{s.addEventListener("click",async()=>{if(!o)return;const c=s.dataset.openMuseNavHref||"",u=s.dataset.openMuseNavLabel||"";S=!1,/spaces|空间/i.test(c+" "+u)?C("spaces"):/settings|设置/i.test(c+" "+u)?C("account_settings"):(h="spaces",p(!1),await W(o,"openItem",!1,{url:c,clickLabel:u,targetBucket:"spaces"}))})}),document.getElementById("btn-drawer-go-main")?.addEventListener("click",()=>{re("https://muse.ai/","Main chat")}),document.getElementById("btn-drawer-go-spaces")?.addEventListener("click",()=>C("spaces")),document.getElementById("btn-drawer-go-acc-settings")?.addEventListener("click",()=>C("account_settings")),document.querySelectorAll("[data-nav-tab]").forEach(s=>{s.addEventListener("click",()=>{const c=s.dataset.navTab;c&&C(c)})}),document.getElementById("btn-refresh-spaces")?.addEventListener("click",()=>{o&&X(o,!1)}),document.getElementById("btn-spaces-reload")?.addEventListener("click",()=>{o&&X(o,!1)}),document.getElementById("btn-spaces-live-current")?.addEventListener("click",()=>{J("","")}),document.getElementById("btn-new-space")?.addEventListener("click",s=>{const c=s.currentTarget?.dataset.newSpaceLabel||"New space";J("",c)}),document.getElementById("btn-back-spaces-list")?.addEventListener("click",()=>{B=null,p(!1)}),document.getElementById("btn-refresh-space-detail")?.addEventListener("click",()=>{B&&F("refresh")}),document.getElementById("btn-space-snap-refresh")?.addEventListener("click",()=>{F("refresh")}),document.getElementById("btn-space-scroll-up")?.addEventListener("click",()=>{F("scroll",{deltaY:-440})}),document.getElementById("btn-space-scroll-down")?.addEventListener("click",()=>{F("scroll",{deltaY:440})}),document.querySelectorAll("[data-space-mode]").forEach(s=>{s.addEventListener("click",()=>{const c=s.dataset.spaceMode;(c==="mirror"||c==="cards")&&(ue=c,p(!1))})}),document.getElementById("space-mirror-stage")?.addEventListener("click",s=>{if(O)return;const c=s.currentTarget,u=document.getElementById("space-mirror-img");if(!c||!u)return;const v=u.getBoundingClientRect();if(v.width<20||v.height<20)return;const m=Math.max(0,Math.min(1,(s.clientX-v.left)/v.width)),y=Math.max(0,Math.min(1,(s.clientY-v.top)/v.height)),f=document.createElement("span");f.className="space-tap-dot",f.style.left=`${m*100}%`,f.style.top=`${y*100}%`,c.appendChild(f),window.setTimeout(()=>f.remove(),480),F("tap",{rx:m,ry:y})}),document.getElementById("btn-space-open-chat")?.addEventListener("click",()=>{h="account_chat",L="",p(!0),o&&I(o,!0)}),document.getElementById("btn-spaces-focus-desktop")?.addEventListener("click",async()=>{!o||!d||(await d.rpc("relay.navigateSection",{accountId:o,section:"focusDesktop"}),g("Switched to this account on the desktop"))}),document.querySelectorAll("[data-open-space-label]").forEach(s=>{s.addEventListener("click",()=>{J(s.dataset.openSpaceHref||"",s.dataset.openSpaceLabel||"")})}),document.querySelectorAll("[data-space-action]").forEach(s=>{s.addEventListener("click",()=>{J("",s.dataset.spaceAction||"")})}),document.getElementById("btn-set-refresh-quota")?.addEventListener("click",async()=>{g("Syncing all account quotas…",1400);try{await d?.rpc("relay.refreshQuota",{})}catch{}N="",await T(!1),p(!1)}),document.getElementById("btn-set-reload-web")?.addEventListener("click",async()=>{!o||!d||(g("Refreshing this account’s Muse web page…",1500),await d.rpc("relay.navigateSection",{accountId:o,section:"reload"}),g("Page refreshed"))}),document.getElementById("btn-set-open-muse-settings")?.addEventListener("click",()=>{o&&(g("Syncing this account's Muse web settings…",1500),W(o,"settings",!1,{targetBucket:"settings"}))}),document.getElementById("btn-set-focus-desktop")?.addEventListener("click",async()=>{!o||!d||(await d.rpc("relay.navigateSection",{accountId:o,section:"focusDesktop"}),g("Switched to this account on the desktop"))}),document.getElementById("btn-set-go-chat")?.addEventListener("click",()=>C("account_chat")),document.querySelectorAll("[data-open-settings-label]").forEach(s=>{s.addEventListener("click",async()=>{if(!o)return;const c=s.dataset.openSettingsHref||"",u=s.dataset.openSettingsLabel||"";g(`Syncing “${u}”…`,1400),await W(o,"openItem",!1,{url:c,clickLabel:u,targetBucket:"settings"})})}),document.getElementById("switcher-backdrop")?.addEventListener("click",()=>{E=!1,p(!1)}),document.getElementById("btn-close-sheet")?.addEventListener("click",()=>{E=!1,p(!1)}),document.querySelectorAll("[data-switch-account]").forEach(s=>{s.addEventListener("click",()=>{const c=s.dataset.switchAccount;c&&oe(c)})}),document.getElementById("btn-sw-refresh")?.addEventListener("click",async()=>{g("Syncing all account statuses…",1200);try{await d?.rpc("relay.refreshQuota",{})}catch{}N="",await T(!1),p(!1)}),document.getElementById("btn-sw-best")?.addEventListener("click",async()=>{if(d){E=!1;try{const s=await d.rpc("relay.switchBest",{handoff:!1});s?.accountId&&(g(`Switched to the account with the most quota: ${s.alias||""}`),oe(s.accountId))}catch(s){g(s instanceof Error?s.message:"Switch failed")}}}),document.getElementById("btn-sw-acc-settings")?.addEventListener("click",()=>C("account_settings")),document.getElementById("btn-sw-relay-conn")?.addEventListener("click",()=>C("relay_settings")),document.getElementById("btn-refresh-snapshot")?.addEventListener("click",async()=>{g("Syncing desktop status…",1200),N="",await T(!1),p(!1)}),document.querySelectorAll("[data-open-group]").forEach(s=>{s.addEventListener("click",()=>{const c=s.dataset.openGroup;c&&(x=c,h="group_chat",z="",p(!0),Y(c,!1))})}),document.getElementById("btn-back-groups")?.addEventListener("click",()=>{x=null,h="groups",p(!1),T(!0)}),document.getElementById("btn-refresh-chat")?.addEventListener("click",()=>{o&&(L="",I(o,!1))}),document.getElementById("btn-refresh-group")?.addEventListener("click",()=>{x&&(z="",Y(x,!1))}),document.getElementById("btn-new-chat")?.addEventListener("click",async()=>{if(!(!o||!d))try{await d.rpc("relay.newChat",{accountId:o}),M.delete(o),Q.delete(o),L="",g("New chat started"),p(!0),window.setTimeout(()=>o&&void I(o,!0),1200)}catch(s){g(s instanceof Error?s.message:"Failed to start a new chat")}}),document.getElementById("btn-handoff-chat")?.addEventListener("click",async()=>{if(!(!o||!d)){g("Extracting context and switching to the account with the most quota…");try{const s=await d.rpc("relay.switchBest",{currentAccountId:o,handoff:!0});s?.accountId&&(g(`Continued on ${s.alias||"the account with the most quota"}`),oe(s.accountId))}catch(s){g(s instanceof Error?s.message:"Failed to continue on another account")}}}),document.getElementById("btn-approve-pending")?.addEventListener("click",()=>void Me()),document.getElementById("btn-toggle-prompts")?.addEventListener("click",()=>{P=!P,p(!1)}),document.querySelectorAll("[data-quick-prompt]").forEach(s=>{s.addEventListener("click",()=>{const c=document.getElementById("chat-input");if(!c)return;c.value=s.dataset.quickPrompt||"",R(c),P=!1,p(!1);const u=document.getElementById("chat-input");u&&(u.value=s.dataset.quickPrompt||"",R(u),u.focus())})}),document.querySelectorAll("[data-mention]").forEach(s=>{s.addEventListener("click",()=>{const c=document.getElementById("group-input");if(!c)return;const u=s.dataset.mention||"";c.value=c.value?`${c.value.trimEnd()} ${u}`:u,R(c),c.focus()})});const t=document.getElementById("chat-input");t?.addEventListener("input",()=>R(t));const e=document.getElementById("group-input");e?.addEventListener("input",()=>R(e));const n=document.getElementById("app"),a=s=>{n?.classList.toggle("kb-open",s)};t?.addEventListener("focus",()=>a(!0)),t?.addEventListener("blur",()=>window.setTimeout(()=>a(!1),120)),e?.addEventListener("focus",()=>a(!0)),e?.addEventListener("blur",()=>window.setTimeout(()=>a(!1),120));const i=async()=>{const s=document.getElementById("chat-input");if(!s||!o||!d||q)return;const c=s.value.trim();if(!c)return;const u=o;q=!0,s.value="",R(s),Q.set(u,{text:c,atMs:Date.now()}),se(u);const v=document.getElementById("btn-send-chat");v&&(v.disabled=!0);try{await d.rpc("relay.sendChat",{accountId:u,text:c},35e3),window.setTimeout(()=>o===u&&void I(u,!0),900)}catch(m){g(m instanceof Error?m.message:"Send failed")}finally{q=!1;const m=document.getElementById("btn-send-chat");m&&(m.disabled=!1)}};document.getElementById("btn-send-chat")?.addEventListener("click",()=>void i()),t?.addEventListener("keydown",s=>{s.key==="Enter"&&!s.shiftKey&&!s.isComposing&&(s.preventDefault(),i())});const r=async()=>{const s=document.getElementById("group-input");if(!s||!x||!d||q)return;const c=s.value.trim();if(!c)return;const u=x;q=!0,s.value="",R(s);const v=document.getElementById("btn-send-group");v&&(v.disabled=!0);try{await d.rpc("relay.sendGroup",{groupId:u,text:c},35e3),await Y(u,!0)}catch(m){g(m instanceof Error?m.message:"Failed to send group message")}finally{q=!1;const m=document.getElementById("btn-send-group");m&&(m.disabled=!1)}};document.getElementById("btn-send-group")?.addEventListener("click",()=>void r()),e?.addEventListener("keydown",s=>{s.key==="Enter"&&!s.shiftKey&&!s.isComposing&&(s.preventDefault(),r())}),document.getElementById("btn-copy-pair-url")?.addEventListener("click",async()=>{if(!d)return;const s=qe(d.config);try{await navigator.clipboard.writeText(s),g("Pairing link copied — open it directly in Safari")}catch{g("Copy the link from the browser address bar instead",2800)}}),document.getElementById("btn-reconnect")?.addEventListener("click",()=>{d&&(le(d.config),g("Reconnecting…"))}),document.getElementById("btn-unpair")?.addEventListener("click",()=>{d?.destroy(),d=null,w=null,M.clear(),V.clear(),ee.clear(),B=null,pe.clear(),K.clear(),o=null,x=null,E=!1,S=!1,Oe(),g("Unpaired"),p(!1)})}"serviceWorker"in navigator&&window.location.protocol!=="file:"&&window.addEventListener("load",()=>{navigator.serviceWorker.register("./sw.js").catch(()=>{})});const et=Ue(),we=et||Re();we?le(we):p(!1);
