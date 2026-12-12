// Flux plugin: one-tap travel controls for the car router. Talks to the "tesla.travel" rpcd
// plugin (router/tesla-travel.sh), which drives travelmate. Installed by deploy-router.sh.
export default {
  id: 'travel',
  title: 'Travel',
  group: 'Tools',
  order: 1,
  commands: [
    { label: 'Join hotel or café Wi-Fi', run: () => { location.hash = 'travel'; } },
    { label: 'Check for a hotel login page', run: () => { location.hash = 'travel'; } },
  ],

  mount(container, api) {
    const call = (m, p = {}) => api.ubus.call('tesla.travel', m, p);
    const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
    const isPhone = s => /iphone|android|pixel|galaxy|hotspot/i.test(s);
    const bars = dbm => (dbm >= -55 ? '▂▄▆█' : dbm >= -65 ? '▂▄▆' : dbm >= -75 ? '▂▄' : '▂');
    const pill = 'display:inline-block;padding:1px 8px;border-radius:99px;font-size:11.5px;border:1px solid var(--line);margin-left:6px';
    let state = null, alive = true;

    container.innerHTML = `
      <div class="page-head"><div>
        <div class="breadcrumb">Plugins · Tools</div>
        <h1>Travel</h1>
        <p>Pick where the car gets its internet: your phone, or hotel / café Wi-Fi so the phone's data is spared. Everything on the car's Wi-Fi shares it.</p>
      </div></div>

      <div class="panel" style="max-width:860px"><div class="panel-b">
        <div style="display:flex;justify-content:space-between;align-items:center;gap:12px;flex-wrap:wrap">
          <div><div style="font-size:12px;opacity:.7">Internet comes from</div><div class="tv-now" style="font-size:20px;font-weight:600">…</div><div class="tv-sub mono" style="font-size:12px;opacity:.7"></div></div>
          <div style="display:flex;gap:8px;flex-wrap:wrap">
            <button class="btn primary tv-check" type="button">Check internet</button>
            <button class="btn tv-reconnect" type="button">Reconnect</button>
          </div>
        </div>
        <div class="tv-checkout" style="margin-top:10px"></div>
      </div></div>

      <div class="panel" style="max-width:860px"><div class="panel-b">
        <h3 style="margin:0 0 4px">Saved connections</h3>
        <p style="margin:0 0 10px;opacity:.7;font-size:13px">Top of the list is tried first. <b>Use now</b> also moves it to the top.</p>
        <div class="tv-saved"></div>
      </div></div>

      <div class="panel" style="max-width:860px"><div class="panel-b">
        <div style="display:flex;justify-content:space-between;align-items:center">
          <h3 style="margin:0">Join a nearby network</h3>
          <button class="btn primary tv-scan" type="button">Scan</button>
        </div>
        <div class="tv-scanout" style="margin-top:10px"></div>
      </div></div>

      <div class="panel" style="max-width:860px"><div class="panel-b">
        <h3 style="margin:0 0 4px">Hotel only lets one device in?</h3>
        <p style="margin:0 0 10px;opacity:.7;font-size:13px">If you already logged in a laptop or phone on the hotel Wi-Fi, the router can borrow its address (clone its MAC) so the hotel lets the router in too. Turn that device's Wi-Fi off first, or connect it to the car's Wi-Fi instead.</p>
        <div class="form-row"><div class="lbl">Network</div><div class="ctl"><select class="tv-mac-net"></select></div></div>
        <div class="form-row"><div class="lbl">Borrow from</div><div class="ctl" style="gap:8px;flex-wrap:wrap">
          <select class="tv-mac-dev"></select>
          <input type="text" class="tv-mac mono" placeholder="or type aa:bb:cc:dd:ee:ff" style="min-width:200px">
        </div></div>
        <div style="display:flex;gap:8px"><button class="btn primary tv-mac-set" type="button">Clone and connect</button><button class="btn tv-mac-reset" type="button">Use router's own</button></div>
      </div></div>

      <div class="panel" style="max-width:860px"><div class="panel-b">
        <h3 style="margin:0 0 8px">Options</h3>
        <label style="display:block;margin:6px 0"><input type="checkbox" class="tv-opt" data-k="proactive"> Switch away from the phone automatically when a saved Wi-Fi is in range (saves phone data)</label>
        <label style="display:block;margin:6px 0"><input type="checkbox" class="tv-opt" data-k="randomize"> Use a random MAC address on new networks (privacy; turn off if a hotel keeps asking you to log in again)</label>
        <label style="display:block;margin:6px 0"><input type="checkbox" class="tv-opt" data-k="flux_default"> Open Flux at the router's own address (LuCI stays at /cgi-bin/luci)</label>
      </div></div>`;

    const $ = s => container.querySelector(s);
    const busy = (btn, on, text) => { btn.disabled = on; if (text) btn.textContent = text; };

    const render = s => {
      state = s;
      const active = s.uplinks.find(u => u.active);
      const st = s.state || '';
      $('.tv-now').textContent = active ? active.ssid : (/connected/.test(st) && !/not/.test(st) ? s.station.split('/')[1] : 'Nothing connected');
      $('.tv-sub').textContent = [st, s.wan_ip && `IP ${s.wan_ip}`, s.signal && `${s.signal} dBm`, active && active.macaddr && `MAC ${active.macaddr}`].filter(Boolean).join(' · ');

      // one row per network name (a network can be saved on both 2.4 and 5 GHz)
      const nets = [];
      for (const u of s.uplinks) {
        let n = nets.find(x => x.ssid === u.ssid);
        if (!n) nets.push(n = { ssid: u.ssid, radios: [], active: false, mac: '', enc: u.encryption });
        n.radios.push(u.radio === 'radio0' ? '2.4' : '5'); n.active ||= u.active; n.mac ||= u.macaddr;
      }
      $('.tv-saved').innerHTML = nets.length ? nets.map((n, i) => `
        <div style="display:flex;align-items:center;justify-content:space-between;gap:8px;padding:8px 0;border-top:${i ? '1px solid var(--line)' : '0'}">
          <div><b>${i + 1}. ${esc(n.ssid)}</b>
            <span style="${pill}">${isPhone(n.ssid) ? 'phone' : 'Wi-Fi'}</span>
            <span style="${pill}">${n.radios.join(' + ')} GHz</span>
            ${n.enc === 'none' ? `<span style="${pill}">open</span>` : ''}
            ${n.mac ? `<span style="${pill}">MAC ${esc(n.mac)}</span>` : ''}
            ${n.active ? `<span style="${pill};background:var(--ok,#2a7);color:#fff;border-color:transparent">connected</span>` : ''}</div>
          <div style="display:flex;gap:6px">
            <button class="btn ${i ? 'primary' : ''}" data-act="prefer" data-ssid="${esc(n.ssid)}" type="button">Use now</button>
            <button class="btn" data-act="forget" data-ssid="${esc(n.ssid)}" type="button">Forget</button>
          </div>
        </div>`).join('') : '<p style="opacity:.7">None saved yet. Scan below to add one.</p>';

      const netSel = $('.tv-mac-net'), prev = netSel.value;
      netSel.innerHTML = nets.map(n => `<option value="${esc(n.ssid)}">${esc(n.ssid)}</option>`).join('');
      if (prev && nets.some(n => n.ssid === prev)) netSel.value = prev;
      const devSel = $('.tv-mac-dev'), prevDev = devSel.value;
      devSel.innerHTML = '<option value="">Pick a device on the car Wi-Fi…</option>' +
        s.clients.map(c => `<option value="${esc(c.mac)}">${esc(c.name && c.name !== '*' ? c.name : c.ip)} — ${esc(c.mac)}</option>`).join('');
      devSel.value = prevDev;

      container.querySelectorAll('.tv-opt').forEach(cb => { cb.checked = !!s[cb.dataset.k]; });
    };

    const refresh = async () => {
      try { render(await call('status')); }
      catch (e) { $('.tv-now').textContent = 'Travel service unavailable'; $('.tv-sub').textContent = e?.message || String(e); }
    };
    const act = async (method, params, btn, label) => {
      if (btn) busy(btn, true, label);
      try {
        const r = await call(method, params);
        api.toast(r?.msg || 'Done');
        if (r && r.ok === false) return false;
        setTimeout(refresh, 1500); setTimeout(refresh, 12000);
        return true;
      } catch (e) { api.toast('Failed: ' + (e?.message || e)); return false; }
      finally { if (btn) { busy(btn, false); refresh(); } }
    };

    // Saved list buttons
    $('.tv-saved').addEventListener('click', e => {
      const b = e.target.closest('button[data-act]'); if (!b) return;
      const ssid = b.dataset.ssid;
      if (b.dataset.act === 'forget' && !confirm(`Forget "${ssid}"? Its password will be removed from the router.`)) return;
      act(b.dataset.act, { ssid }, b, b.dataset.act === 'prefer' ? 'Switching…' : 'Forgetting…');
    });

    // Check internet / captive portal
    $('.tv-check').addEventListener('click', async () => {
      const b = $('.tv-check'), out = $('.tv-checkout');
      busy(b, true, 'Checking…');
      try {
        const r = await call('check');
        out.innerHTML = r.result === 'online'
          ? '<b style="color:var(--ok,#2a7)">✓ Online.</b> Everything on the car's Wi-Fi has internet.'
          : r.result === 'portal'
            ? `<b>This network wants you to log in or accept terms.</b> Do it once from any device on the car's Wi-Fi and the whole car is online.
               <div style="margin-top:8px"><a class="btn primary" href="${esc(r.url)}" target="_blank" rel="noopener">Open the login page</a></div>`
            : '<b>No internet.</b> Try Reconnect, or pick another network.';
      } catch (e) { out.textContent = 'Check failed: ' + (e?.message || e); }
      finally { busy(b, false, 'Check internet'); }
    });
    $('.tv-reconnect').addEventListener('click', e => act('reconnect', {}, e.currentTarget, 'Reconnecting…'));

    // Scan and join
    $('.tv-scan').addEventListener('click', async () => {
      const b = $('.tv-scan'), out = $('.tv-scanout');
      busy(b, true, 'Scanning…');
      try {
        const r = await call('scan');
        const by = new Map();   // merge the same name across bands, keep strongest signal
        for (const n of r.networks || []) {
          const x = by.get(n.ssid) || { ssid: n.ssid, signal: -200, radios: new Set(), enc: n.enc };
          x.radios.add(n.radio); if (n.signal > x.signal) { x.signal = n.signal; x.enc = n.enc; }
          by.set(n.ssid, x);
        }
        const list = [...by.values()].sort((a, b) => b.signal - a.signal);
        out.innerHTML = list.length ? list.map((n, i) => `
          <div class="tv-net" data-i="${i}" style="padding:8px 0;border-top:${i ? '1px solid var(--line)' : '0'}">
            <div style="display:flex;justify-content:space-between;align-items:center;gap:8px;cursor:pointer" class="tv-pick">
              <div><b>${esc(n.ssid)}</b> ${/none/i.test(n.enc) ? `<span style="${pill}">open</span>` : '🔒'}
                <span style="${pill}">${[...n.radios].map(r => r === 'radio0' ? '2.4' : '5').join(' + ')} GHz</span></div>
              <span class="mono" title="${n.signal} dBm">${bars(n.signal)}</span>
            </div>
            <div class="tv-joinform" style="display:none;margin-top:8px;gap:8px;flex-wrap:wrap">
              ${/none/i.test(n.enc) ? '' : '<input type="password" class="tv-key" placeholder="Wi-Fi password" style="min-width:220px">'}
              <button class="btn primary tv-join" type="button">Join now</button>
              <button class="btn tv-save" type="button">Save for later</button>
            </div>
          </div>`).join('') : '<p style="opacity:.7">Nothing found. Try again in a moment.</p>';
        out._list = list;
      } catch (e) { out.textContent = 'Scan failed: ' + (e?.message || e); }
      finally { busy(b, false, 'Scan'); }
    });
    $('.tv-scanout').addEventListener('click', async e => {
      const row = e.target.closest('.tv-net'); if (!row) return;
      const n = $('.tv-scanout')._list[+row.dataset.i];
      if (e.target.closest('.tv-pick')) {
        const f = row.querySelector('.tv-joinform');
        f.style.display = f.style.display === 'none' ? 'flex' : 'none';
        row.querySelector('.tv-key')?.focus();
        return;
      }
      const b = e.target.closest('.tv-join, .tv-save'); if (!b) return;
      const key = row.querySelector('.tv-key')?.value || '';
      const done = await act('join', { ssid: n.ssid, key, enc: n.enc, radios: [...n.radios].join(' '), now: b.classList.contains('tv-join') }, b, 'Saving…');
      if (done) row.querySelector('.tv-joinform').style.display = 'none';
    });

    // MAC clone
    $('.tv-mac-dev').addEventListener('change', e => { $('.tv-mac').value = e.target.value; });
    $('.tv-mac-set').addEventListener('click', e => {
      const mac = $('.tv-mac').value.trim();
      if (!mac) return api.toast('Pick a device or type a MAC address');
      act('setmac', { ssid: $('.tv-mac-net').value, mac }, e.currentTarget, 'Connecting…');
    });
    $('.tv-mac-reset').addEventListener('click', e => act('setmac', { ssid: $('.tv-mac-net').value, mac: '' }, e.currentTarget, 'Restoring…'));

    // Options
    container.querySelectorAll('.tv-opt').forEach(cb => cb.addEventListener('change', () =>
      act('options', { [cb.dataset.k]: cb.checked ? '1' : '0' })));

    refresh();
    const timer = setInterval(() => { if (!container.isConnected) { alive = false; clearInterval(timer); } else if (!document.hidden) refresh(); }, 15000);
    return () => { alive = false; clearInterval(timer); };
  },
};
