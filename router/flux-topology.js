// Flux plugin: Topologifi's network map inside Flux. Installed by router-fix.sh into
// /www/flux/plugins/topology/. It asks the topologifi rpcd plugin for the map (an SVG) through
// Flux's own ubus session, so no second login; refreshes every 5 s while the page is open.
// Dragging, folding and renaming stay in LuCI (Status -> Topology), linked from the page.
export default {
  id: 'topology',
  title: 'Topology',
  group: 'Tools',
  order: 5,
  commands: [{ label: 'Show the network map', run: () => { location.hash = 'topology'; } }],

  mount(container, api) {
    if (!document.getElementById('tp-css')) {
      const l = document.createElement('link');
      l.id = 'tp-css'; l.rel = 'stylesheet'; l.href = '/luci-static/resources/topologifi/topologifi.css';
      document.head.appendChild(l);
    }
    container.innerHTML = `
      <div class="page-head"><div>
        <div class="breadcrumb">Plugins · Tools</div>
        <h1>Topology</h1>
        <p>Every device on the router, live. Drawn by Topologifi.</p>
      </div></div>
      <div class="panel"><div class="panel-b">
        <div class="form-row">
          <div class="ctl" style="gap:8px;flex-wrap:wrap">
            <label><input type="checkbox" class="tp-traffic" checked> Internet traffic</label>
            <label><input type="checkbox" class="tp-down"> Top to bottom</label>
            <button class="btn tp-zoom-out" type="button">−</button>
            <button class="btn tp-zoom-in" type="button">+</button>
            <a class="btn" href="/cgi-bin/luci/admin/status/topologifi" target="_blank" rel="noopener">Open full map in LuCI</a>
            <span class="tp-status mono" style="opacity:.7"></span>
          </div>
        </div>
        <div class="tp-box" style="overflow:auto;max-height:78vh;border:1px solid var(--line);border-radius:10px;background:var(--panel-2)">
          <div class="tp-map" style="transform-origin:0 0"></div>
        </div>
      </div></div>`;

    const $ = s => container.querySelector(s);
    const map = $('.tp-map'), status = $('.tp-status');
    let zoom = 1, timer = null, busy = false, alive = true;

    const draw = async () => {
      if (busy || !alive) return;
      busy = true;
      const show = ['new', 'signal', 'vpn'];
      if ($('.tp-traffic').checked) show.push('traffic');
      if ($('.tp-down').checked) show.push('down');
      try {
        const r = await api.ubus.call('topologifi', 'render', { fold: '', show: show.sort().join(',') });
        if (r && r.svg) {
          map.innerHTML = r.svg;
          status.textContent = `${r.online ?? '?'} online · updated ${new Date().toLocaleTimeString()}`;
        } else status.textContent = 'No map returned';
      } catch (e) {
        status.textContent = 'Map unavailable: ' + (e && e.message ? e.message : e);
      } finally { busy = false; }
    };
    const setZoom = z => { zoom = Math.min(3, Math.max(0.4, z)); map.style.transform = `scale(${zoom})`; };

    $('.tp-zoom-in').addEventListener('click', () => setZoom(zoom + 0.2));
    $('.tp-zoom-out').addEventListener('click', () => setZoom(zoom - 0.2));
    $('.tp-traffic').addEventListener('change', draw);
    $('.tp-down').addEventListener('change', draw);

    draw();
    timer = setInterval(() => { if (!document.hidden && container.isConnected) draw(); else if (!container.isConnected) { alive = false; clearInterval(timer); } }, 5000);
    return () => { alive = false; clearInterval(timer); };
  },
};
