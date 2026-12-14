// Two buttons on netui's pages: the car home page (nginx on :8080) and Flux's Travel page.
// Installed as /www/netui/tesla-bar.js; router-fix.sh adds the <script> tag to netui's index.html.
(() => {
  const home = `${location.protocol}//${location.hostname}:8080/home.html`;
  const bar = document.createElement('div');
  bar.setAttribute('style', 'position:fixed;right:14px;bottom:14px;z-index:9999;display:flex;gap:8px;font:600 14px system-ui,sans-serif');
  for (const [label, href, bg] of [['Tesflix', home, '#e50914'], ['Travel', '/flux/#travel', '#333']]) {
    const a = document.createElement('a');
    a.textContent = label;
    a.href = href;
    a.setAttribute('style', `background:${bg};color:#fff;padding:9px 14px;border-radius:999px;text-decoration:none;box-shadow:0 2px 8px #0006`);
    bar.append(a);
  }
  document.body.append(bar);
})();
