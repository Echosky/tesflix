// Flux plugin: the car's home page (webapp/home.html, served by nginx on :8080) inside Flux.
// Installed by deploy-router.sh into /www/flux/plugins/home/ and registered by router-fix.sh.
export default {
  id: 'tesla-home',
  title: 'Tesla Home',
  group: 'Tools',
  order: 4,
  commands: [{ label: 'Open the Tesla home page', run: () => { location.hash = 'tesla-home'; } }],

  mount(container) {
    const url = `${location.protocol}//${location.hostname}:8080/home.html`;
    container.innerHTML = `
      <div class="page-head"><div>
        <div class="breadcrumb">Plugins · Tools</div>
        <h1>Tesla Home</h1>
        <p>The car's home page: Tesflix, Plex, news and the other apps.</p>
      </div></div>
      <div class="panel"><div class="panel-b">
        <div class="form-row"><div class="ctl" style="gap:8px">
          <a class="btn primary" href="${url}" target="_blank" rel="noopener">Open full screen</a>
          <button class="btn th-reload" type="button">Reload</button>
        </div></div>
        <iframe class="th-frame" src="${url}" title="Tesla Home"
          style="width:100%;height:76vh;border:1px solid var(--line);border-radius:10px;background:#000"></iframe>
      </div></div>`;
    const frame = container.querySelector('.th-frame');
    container.querySelector('.th-reload').addEventListener('click', () => { frame.src = url; });
  },
};
