// Tesflix touch player: replaces the browser's video controls with a tap-to-show overlay.
//   tap            show / hide the controls (never pauses); they hide again after 4 s of playing
//   centre         back 10 s · play/pause · forward 10 s
//   left edge      drag up/down: brightness       right edge  drag up/down: volume
//   bottom         seek bar, time left, Speed, Episodes, Audio & Subtitles, Next Episode
// Hooks into index.html's playMedia/closePlayer/nextEpisode; resume, auto-next and subtitles keep working.
(() => {
  const P = document.getElementById('player'), V = document.getElementById('videoEl');
  if (!P || !V) return;
  V.controls = false; V.removeAttribute('controls');
  const oldTop = P.querySelector('.player-top'); if (oldTop) oldTop.style.display = 'none';

  const ico = {
    close: '<svg viewBox="0 0 24 24"><path d="M5 5l14 14M19 5L5 19" stroke="currentColor" stroke-width="2.2" fill="none" stroke-linecap="round"/></svg>',
    back: '<svg viewBox="0 0 48 48"><path d="M24 8a16 16 0 1 1-15.5 12" fill="none" stroke="currentColor" stroke-width="3" stroke-linecap="round"/><path d="M24 2v12l-8-6z" fill="currentColor"/><text x="24" y="30" text-anchor="middle" font-size="13" font-weight="700" fill="currentColor" font-family="sans-serif">10</text></svg>',
    fwd: '<svg viewBox="0 0 48 48"><path d="M24 8a16 16 0 1 0 15.5 12" fill="none" stroke="currentColor" stroke-width="3" stroke-linecap="round"/><path d="M24 2v12l8-6z" fill="currentColor"/><text x="24" y="30" text-anchor="middle" font-size="13" font-weight="700" fill="currentColor" font-family="sans-serif">10</text></svg>',
    play: '<svg viewBox="0 0 48 48"><path d="M15 9l26 15-26 15z" fill="currentColor"/></svg>',
    pause: '<svg viewBox="0 0 48 48"><rect x="12" y="9" width="8" height="30" rx="1.5" fill="currentColor"/><rect x="28" y="9" width="8" height="30" rx="1.5" fill="currentColor"/></svg>',
    sun: '<svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="4" fill="none" stroke="currentColor" stroke-width="2"/><path d="M12 2v3M12 19v3M2 12h3M19 12h3M4.9 4.9l2.1 2.1M17 17l2.1 2.1M4.9 19.1L7 17M17 7l2.1-2.1" stroke="currentColor" stroke-width="2" stroke-linecap="round"/></svg>',
    vol: '<svg viewBox="0 0 24 24"><path d="M4 9h4l5-4v14l-5-4H4z" fill="currentColor"/><path d="M16 8.5a5 5 0 0 1 0 7M18.5 6a8.5 8.5 0 0 1 0 12" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"/></svg>',
    speed: '<svg viewBox="0 0 24 24"><path d="M4 18a9 9 0 1 1 16 0" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"/><path d="M12 15l5-6" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"/></svg>',
    eps: '<svg viewBox="0 0 24 24"><rect x="3" y="8" width="14" height="11" rx="1.5" fill="none" stroke="currentColor" stroke-width="2"/><path d="M7 5h13v10" fill="none" stroke="currentColor" stroke-width="2"/></svg>',
    subs: '<svg viewBox="0 0 24 24"><path d="M4 5h16v11H10l-4 3v-3H4z" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round"/><path d="M8 9h8M8 12h5" stroke="currentColor" stroke-width="2" stroke-linecap="round"/></svg>',
    next: '<svg viewBox="0 0 24 24"><path d="M6 5l10 7-10 7z" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round"/><path d="M19 5v14" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"/></svg>',
  };

  document.head.insertAdjacentHTML('beforeend', `<style>
  #player video{transition:filter .15s}
  .tp{position:absolute;inset:0;z-index:20;color:#fff;user-select:none;-webkit-user-select:none;touch-action:none;font-family:inherit}
  .tp-ui{position:absolute;inset:0;opacity:0;pointer-events:none;transition:opacity .25s}
  .tp.show .tp-ui{opacity:1;pointer-events:auto}
  .tp-ui:before{content:"";position:absolute;inset:0;background:linear-gradient(rgba(0,0,0,.75),rgba(0,0,0,.15) 30%,rgba(0,0,0,.15) 65%,rgba(0,0,0,.85));pointer-events:none}
  .tp-top{position:absolute;top:0;left:0;right:0;display:flex;align-items:center;gap:18px;padding:22px 28px}
  .tp-x{width:52px;height:52px;border:none;background:none;color:#fff;cursor:pointer;padding:10px;flex:none}
  .tp-x svg{width:100%;height:100%}
  .tp-t1{font-size:15px;font-weight:600;opacity:.85}.tp-t2{font-size:21px;font-weight:700;margin-top:2px}
  .tp-mid{position:absolute;left:0;right:0;top:50%;transform:translateY(-50%);display:flex;justify-content:center;align-items:center;gap:15vw}
  .tp-btn{width:76px;height:76px;border:none;background:none;color:#fff;cursor:pointer;padding:6px;border-radius:50%;flex:none}
  .tp-btn:active{background:rgba(255,255,255,.15)}
  .tp-btn svg{width:100%;height:100%}
  .tp-pp{width:104px;height:104px}
  .tp-side{position:absolute;top:22%;bottom:30%;width:60px;display:flex;flex-direction:column;align-items:center;gap:12px}
  .tp-side.l{left:30px}.tp-side.r{right:30px}
  .tp-side svg{width:28px;height:28px;flex:none}
  .tp-track{flex:1;width:6px;border-radius:3px;background:rgba(255,255,255,.3);position:relative}
  .tp-track i{position:absolute;left:0;right:0;bottom:0;border-radius:3px;background:#fff}
  .tp-bot{position:absolute;left:0;right:0;bottom:0;padding:0 34px 18px}
  .tp-seekrow{display:flex;align-items:center;gap:18px}
  .tp-seek{flex:1;height:36px;position:relative;cursor:pointer}
  .tp-seek .bg,.tp-seek .buf,.tp-seek .fg{position:absolute;left:0;top:16px;height:5px;border-radius:3px}
  .tp-seek .bg{right:0;background:rgba(255,255,255,.3)}.tp-seek .buf{background:rgba(255,255,255,.45)}.tp-seek .fg{background:var(--accent,#e50914)}
  .tp-seek .knob{position:absolute;top:8px;width:22px;height:22px;margin-left:-11px;border-radius:50%;background:var(--accent,#e50914)}
  .tp-time{font-size:17px;font-variant-numeric:tabular-nums;min-width:64px;text-align:right}
  .tp-acts{display:flex;justify-content:center;gap:4vw;margin-top:8px;flex-wrap:wrap}
  .tp-act{display:flex;align-items:center;gap:10px;background:none;border:none;color:#fff;font-size:18px;font-weight:600;cursor:pointer;padding:10px 12px;border-radius:8px}
  .tp-act:active{background:rgba(255,255,255,.12)}
  .tp-act svg{width:28px;height:28px}
  .tp-act[hidden]{display:none}
  .tp-hud{position:absolute;top:50%;transform:translateY(-50%);background:rgba(0,0,0,.6);border-radius:12px;padding:14px 18px;font-size:20px;font-weight:700;display:none;align-items:center;gap:10px;pointer-events:none}
  .tp-hud svg{width:28px;height:28px}
  .tp-hud.l{left:110px}.tp-hud.r{right:110px}
  .tp-sheet{position:absolute;right:0;top:0;bottom:0;width:min(440px,90vw);background:rgba(18,18,18,.97);z-index:30;transform:translateX(100%);transition:transform .25s;display:flex;flex-direction:column}
  .tp-sheet.open{transform:none}
  .tp-sh-head{display:flex;align-items:center;justify-content:space-between;padding:20px 22px 10px;font-size:20px;font-weight:800}
  .tp-sh-body{flex:1;overflow-y:auto;padding:0 12px 20px}
  .tp-opt{display:flex;align-items:center;gap:12px;width:100%;background:none;border:none;color:#ddd;font-size:18px;padding:16px 14px;border-radius:8px;cursor:pointer;text-align:left}
  .tp-opt.on{color:#fff;font-weight:800}.tp-opt.on:before{content:"✓";color:var(--accent,#e50914)}
  .tp-opt:not(.on):before{content:"";width:12px}
  .tp-opt:active{background:rgba(255,255,255,.08)}
  .tp-grp{color:#888;font-size:13px;font-weight:700;text-transform:uppercase;letter-spacing:.06em;padding:16px 14px 4px}
  .tp-ep{display:flex;gap:14px;align-items:center;width:100%;background:none;border:none;color:#ddd;padding:10px;border-radius:8px;cursor:pointer;text-align:left}
  .tp-ep.cur{background:rgba(255,255,255,.1);color:#fff}
  .tp-ep img{width:128px;height:72px;object-fit:cover;border-radius:4px;background:#333;flex:none}
  .tp-ep b{display:block;font-size:16px}.tp-ep small{color:#999;font-size:13px}
  .tp-seasons{display:flex;gap:8px;padding:0 10px 8px;flex-wrap:wrap}
  .tp-seasons button{background:#2a2a2a;border:none;color:#ccc;border-radius:16px;padding:8px 14px;font-size:15px;cursor:pointer}
  .tp-seasons button.on{background:#fff;color:#000}
  #nextUp{z-index:40}
  </style>`);

  const tp = document.createElement('div');
  tp.className = 'tp';
  tp.innerHTML = `
    <div class="tp-ui">
      <div class="tp-top"><button class="tp-x" data-a="close" aria-label="Закрыть">${ico.close}</button>
        <div><div class="tp-t1"></div><div class="tp-t2"></div></div></div>
      <div class="tp-side l">${ico.sun}<div class="tp-track" data-k="bright"><i></i></div></div>
      <div class="tp-side r">${ico.vol}<div class="tp-track" data-k="vol"><i></i></div></div>
      <div class="tp-mid">
        <button class="tp-btn" data-a="back" aria-label="Назад на 10 секунд">${ico.back}</button>
        <button class="tp-btn tp-pp" data-a="pp" aria-label="Пуск или пауза"></button>
        <button class="tp-btn" data-a="fwd" aria-label="Вперёд на 10 секунд">${ico.fwd}</button>
      </div>
      <div class="tp-bot">
        <div class="tp-seekrow"><div class="tp-seek"><div class="bg"></div><div class="buf"></div><div class="fg"></div><div class="knob"></div></div><div class="tp-time">0:00</div></div>
        <div class="tp-acts">
          <button class="tp-act" data-a="speed">${ico.speed}<span>Скорость (1x)</span></button>
          <button class="tp-act" data-a="eps">${ico.eps}<span>Серии</span></button>
          <button class="tp-act" data-a="subs">${ico.subs}<span>Аудио и субтитры</span></button>
          <button class="tp-act" data-a="next">${ico.next}<span>Следующая серия</span></button>
        </div>
      </div>
    </div>
    <div class="tp-hud l"></div><div class="tp-hud r"></div>
    <div class="tp-sheet"><div class="tp-sh-head"><span></span><button class="tp-x" data-a="sheetx" aria-label="Закрыть">${ico.close}</button></div><div class="tp-sh-body"></div></div>`;
  P.appendChild(tp);
  const $ = s => tp.querySelector(s);

  // ---------- state
  let bright = +localStorage.getItem('tp-bright') || 1, hideT = null, cur = null;
  const clamp = (x, a, b) => Math.max(a, Math.min(b, x));
  const fmt = s => { s = Math.max(0, Math.floor(s)); const h = Math.floor(s / 3600), m = Math.floor(s % 3600 / 60), x = String(s % 60).padStart(2, '0'); return h ? `${h}:${String(m).padStart(2, '0')}:${x}` : `${m}:${x}`; };
  V.volume = clamp(+(localStorage.getItem('tp-vol') ?? 1), 0, 1);
  const applyBright = () => { V.style.filter = bright < 0.999 ? `brightness(${bright})` : ''; $('[data-k=bright] i').style.height = (bright - 0.15) / 0.85 * 100 + '%'; };
  const applyVol = () => { $('[data-k=vol] i').style.height = V.volume * 100 + '%'; };
  applyBright(); applyVol();

  // what's playing: show / season / episode from the library
  function locate(path) {
    for (const show of (window.LIB?.shows || [])) for (const s of show.seasons) for (const e of s.episodes)
      if (e.path === path) return { show, season: s, ep: e };
    const m = (window.LIB?.movies || []).find(x => x.path === path);
    return m ? { movie: m } : null;
  }
  function setTitles(path, title) {
    cur = locate(path);
    if (cur?.ep) { $('.tp-t1').textContent = `${cur.show.title} · Сезон ${cur.season.number}, серия ${cur.ep.episode}`; $('.tp-t2').textContent = `«${cur.ep.title}»`; }
    else { $('.tp-t1').textContent = ''; $('.tp-t2').textContent = cur?.movie?.title || title || ''; }
    $('[data-a=eps]').hidden = !cur?.ep;
    $('[data-a=next]').hidden = !(cur?.ep && window.nextEpisode?.(path));
  }

  // ---------- show / hide
  const shown = () => tp.classList.contains('show');
  function show(keep) {
    tp.classList.add('show'); clearTimeout(hideT);
    if (!keep && !V.paused) hideT = setTimeout(() => { if (!$('.tp-sheet').classList.contains('open')) tp.classList.remove('show'); }, 4000);
  }
  const hide = () => { clearTimeout(hideT); tp.classList.remove('show'); };
  const poke = () => show();   // any interaction restarts the hide timer

  // ---------- play state, seek bar, time
  const syncPP = () => { $('[data-a=pp]').innerHTML = V.paused ? ico.play : ico.pause; };
  function syncTime() {
    const d = V.duration || 0, t = V.currentTime || 0, pct = d ? t / d * 100 : 0;
    $('.tp-seek .fg').style.width = pct + '%'; $('.tp-seek .knob').style.left = pct + '%';
    let b = 0; try { if (V.buffered.length) b = V.buffered.end(V.buffered.length - 1); } catch {}
    $('.tp-seek .buf').style.width = (d ? b / d * 100 : 0) + '%';
    $('.tp-time').textContent = d ? fmt(d - t) : '';
  }
  V.addEventListener('play', () => { syncPP(); if (shown()) show(); });
  V.addEventListener('pause', () => { syncPP(); show(true); });
  V.addEventListener('timeupdate', syncTime);
  V.addEventListener('durationchange', syncTime);
  V.addEventListener('ratechange', () => { $('[data-a=speed] span').textContent = `Скорость (${V.playbackRate}x)`; });

  const skip = s => { V.currentTime = clamp(V.currentTime + s, 0, (V.duration || 1e9) - 0.5); syncTime(); };

  // ---------- gestures: tap toggles, vertical drag on the left/right third adjusts brightness/volume
  let g = null;
  tp.addEventListener('pointerdown', e => {
    if (e.target.closest('button,.tp-seek,.tp-sheet,.tp-track')) return;
    const w = tp.clientWidth, zone = e.clientX < w / 3 ? 'bright' : e.clientX > w * 2 / 3 ? 'vol' : null;
    g = { x: e.clientX, y: e.clientY, zone, start: zone === 'bright' ? bright : V.volume, moved: false };
    tp.setPointerCapture(e.pointerId);
  });
  tp.addEventListener('pointermove', e => {
    if (!g) return;
    const dy = g.y - e.clientY, dx = e.clientX - g.x;
    if (!g.moved && Math.abs(dy) > 14 && Math.abs(dy) > Math.abs(dx) && g.zone) g.moved = true;
    if (!g.moved) return;
    const v = g.start + dy / (tp.clientHeight * 0.6);
    if (g.zone === 'bright') { bright = clamp(v, 0.15, 1); applyBright(); hud('l', ico.sun, Math.round((bright - 0.15) / 0.85 * 100)); }
    else { V.volume = clamp(v, 0, 1); V.muted = false; applyVol(); hud('r', ico.vol, Math.round(V.volume * 100)); }
  });
  tp.addEventListener('pointerup', e => {
    if (!g) return;
    const moved = g.moved; g = null;
    if (moved) { localStorage.setItem('tp-bright', bright); localStorage.setItem('tp-vol', V.volume); return; }
    if ($('.tp-sheet').classList.contains('open')) return closeSheet();
    shown() ? hide() : show();
  });
  tp.addEventListener('pointercancel', () => { g = null; });
  let hudT = {};
  function hud(side, icon, pct) {
    const h = $(`.tp-hud.${side}`); h.innerHTML = `${icon}${pct}%`; h.style.display = 'flex';
    clearTimeout(hudT[side]); hudT[side] = setTimeout(() => { h.style.display = 'none'; }, 900);
  }

  // dragging the side bars directly
  tp.querySelectorAll('.tp-track').forEach(tr => {
    const set = e => {
      const r = tr.getBoundingClientRect(), v = clamp((r.bottom - e.clientY) / r.height, 0, 1);
      if (tr.dataset.k === 'bright') { bright = 0.15 + v * 0.85; applyBright(); localStorage.setItem('tp-bright', bright); }
      else { V.volume = v; V.muted = false; applyVol(); localStorage.setItem('tp-vol', v); }
      poke();
    };
    tr.parentElement.addEventListener('pointerdown', e => { e.stopPropagation(); tr.parentElement.setPointerCapture(e.pointerId); set(e); tr._d = true; });
    tr.parentElement.addEventListener('pointermove', e => { if (tr._d) set(e); });
    tr.parentElement.addEventListener('pointerup', () => { tr._d = false; });
  });

  // seek bar
  const seek = $('.tp-seek');
  const seekTo = e => { const r = seek.getBoundingClientRect(); if (V.duration) V.currentTime = clamp((e.clientX - r.left) / r.width, 0, 1) * V.duration; syncTime(); poke(); };
  seek.addEventListener('pointerdown', e => { e.stopPropagation(); seek.setPointerCapture(e.pointerId); seek._d = true; seekTo(e); });
  seek.addEventListener('pointermove', e => { if (seek._d) seekTo(e); });
  seek.addEventListener('pointerup', () => { seek._d = false; });

  // ---------- buttons
  tp.addEventListener('click', e => {
    const b = e.target.closest('[data-a]'); if (!b) return;
    e.stopPropagation(); poke();
    switch (b.dataset.a) {
      case 'close': hide(); closeSheet(); window.closePlayer(); break;
      case 'pp': V.paused ? V.play().catch(() => {}) : V.pause(); break;
      case 'back': skip(-10); break;
      case 'fwd': skip(10); break;
      case 'speed': sheetSpeed(); break;
      case 'eps': sheetEpisodes(); break;
      case 'subs': sheetSubs(); break;
      case 'next': playNext(); break;
      case 'sheetx': closeSheet(); break;
    }
  });

  function playNext() {
    const n = window.nextEpisode?.(window.currentPathForPlayer?.() ?? null);
    if (!n) return;
    window.markWatched?.(n.show, n.season, n.ep.episode, n.ep.path, n.ep.title, n.ep.thumb || '', n.ep.preview || '');
    window.playMedia(n.ep.path, `${n.show} S${n.season}E${n.ep.episode} - ${n.ep.title}`);
  }

  // ---------- sheets
  const sheet = $('.tp-sheet');
  function openSheet(title, html, bind) {
    sheet.querySelector('.tp-sh-head span').textContent = title;
    const body = sheet.querySelector('.tp-sh-body'); body.innerHTML = html; bind?.(body);
    sheet.classList.add('open'); show(true);
  }
  function closeSheet() { sheet.classList.remove('open'); if (!V.paused) show(); }

  function sheetSpeed() {
    const rates = [0.5, 0.75, 1, 1.25, 1.5, 2];
    openSheet('Скорость воспроизведения', rates.map(r => `<button class="tp-opt ${V.playbackRate === r ? 'on' : ''}" data-r="${r}">${r}x${r === 1 ? ' (обычная)' : ''}</button>`).join(''), body =>
      body.querySelectorAll('[data-r]').forEach(b => b.onclick = e => { e.stopPropagation(); V.playbackRate = +b.dataset.r; localStorage.setItem('tp-rate', b.dataset.r); closeSheet(); }));
  }

  function sheetSubs() {
    const has = !!V.querySelector('track'), on = has && localStorage.getItem('subs') === 'on';
    openSheet('Аудио и субтитры', `
      <div class="tp-grp">Аудио</div><button class="tp-opt on">Оригинал</button>
      <div class="tp-grp">Субтитры</div>
      <button class="tp-opt ${on ? '' : 'on'}" data-s="off">Выкл.</button>
      ${has ? `<button class="tp-opt ${on ? 'on' : ''}" data-s="on">Английские</button>` : '<div class="tp-grp" style="text-transform:none;font-weight:400">Для этого видео субтитров нет</div>'}`, body =>
      body.querySelectorAll('[data-s]').forEach(b => b.onclick = e => { e.stopPropagation(); localStorage.setItem('subs', b.dataset.s); window.applySubs?.(); closeSheet(); }));
  }

  function sheetEpisodes(seasonNo) {
    if (!cur?.ep) return;
    const seasons = [...cur.show.seasons].sort((a, b) => a.number - b.number);
    const s = seasons.find(x => x.number === (seasonNo ?? cur.season.number)) || seasons[0];
    const media = p => (window.mediaUrl ? window.mediaUrl(p) : p);
    const eps = [...s.episodes].sort((a, b) => a.episode - b.episode);
    openSheet(cur.show.title, `
      ${seasons.length > 1 ? `<div class="tp-seasons">${seasons.map(x => `<button data-sn="${x.number}" class="${x.number === s.number ? 'on' : ''}">Сезон ${x.number}</button>`).join('')}</div>` : ''}
      ${eps.map(e => `<button class="tp-ep ${e.path === cur.ep.path ? 'cur' : ''}" data-p="${encodeURIComponent(e.path)}">
        ${e.thumb ? `<img loading="lazy" src="${media(e.thumb)}" alt="">` : '<img alt="">'}
        <span><b>${e.episode}. ${e.title.replace(/</g, '&lt;')}</b><small>${e.path === cur.ep.path ? 'Сейчас идёт' : ''}</small></span></button>`).join('')}`, body => {
      body.querySelectorAll('[data-sn]').forEach(b => b.onclick = e => { e.stopPropagation(); sheetEpisodes(+b.dataset.sn); });
      body.querySelectorAll('[data-p]').forEach(b => b.onclick = e => {
        e.stopPropagation();
        const ep = s.episodes.find(x => x.path === decodeURIComponent(b.dataset.p));
        closeSheet();
        window.markWatched?.(cur.show.title, s.number, ep.episode, ep.path, ep.title, ep.thumb || '', ep.preview || '');
        window.playMedia(ep.path, `${cur.show.title} S${s.number}E${ep.episode} - ${ep.title}`);
      });
      body.querySelector('.tp-ep.cur')?.scrollIntoView({ block: 'center' });
    });
  }

  // ---------- hook into the existing player
  const origPlay = window.playMedia, origClose = window.closePlayer;
  let path = null;
  window.currentPathForPlayer = () => path;
  window.playMedia = function (p, title) {
    path = p; closeSheet();
    origPlay.apply(this, arguments);
    V.controls = false;
    V.playbackRate = +(localStorage.getItem('tp-rate') || 1);
    setTitles(p, title); syncPP(); syncTime(); show();
  };
  window.closePlayer = function () { path = null; hide(); closeSheet(); return origClose.apply(this, arguments); };
})();
