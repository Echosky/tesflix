// netui add-on for the car router, installed as /www/netui/tesla-bar.js (router-fix.sh adds the <script> tag).
// - Settings > Travel (#/settings/travel): travelmate controls, drawn with netui's own classes and sign-in.
//   It talks to the "tesla.travel" rpcd plugin (router/tesla-travel.sh) through netui's /ubus session.
// - A Tesflix link to the car home page (nginx on :8080).
// netui has no plug-in API, so this watches netui's page and adds its parts next to netui's own; nothing in
// netui's files is changed, and a netui upgrade only needs router-fix.sh to re-add the <script> tag.
(() => {
  const ROUTE = '/settings/travel';
  const HOME = `${location.protocol}//${location.hostname}:8080/home.html`;
  const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  const route = () => location.hash.replace(/^#?\/?/, '/').replace(/\?.*$/, '');
  const onTravel = () => route() === ROUTE;

  // netui's own building blocks (from its bundle), so the page matches the rest of netui
  const C = {
    page: 'flex min-h-full flex-col',
    head: 'flex min-h-14 flex-wrap items-center gap-3 px-4 pt-6 pb-4 md:px-8',
    h1: 'text-2xl font-semibold tracking-tight',
    sub: 'mt-0.5 text-[13px] text-muted',
    body: 'flex-1 px-4 pb-8 md:px-8',
    card: 'rounded-lg border border-line bg-surface shadow-card',
    cardHead: 'flex min-h-14 items-center justify-between gap-2 border-b border-line px-5 py-2.5',
    cardTitle: 'flex items-center gap-2.5 text-[15px] font-semibold tracking-[-0.01em] text-fg',
    btn: 'inline-flex h-9 items-center justify-center gap-1.5 rounded-lg border px-3.5 text-[13px] font-medium whitespace-nowrap transition-colors disabled:cursor-not-allowed disabled:opacity-50',
    primary: 'bg-accent text-white hover:bg-accent-hover border-transparent shadow-sm shadow-accent/30',
    secondary: 'bg-surface text-fg border-line hover:border-line-strong hover:bg-hover',
    danger: 'bg-surface text-bad border-line hover:border-bad hover:bg-bad-soft',
    chip: 'rounded-full border border-line bg-subtle px-1.5 text-[11px] text-muted',
    list: 'divide-y divide-line',
    muted: 'text-muted',
    spin: 'inline-block size-4 animate-spin rounded-full border-2 border-line border-t-accent',
  };
  const btn = (kind, attrs, text) => `<button type="button" class="${C.btn} ${C[kind]}" ${attrs}>${text}</button>`;
  const card = (title, actions, inner) => `<section class="${C.card}">
      <header class="${C.cardHead}"><h2 class="${C.cardTitle}">${title}</h2>${actions ? `<div class="flex items-center gap-2">${actions}</div>` : ''}</header>
      <div class="px-5 py-4">${inner}</div></section>`;
  const toggle = (k, label, hint) => `<label class="flex cursor-pointer items-start gap-3 py-2">
      <span class="relative mt-0.5 inline-flex shrink-0 items-center">
        <input type="checkbox" role="switch" class="peer sr-only" data-opt="${k}">
        <span class="h-5 w-9 rounded-full bg-line-strong transition-colors peer-checked:bg-accent"></span>
        <span class="absolute left-0.5 size-4 rounded-full bg-white shadow transition-transform peer-checked:translate-x-4"></span>
      </span>
      <span><span class="block">${label}</span><span class="block text-xs ${C.muted}">${hint}</span></span></label>`;

  // ---------- ubus through netui's sign-in ----------
  class Denied extends Error {}
  let rpcId = 1;
  async function call(method, params = {}) {
    let sid = '';
    try { sid = JSON.parse(sessionStorage.getItem('netui.session') || '{}').id || ''; } catch {}
    if (!sid) throw new Denied('Signed out');
    const r = await fetch('/ubus', {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ jsonrpc: '2.0', id: rpcId++, method: 'call', params: [sid, 'tesla.travel', method, params] }),
    });
    const j = await r.json();
    if (j.error) throw j.error.code === -32002 ? new Denied('This account cannot use Travel') : new Error(j.error.message);
    const [code, data] = j.result || [];
    if (code === 6) throw new Denied('This account cannot use Travel');
    if (code) throw new Error(`Travel service error ${code}`);
    return data || {};
  }

  // ---------- small toast, netui style ----------
  let toastEl, toastT;
  function toast(msg) {
    if (!toastEl) {
      toastEl = document.createElement('div');
      toastEl.setAttribute('role', 'status');
      toastEl.className = `${C.card} fixed bottom-5 left-1/2 z-50 px-4 py-2.5 text-[13px]`;
      toastEl.style.cssText = 'transform:translateX(-50%);box-shadow:0 8px 24px #0003';
      document.body.append(toastEl);
    }
    toastEl.textContent = msg; toastEl.hidden = false;
    clearTimeout(toastT); toastT = setTimeout(() => { toastEl.hidden = true; }, 3500);
  }

  // ---------- the Travel page ----------
  const isPhone = s => /iphone|android|pixel|galaxy|hotspot/i.test(s);
  const bars = dbm => (dbm >= -55 ? '▂▄▆█' : dbm >= -65 ? '▂▄▆' : dbm >= -75 ? '▂▄' : '▂');
  const band = r => (r === 'radio0' ? '2.4' : '5');

  function mountTravel(host) {
    const root = document.createElement('div');
    root.id = 'tesla-travel';
    root.className = C.page;
    root.innerHTML = `
      <header class="${C.head}"><div class="min-w-0 flex-1">
        <h1 class="${C.h1}">Travel</h1>
        <p class="${C.sub}">Where the router gets its internet on the road: your phone, or hotel and café Wi-Fi to spare the phone's data.</p>
      </div></header>
      <div class="${C.body}"><div class="grid max-w-3xl gap-4">
        ${card('Internet now', btn('secondary', 'data-do="reconnect"', 'Reconnect') + btn('primary', 'data-do="check"', 'Check internet'), `
          <div class="text-xs ${C.muted}">Internet comes from</div>
          <div class="mt-0.5 truncate text-2xl font-semibold tracking-tight" data-now><span class="${C.spin}"></span></div>
          <div class="truncate text-xs ${C.muted} font-mono" data-nowsub></div>
          <div class="mt-3 text-[13px]" data-checkout hidden></div>`)}
        ${card('Saved networks', '', `
          <p class="text-[13px] ${C.muted}">The top one is tried first. <b>Use now</b> also moves it to the top.</p>
          <ul class="${C.list} mt-2" data-saved></ul>`)}
        ${card('Join a nearby network', btn('primary', 'data-do="scan"', 'Scan'), `
          <ul class="${C.list}" data-scan><li class="py-2 text-[13px] ${C.muted}">Scan to see the networks around you.</li></ul>`)}
        ${card('Hotel lets only one device in?', '', `
          <p class="text-[13px] ${C.muted}">If a laptop or phone is already signed in to the hotel Wi-Fi, the router can borrow its address (MAC) so the hotel lets the router in too. Turn that device's Wi-Fi off first, or connect it to the router instead.</p>
          <div class="mt-3 grid gap-3 sm:grid-cols-2">
            <label class="grid gap-1 text-[13px]"><span class="${C.muted}">Network</span><select class="input" data-macnet></select></label>
            <label class="grid gap-1 text-[13px]"><span class="${C.muted}">Borrow from</span><select class="input" data-macdev></select></label>
            <label class="grid gap-1 text-[13px]" style="grid-column:1/-1"><span class="${C.muted}">MAC address</span><input class="input font-mono" data-mac placeholder="aa:bb:cc:dd:ee:ff" spellcheck="false" autocomplete="off"></label>
          </div>
          <div class="mt-3 flex flex-wrap gap-2">${btn('primary', 'data-do="setmac"', 'Borrow and connect')}${btn('secondary', 'data-do="resetmac"', "Use the router's own")}</div>`)}
        ${card('Options', '', `<div class="${C.list}">
          ${toggle('proactive', 'Leave the phone when saved Wi-Fi is in range', 'Switches to a saved hotel or home network automatically, to save phone data.')}
          ${toggle('randomize', 'Random MAC on new networks', 'More private. Turn off if a hotel keeps asking you to sign in again.')}
          ${toggle('flux_default', 'Open Flux at the router address', 'Instead of netui. LuCI stays at /cgi-bin/luci.')}
        </div>`)}
      </div></div>`;
    host.after(root);

    const $ = s => root.querySelector(s);
    let lastScan = [];
    const working = (b, text) => { const t = b.innerHTML; b.disabled = true; b.innerHTML = `<span class="${C.spin}"></span>${esc(text)}`; return () => { b.disabled = false; b.innerHTML = t; }; };

    const fail = e => {
      if (e instanceof Denied) {
        $('[data-now]').textContent = e.message === 'Signed out' ? 'Signed out' : 'Not allowed';
        $('[data-nowsub]').textContent = e.message === 'Signed out' ? 'Sign in to netui again.' : 'Sign in as the netui user, or run router-fix.sh to give it Travel access.';
      } else {
        $('[data-now]').textContent = 'Travel service unavailable';
        $('[data-nowsub]').textContent = e?.message || String(e);
      }
    };

    function render(s) {
      const active = s.uplinks.find(u => u.active), st = s.state || '';
      $('[data-now]').textContent = active ? active.ssid : (/connected/.test(st) && !/not/.test(st) ? (s.station || '').split('/')[1] || 'Connected' : 'Nothing connected');
      $('[data-nowsub]').textContent = [st, s.wan_ip && `IP ${s.wan_ip}`, s.signal && `${s.signal} dBm`, active?.macaddr && `MAC ${active.macaddr}`].filter(Boolean).join(' · ');

      const nets = [];   // one row per name: a network can be saved on both bands
      for (const u of s.uplinks) {
        let n = nets.find(x => x.ssid === u.ssid);
        if (!n) nets.push(n = { ssid: u.ssid, bands: [], active: false, mac: '', enc: u.encryption });
        n.bands.push(band(u.radio)); n.active ||= u.active; n.mac ||= u.macaddr;
      }
      $('[data-saved]').innerHTML = nets.length ? nets.map((n, i) => `
        <li class="flex flex-wrap items-center gap-3 py-2.5">
          <div class="min-w-0 flex-1">
            <div class="flex flex-wrap items-center gap-1.5"><span class="${C.muted} tabular-nums">${i + 1}.</span><b class="truncate">${esc(n.ssid)}</b>
              ${n.active ? '<span class="rounded-full bg-accent px-1.5 text-[11px] font-medium text-white">Connected</span>' : ''}</div>
            <div class="mt-1 flex flex-wrap gap-1"><span class="${C.chip}">${isPhone(n.ssid) ? 'Phone' : 'Wi-Fi'}</span><span class="${C.chip}">${n.bands.join(' + ')} GHz</span>
              ${n.enc === 'none' ? `<span class="${C.chip}">Open</span>` : ''}${n.mac ? `<span class="${C.chip} font-mono">MAC ${esc(n.mac)}</span>` : ''}</div>
          </div>
          <div class="flex gap-2">${btn(i ? 'primary' : 'secondary', `data-act="prefer" data-ssid="${esc(n.ssid)}"`, 'Use now')}${btn('danger', `data-act="forget" data-ssid="${esc(n.ssid)}"`, 'Forget')}</div>
        </li>`).join('') : `<li class="py-2 text-[13px] ${C.muted}">None saved yet. Scan below to add one.</li>`;

      const net = $('[data-macnet]'), pn = net.value;
      net.innerHTML = nets.map(n => `<option value="${esc(n.ssid)}">${esc(n.ssid)}</option>`).join('');
      if (nets.some(n => n.ssid === pn)) net.value = pn;
      const dev = $('[data-macdev]'), pd = dev.value;
      dev.innerHTML = '<option value="">A device on the router\'s Wi-Fi…</option>' +
        (s.clients || []).map(c => `<option value="${esc(c.mac)}">${esc(c.name && c.name !== '*' ? c.name : c.ip)} (${esc(c.mac)})</option>`).join('');
      dev.value = pd;
      root.querySelectorAll('[data-opt]').forEach(cb => { cb.checked = !!s[cb.dataset.opt]; });
    }

    const refresh = () => call('status').then(render, fail);
    async function act(method, params, b, label) {
      const done = b ? working(b, label) : () => {};
      try {
        const r = await call(method, params);
        toast(r?.msg || 'Done');
        if (r && r.ok === false) return false;
        setTimeout(refresh, 1500); setTimeout(refresh, 12000);
        return true;
      } catch (e) { toast(`Failed: ${e?.message || e}`); return false; }
      finally { done(); refresh(); }
    }

    root.addEventListener('click', async e => {
      const b = e.target.closest('button');
      const pick = e.target.closest('[data-pick]');
      if (pick && !b) {
        const f = pick.parentElement.querySelector('[data-joinform]');
        f.hidden = !f.hidden;
        if (!f.hidden) f.querySelector('input')?.focus();
        return;
      }
      if (!b) return;
      if (b.dataset.act) {
        const ssid = b.dataset.ssid;
        if (b.dataset.act === 'forget' && !confirm(`Forget "${ssid}"? Its password is removed from the router.`)) return;
        return act(b.dataset.act, { ssid }, b, b.dataset.act === 'prefer' ? 'Switching…' : 'Forgetting…');
      }
      switch (b.dataset.do) {
        case 'reconnect': return act('reconnect', {}, b, 'Reconnecting…');
        case 'check': {
          const done = working(b, 'Checking…'), out = $('[data-checkout]');
          try {
            const r = await call('check');
            out.innerHTML = r.result === 'online'
              ? '<b class="text-ok">Online.</b> Everything on the router\'s Wi-Fi has internet.'
              : r.result === 'portal'
                ? `<b>This network wants you to sign in or accept its terms.</b> Do it once from any device on the router's Wi-Fi and everything is online.
                   <div class="mt-2"><a class="${C.btn} ${C.primary}" href="${esc(r.url)}" target="_blank" rel="noopener">Open the sign-in page</a></div>`
                : '<b class="text-bad">No internet.</b> Try Reconnect, or pick another network.';
          } catch (err) { out.textContent = `Check failed: ${err?.message || err}`; }
          out.hidden = false; done(); return;
        }
        case 'scan': {
          const done = working(b, 'Scanning…'), out = $('[data-scan]');
          try {
            const r = await call('scan'), by = new Map();
            for (const n of r.networks || []) {   // same name on both bands: keep the stronger signal
              const x = by.get(n.ssid) || { ssid: n.ssid, signal: -200, radios: new Set(), enc: n.enc };
              x.radios.add(n.radio); if (n.signal > x.signal) { x.signal = n.signal; x.enc = n.enc; }
              by.set(n.ssid, x);
            }
            lastScan = [...by.values()].sort((a, z) => z.signal - a.signal);
            out.innerHTML = lastScan.length ? lastScan.map((n, i) => `
              <li class="py-2.5" data-i="${i}">
                <div class="flex cursor-pointer items-center justify-between gap-3" data-pick>
                  <div class="flex min-w-0 flex-wrap items-center gap-1.5"><b class="truncate">${esc(n.ssid)}</b>
                    <span class="${C.chip}">${/none/i.test(n.enc) ? 'Open' : 'Password'}</span><span class="${C.chip}">${[...n.radios].map(band).join(' + ')} GHz</span></div>
                  <span class="font-mono ${C.muted}" title="${n.signal} dBm">${bars(n.signal)}</span>
                </div>
                <div class="mt-2 flex flex-wrap gap-2" data-joinform hidden>
                  ${/none/i.test(n.enc) ? '' : '<input type="password" class="input min-w-56" data-key placeholder="Wi-Fi password" autocomplete="off">'}
                  ${btn('primary', 'data-join="now"', 'Join now')}${btn('secondary', 'data-join="later"', 'Save for later')}
                </div>
              </li>`).join('') : `<li class="py-2 text-[13px] ${C.muted}">Nothing found. Try again in a moment.</li>`;
          } catch (err) { out.innerHTML = `<li class="py-2 text-[13px] text-bad">Scan failed: ${esc(err?.message || err)}</li>`; }
          done(); return;
        }
        case 'setmac': {
          const mac = $('[data-mac]').value.trim();
          if (!mac) return toast('Pick a device or type a MAC address');
          return act('setmac', { ssid: $('[data-macnet]').value, mac }, b, 'Connecting…');
        }
        case 'resetmac': return act('setmac', { ssid: $('[data-macnet]').value, mac: '' }, b, 'Restoring…');
      }
      if (b.dataset.join) {
        const row = b.closest('[data-i]'), n = lastScan[+row.dataset.i];
        const ok = await act('join', { ssid: n.ssid, key: row.querySelector('[data-key]')?.value || '', enc: n.enc, radios: [...n.radios].join(' '), now: b.dataset.join === 'now' }, b, 'Saving…');
        if (ok) row.querySelector('[data-joinform]').hidden = true;
      }
    });
    $('[data-macdev]').addEventListener('change', e => { $('[data-mac]').value = e.target.value; });
    root.querySelectorAll('[data-opt]').forEach(cb => cb.addEventListener('change', () => act('options', { [cb.dataset.opt]: cb.checked ? '1' : '0' })));

    refresh();
    const timer = setInterval(() => { if (!root.isConnected) clearInterval(timer); else if (!document.hidden) refresh(); }, 15000);
    return root;
  }

  // ---------- fitting into netui ----------
  const PLANE = '<path d="M17.8 19.2 16 11l3.5-3.5C21 6 21.5 4 21 3c-1-.5-3 0-4.5 1.5L13 8 4.8 6.2c-.5-.1-.9.1-1.1.5l-.3.5c-.2.5-.1 1 .3 1.3L9 12l-2 3H4l-1 1 3 2 2 3 1-1v-3l3-2 3.5 5.3c.3.4.8.5 1.3.3l.5-.2c.4-.3.6-.7.5-1.2z"/>';

  // Copy the Internet entry (same look and spacing), point it at Travel, and set its active state like netui does
  function addMenuItem(link) {
    const li = link.closest('li');
    const holder = li || link;
    if (holder.nextElementSibling?.dataset.tesla === 'travel') return holder.nextElementSibling;
    const copy = holder.cloneNode(true);
    copy.dataset.tesla = 'travel';
    const a = copy.matches('a') ? copy : copy.querySelector('a');
    a.setAttribute('href', `#${ROUTE}`);
    a.removeAttribute('aria-current');
    const svg = a.querySelector('svg');
    if (svg) svg.innerHTML = PLANE;
    const label = [...a.childNodes].reverse().find(n => n.nodeType === 3 && n.textContent.trim());
    if (label) label.textContent = 'Travel'; else a.textContent = 'Travel';
    holder.after(copy);
    return copy;
  }

  function setActive(item, sibling, on) {
    const a = item.matches('a') ? item : item.querySelector('a');
    const ref = sibling.matches('a') ? sibling : sibling.querySelector('a');
    if (!a.dataset.off) a.dataset.off = ref.getAttribute('aria-current') ? '' : ref.className;
    // netui marks the current entry with these classes (desktop list and mobile tabs)
    const offCls = a.dataset.off || a.className.replace(/\bbg-accent-soft\b|\bfont-medium\b|\btext-accent\b/g, '').trim();
    const onCls = /h-7/.test(offCls)
      ? offCls.replace(/\btext-muted\b/, 'bg-accent-soft text-accent')
      : offCls.replace(/\btext-fg\b/, 'bg-accent-soft font-medium text-accent').replace(/hover:\S+/g, '');
    a.className = on ? onCls : offCls;
    if (on) a.setAttribute('aria-current', 'page'); else a.removeAttribute('aria-current');
  }

  function tesflixLink() {
    const old = document.getElementById('tesla-home');
    if (old) { old.classList.toggle('above', !!document.querySelector('nav[aria-label="Main"]')); return; }
    const a = document.createElement('a');
    a.id = 'tesla-home';
    a.href = HOME;
    a.textContent = 'Tesflix';
    a.title = 'Car home page';
    const css = document.createElement('style');   // above netui's bottom bar on phones
    css.textContent = `#tesla-home{position:fixed;right:14px;bottom:14px;z-index:40;background:#e50914;color:#fff;padding:7px 13px;border-radius:999px;text-decoration:none;font:600 13px system-ui,sans-serif;box-shadow:0 2px 8px #0005}
      @media (max-width:767px){#tesla-home.above{bottom:72px}}`;
    document.head.append(css);
    document.body.append(a);
  }

  let page = null, queued = false;
  function sync() {
    queued = false;
    tesflixLink();
    const travel = onTravel();
    // Settings menu: desktop side list and mobile tab strip both link to /settings/internet
    for (const link of document.querySelectorAll('a[href$="/settings/internet"]')) {
      if (link.closest('[data-tesla]')) continue;
      if (!link.closest('nav[aria-label="Settings"]') && !/\bh-7 rounded-md px-2\.5\b/.test(link.className)) continue;
      const holder = link.closest('li') || link;
      setActive(addMenuItem(link), holder, travel);
    }
    // Page: netui answers unknown settings pages with "Page not found."; show Travel there instead
    if (travel) {
      const nf = [...document.querySelectorAll('#app p')].find(p => p.textContent.trim() === 'Page not found.');
      if (nf) {
        nf.hidden = true;
        if (!page || !page.isConnected || page.previousElementSibling !== nf) { page?.remove(); page = mountTravel(nf); }
      }
    } else if (page) { page.remove(); page = null; }
  }
  const schedule = () => { if (!queued) { queued = true; setTimeout(sync, 0); } };   // not rAF: it doesn't run in background tabs
  new MutationObserver(schedule).observe(document.getElementById('app') || document.body, { childList: true, subtree: true });
  addEventListener('hashchange', schedule);
  schedule();
})();
