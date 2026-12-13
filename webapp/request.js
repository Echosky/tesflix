// Tesflix "Request" screen: pick shows / seasons / episodes / movies from the tower's library and
// queue them for conversion. Talks to the router (/api/req), which relays to the tower and later
// copies the finished files onto the SSD. Loaded by index.html; uses its LIB and CSS variables.
(() => {
  const API = '/api/req';
  const H = { 'X-Tesla-Home': '1' };
  const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  const outrel = src => {   // same rule as the tower: where the converted file will live on the SSD
    let r;
    if (src.startsWith('movies/')) { const t = src.split('/')[1]; r = `movies/${t}/${t}.mp4`; }
    else {
      r = src.replace(/\.[^./]+$/, '.mp4');
      const m = r.match(/^tv shows\/([^/]+)\/([^/]+)$/), sn = m && (m[2].match(/S(\d+)E\d+/i) || [])[1];
      if (sn) r = `tv shows/${m[1]}/Season ${+sn}/${m[2]}`;   // shows kept without season folders
    }
    return r.replace(/: /g, ' - ').replace(/[:*?"<>|]/g, '-');
  };
  const hrs = s => s >= 3600 ? `${(s / 3600).toFixed(1).replace('.', ',')} ч` : `${Math.max(1, Math.round(s / 60))} мин`;
  const when = t => { const d = new Date(t * 1000), today = new Date().toDateString() === d.toDateString();
    return (today ? 'сегодня ' : d.toLocaleDateString([], { weekday: 'short' }) + ' ') + d.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' }); };

  let CAT = null, have = new Set(), picks = [], tab = 'library', kind = 'shows', query = '', open = new Set(), status = null, timer = null, cell = false;

  const css = `
  .req-link{color:var(--text-dim);font-size:14px;font-weight:700;padding:8px 12px;border:1px solid rgba(255,255,255,.25);border-radius:4px;cursor:pointer;user-select:none}
  .req-link:hover{color:#fff;border-color:#fff}
  #reqPage{position:fixed;inset:0;z-index:300;background:var(--bg);display:none;flex-direction:column}
  #reqPage.open{display:flex}
  .rq-top{display:flex;align-items:center;gap:14px;padding:12px var(--gutter);border-bottom:1px solid #2a2a2a}
  .rq-back{background:none;border:none;color:#fff;font-size:26px;cursor:pointer;padding:4px 10px}
  .rq-title{font-size:22px;font-weight:800}
  .rq-tabs{display:flex;gap:6px;margin-left:12px}
  .rq-tab{background:#222;border:none;color:var(--text-dim);font-size:16px;font-weight:700;padding:10px 18px;border-radius:20px;cursor:pointer}
  .rq-tab.on{background:#fff;color:#000}
  .rq-body{flex:1;overflow-y:auto;padding:12px var(--gutter) 120px}
  .rq-tools{display:flex;gap:10px;align-items:center;margin-bottom:12px;flex-wrap:wrap}
  .rq-tools input{flex:1;min-width:220px;background:#222;border:1px solid #333;color:#fff;font-size:17px;padding:12px 14px;border-radius:6px}
  .rq-chip{background:#222;border:1px solid #333;color:var(--text);font-size:15px;padding:10px 16px;border-radius:20px;cursor:pointer}
  .rq-chip.on{border-color:#fff;color:#fff}
  .rq-row{display:flex;align-items:center;gap:12px;padding:12px 6px;border-bottom:1px solid #222;min-height:56px}
  .rq-row.l1{padding-left:34px;background:#171717}.rq-row.l2{padding-left:62px;background:#121212}
  .rq-name{flex:1;font-size:17px;cursor:pointer}
  .rq-name small{color:var(--text-dim);font-size:13px;margin-left:8px}
  .rq-tick{width:40px;height:40px;border-radius:8px;border:2px solid #555;background:none;color:#fff;font-size:16px;font-weight:800;cursor:pointer;flex:none}
  .rq-tick.on{background:var(--accent);border-color:var(--accent)}
  .rq-tick.inc{background:#5a1a1d;border-color:#5a1a1d}
  .rq-tick:disabled{opacity:.35;cursor:default}
  .rq-badge{font-size:12px;padding:3px 8px;border-radius:10px;background:#2a2a2a;color:var(--text-dim);white-space:nowrap}
  .rq-badge.car{background:#14361f;color:#7fd99a}
  .rq-chev{color:var(--text-dim);font-size:20px;width:24px;text-align:center;cursor:pointer}
  .rq-bar{position:absolute;left:0;right:0;bottom:0;background:#0d0d0d;border-top:1px solid #2a2a2a;padding:12px var(--gutter);display:none;align-items:center;gap:12px;flex-wrap:wrap}
  .rq-bar.show{display:flex}
  .rq-sum{flex:1;font-size:15px;color:var(--text)}
  .rq-go{border:none;border-radius:6px;font-size:17px;font-weight:800;padding:14px 22px;cursor:pointer}
  .rq-go.reg{background:#fff;color:#000}.rq-go.urg{background:var(--accent);color:#fff}
  .rq-cell{font-size:14px;color:var(--text-dim);display:flex;align-items:center;gap:6px}
  .rq-cell input{width:22px;height:22px}
  .rq-q h3{font-size:18px;margin:18px 0 6px}
  .rq-info{background:#1c1c1c;border-radius:8px;padding:12px 14px;color:var(--text-dim);font-size:15px;line-height:1.5}
  .rq-item{display:flex;align-items:center;gap:12px;padding:12px 6px;border-bottom:1px solid #222}
  .rq-item .rq-name{cursor:default}
  .rq-prog{height:4px;background:#333;border-radius:2px;margin-top:6px;overflow:hidden}
  .rq-prog i{display:block;height:100%;background:var(--accent)}
  .rq-sbtn{background:#262626;border:1px solid #3a3a3a;color:#ddd;border-radius:6px;padding:9px 12px;font-size:14px;cursor:pointer;white-space:nowrap}
  .rq-empty{color:var(--text-dim);padding:30px 6px;font-size:16px}
  .rq-toast{position:fixed;left:50%;bottom:110px;transform:translateX(-50%);background:#fff;color:#000;padding:12px 18px;border-radius:8px;font-weight:700;z-index:400;display:none}`;
  document.head.insertAdjacentHTML('beforeend', `<style>${css}</style>`);

  // header button, left of "Apps"
  const apps = document.querySelector('.apps-link');
  apps.insertAdjacentHTML('beforebegin', '<span class="req-link" id="reqBtn">+ Запросить</span>');
  document.getElementById('reqBtn').onclick = () => openReq();

  document.body.insertAdjacentHTML('beforeend', `
    <div id="reqPage">
      <div class="rq-top">
        <button class="rq-back" id="rqBack">&#8592;</button><span class="rq-title">Запрос</span>
        <div class="rq-tabs"><button class="rq-tab on" data-t="library">Библиотека</button><button class="rq-tab" data-t="queue">Очередь</button></div>
      </div>
      <div class="rq-body" id="rqBody"></div>
      <div class="rq-bar" id="rqBar">
        <div class="rq-sum" id="rqSum"></div>
        <label class="rq-cell"><input type="checkbox" id="rqCell"> Загружать через мобильный интернет</label>
        <button class="rq-go reg" data-p="regular">Запросить · в течение 24 ч</button>
        <button class="rq-go urg" data-p="urgent">Срочно · начать сейчас</button>
      </div>
      <div class="rq-toast" id="rqToast"></div>
    </div>`);
  const $ = id => document.getElementById(id);
  const toast = m => { const t = $('rqToast'); t.textContent = m; t.style.display = 'block'; clearTimeout(toast.h); toast.h = setTimeout(() => t.style.display = 'none', 3500); };

  $('rqBack').onclick = () => { $('reqPage').classList.remove('open'); clearInterval(timer); };
  document.querySelectorAll('.rq-tab').forEach(b => b.onclick = () => { tab = b.dataset.t; draw(); if (tab === 'queue') loadStatus(); });
  $('rqCell').onchange = e => { cell = e.target.checked; };
  document.querySelectorAll('.rq-go').forEach(b => b.onclick = () => submit(b.dataset.p, b));

  async function openReq() {
    $('reqPage').classList.add('open');
    have = new Set();
    for (const m of (window.LIB?.movies || [])) have.add(m.path);
    for (const s of (window.LIB?.shows || [])) for (const se of s.seasons) for (const e of se.episodes) have.add(e.path);
    draw();
    if (!CAT) {
      try {
        const r = await fetch(`${API}?a=catalog`, { cache: 'no-store' }); const j = await r.json();
        if (j.ok === false) throw new Error(j.msg);
        CAT = j;
      } catch (e) { $('rqBody').innerHTML = `<div class="rq-empty">${esc(e.message || 'Не удалось загрузить список библиотеки.')}</div>`; return; }
    }
    draw(); loadStatus();
    clearInterval(timer); timer = setInterval(() => { if (tab === 'queue') loadStatus(); }, 10000);
  }

  // ---- picks (kept in the order they were ticked; that order is the queue order)
  const showKey = s => `S|${s.t}`, seasonKey = (s, n) => `S|${s.t}|${n}`, epKey = e => `E|${e[2]}`, movieKey = m => `M|${m.f}`;
  const pickIndex = k => picks.findIndex(p => p.key === k);
  function covered(key) {   // ticked through a parent?
    const parts = key.split('|');
    if (key.startsWith('S|') && parts.length === 3) return pickIndex(`S|${parts[1]}`) >= 0;
    return false;
  }
  function toggle(p) {
    const i = pickIndex(p.key);
    if (i >= 0) { picks.splice(i, 1); }
    else {
      // a parent replaces its children's picks
      if (p.key.startsWith('S|')) picks = picks.filter(x => !(x.srcs.every(s => p.srcs.includes(s)) && x.key !== p.key));
      const need = p.srcs.filter(s => !have.has(outrel(s)));
      if (!need.length) return toast('Уже в машине');
      picks.push({ ...p, srcs: need });
    }
    draw();
  }
  const epCovered = (s, n, e) => pickIndex(showKey(s)) >= 0 || pickIndex(seasonKey(s, n)) >= 0;

  function tick(key, inc, disabled) {
    const i = pickIndex(key);
    return `<button class="rq-tick ${i >= 0 ? 'on' : inc ? 'inc' : ''}" data-k="${esc(key)}" ${disabled ? 'disabled' : ''}>${i >= 0 ? i + 1 : inc ? '✓' : ''}</button>`;
  }

  function draw() {
    document.querySelectorAll('.rq-tab').forEach(b => b.classList.toggle('on', b.dataset.t === tab));
    $('rqBar').classList.toggle('show', tab === 'library' && picks.length > 0);
    if (tab === 'queue') return drawQueue();
    if (!CAT) { $('rqBody').innerHTML = '<div class="rq-empty">Загружаем библиотеку сервера…</div>'; return; }
    const q = query.trim().toLowerCase();
    let h = `<div class="rq-tools"><input id="rqSearch" placeholder="Поиск по библиотеке сервера" value="${esc(query)}">
      <button class="rq-chip ${kind === 'shows' ? 'on' : ''}" data-kind="shows">Сериалы</button>
      <button class="rq-chip ${kind === 'movies' ? 'on' : ''}" data-kind="movies">Фильмы</button></div>`;
    let n = 0;
    if (kind === 'shows') {
      for (const s of CAT.shows) {
        if (q && !s.t.toLowerCase().includes(q)) continue;
        if (++n > 150) break;
        const all = s.s.flatMap(se => se.e), inCar = all.filter(e => have.has(outrel(e[2]))).length;
        const isOpen = open.has(showKey(s));
        h += `<div class="rq-row">${tick(showKey(s), false, inCar === all.length)}
          <div class="rq-name" data-open="${esc(showKey(s))}">${esc(s.t)}<small>${s.y || ''} · сезонов: ${s.s.length} · серий: ${all.length}</small></div>
          ${inCar ? `<span class="rq-badge car">${inCar === all.length ? 'В машине' : `${inCar}/${all.length} в машине`}</span>` : ''}
          <span class="rq-chev" data-open="${esc(showKey(s))}">${isOpen ? '▾' : '▸'}</span></div>`;
        if (!isOpen) continue;
        const showOn = pickIndex(showKey(s)) >= 0;
        for (const se of s.s) {
          const sk = seasonKey(s, se.n), sc = se.e.filter(e => have.has(outrel(e[2]))).length, so = open.has(sk);
          h += `<div class="rq-row l1">${tick(sk, showOn, showOn || sc === se.e.length)}
            <div class="rq-name" data-open="${esc(sk)}">${se.n === 0 ? 'Спецвыпуски' : `Сезон ${se.n}`}<small>серий: ${se.e.length} · ${hrs(se.e.reduce((a, e) => a + (e[4] || 0), 0))}</small></div>
            ${sc ? `<span class="rq-badge car">${sc === se.e.length ? 'В машине' : `${sc}/${se.e.length} в машине`}</span>` : ''}
            <span class="rq-chev" data-open="${esc(sk)}">${so ? '▾' : '▸'}</span></div>`;
          if (!so) continue;
          for (const e of se.e) {
            const inc = epCovered(s, se.n, e), car = have.has(outrel(e[2]));
            h += `<div class="rq-row l2">${tick(epKey(e), inc, inc || car)}
              <div class="rq-name">${e[0]}. ${esc(e[1] || 'Серия ' + e[0])}<small>${e[4] ? hrs(e[4]) : ''}</small></div>
              ${car ? '<span class="rq-badge car">В машине</span>' : ''}</div>`;
          }
        }
      }
    } else {
      for (const m of CAT.movies) {
        if (q && !m.t.toLowerCase().includes(q)) continue;
        if (++n > 200) break;
        const car = have.has(outrel(m.f));
        h += `<div class="rq-row">${tick(movieKey(m), false, car)}<div class="rq-name">${esc(m.t)}<small>${(m.sz / 1e9).toFixed(1)} ГБ исходник</small></div>
          ${car ? '<span class="rq-badge car">В машине</span>' : ''}</div>`;
      }
    }
    if (!n) h += `<div class="rq-empty">По запросу «${esc(query)}» ничего не найдено.</div>`;
    else if (n > 150) h += `<div class="rq-empty">Показаны первые совпадения. Уточните поиск.</div>`;
    const body = $('rqBody'), y = body.scrollTop;
    body.innerHTML = h; body.scrollTop = y;
    const si = $('rqSearch');
    si.oninput = () => { query = si.value; clearTimeout(draw.t); draw.t = setTimeout(() => { draw(); const x = $('rqSearch'); x.focus(); x.setSelectionRange(x.value.length, x.value.length); }, 250); };
    body.querySelectorAll('.rq-chip').forEach(c => c.onclick = () => { kind = c.dataset.kind; draw(); });
    body.querySelectorAll('[data-open]').forEach(el => el.onclick = () => { const k = el.dataset.open; open.has(k) ? open.delete(k) : open.add(k); draw(); });
    body.querySelectorAll('.rq-tick').forEach(b => b.onclick = () => toggle(resolve(b.dataset.k)));

    const eps = picks.reduce((a, p) => a + p.srcs.length, 0), secs = picks.reduce((a, p) => a + p.secs, 0);
    $('rqSum').innerHTML = `<b>Выбрано: ${picks.length}</b> · файлов: ${eps}${secs ? ` · ~${hrs(secs)} видео` : ''}<br><small style="color:var(--text-dim)">Очередь идёт в том порядке, в котором вы отмечали</small>`;
    $('rqCell').checked = cell;
  }

  function resolve(key) {   // key -> {key,label,srcs,secs}
    const [t, a, b] = key.split('|');
    if (t === 'M') { const m = CAT.movies.find(x => x.f === a); return { key, label: m.t, srcs: [m.f], secs: 7200 }; }
    if (t === 'E') {
      for (const s of CAT.shows) for (const se of s.s) for (const e of se.e) if (e[2] === a)
        return { key, label: `${s.t} S${String(se.n).padStart(2, '0')}E${String(e[0]).padStart(2, '0')} ${e[1] || ''}`.trim(), srcs: [e[2]], secs: e[4] || 0 };
    }
    const s = CAT.shows.find(x => x.t === a);
    const seasons = b === undefined ? s.s : s.s.filter(se => String(se.n) === b);
    const eps = seasons.flatMap(se => se.e);
    return { key, label: b === undefined ? `${s.t} (весь сериал)` : `${s.t} ${b === '0' ? 'Спецвыпуски' : 'Сезон ' + b}`, srcs: eps.map(e => e[2]), secs: eps.reduce((x, e) => x + (e[4] || 0), 0) };
  }

  async function post(qs, body) {
    const r = await fetch(`${API}?${qs}`, { method: 'POST', headers: { ...H, 'Content-Type': 'application/json' }, body: body ? JSON.stringify(body) : '' });
    return r.json();
  }

  async function submit(prio, btn) {
    if (!picks.length) return;
    document.querySelectorAll('.rq-go').forEach(b => b.disabled = true);
    let ok = 0;
    try {
      for (const p of picks) {   // one request per pick, in tick order
        const need = p.srcs.filter(s => !have.has(outrel(s)));
        if (!need.length) continue;
        const r = await post('a=submit', { prio, label: p.label, srcs: need, cell });
        if (!r.ok) throw new Error(r.msg || 'Запрос не удался');
        ok++;
      }
      toast(prio === 'urgent' ? `Срочных запросов отправлено: ${ok}. Сервер начинает сразу.` : `Запросов в очереди: ${ok}.`);
      picks = []; cell = false; tab = 'queue'; draw(); setTimeout(loadStatus, 1500);
    } catch (e) { toast(e.message); }
    finally { document.querySelectorAll('.rq-go').forEach(b => b.disabled = false); }
  }

  async function loadStatus() {
    try { status = await (await fetch(`${API}?a=status`, { cache: 'no-store' })).json(); } catch { status = null; }
    if (tab === 'queue') drawQueue();
  }

  function drawQueue() {
    const body = $('rqBody'), st = status;
    if (!st) { body.innerHTML = '<div class="rq-empty">Проверяем очередь…</div>'; return; }
    const tw = st.tower, items = [];
    for (const o of st.outbox || []) items.push({ id: o.id, prio: o.prio, label: o.label, ts: o.ts, state: 'Ждёт связи с сервером', pct: 0, waiting: true });
    for (const x of st.rejected || []) items.push({ id: x.req.id, prio: x.req.prio, label: x.req.label, ts: x.req.ts, state: `Сервер не принял запрос: ${x.err?.msg || 'неизвестная ошибка'}`, pct: 0, ready: true });
    for (const it of tw?.items || []) {
      const f = it.files, n = f.length, c = s => f.filter(x => x.st === s).length;
      const del = c('delivered'), rdy = c('ready'), conv = c('converting'), fail = c('failed');
      if (del === n && Date.now() / 1000 - it.ts > 3 * 86400) continue;   // old and done
      const cellOK = it.cell || (st.cell || []).includes(it.id);
      let state;
      if (del === n) state = 'В машине ✓';
      else if (del + rdy + fail === n && rdy) state = st.downloading ? 'Копируем в машину…' : st.phone && !cellOK ? 'Готово. Ждём Wi-Fi для копирования' : 'Готово, скоро скопируем';
      else if (conv || (tw.transcoding && it.prio === 'urgent')) state = `Конвертируем · готово ${del + rdy} из ${n}`;
      else if (it.prio === 'regular') state = tw.transcoding ? `Следующий в очереди · готово ${del + rdy} из ${n}` : `Ждёт ежедневной пачки${tw.next_regular ? ' (' + when(tw.next_regular) + ')' : ''}`;
      else state = 'Запускаем…';
      if (fail) state += ` · с ошибкой: ${fail}`;
      items.push({ id: it.id, prio: it.prio, label: it.label, ts: it.ts, state, pct: Math.round(100 * (del + rdy) / n), done: del === n, ready: rdy > 0, cellOK });
    }
    const row = it => `<div class="rq-item"><div class="rq-name">${esc(it.label)}<small>${when(it.ts)}</small>
        <div style="font-size:14px;color:var(--text-dim);margin-top:4px">${esc(it.state)}</div>
        ${it.done ? '' : `<div class="rq-prog"><i style="width:${it.pct}%"></i></div>`}</div>
        ${it.done ? '' : `
          ${it.ready && st.phone && !it.cellOK ? `<button class="rq-sbtn" data-a="cell" data-id="${it.id}">Через мобильный интернет</button>` : ''}
          ${it.ready ? '' : `<button class="rq-sbtn" data-a="prio" data-p="${it.prio === 'urgent' ? 'regular' : 'urgent'}" data-id="${it.id}">${it.prio === 'urgent' ? 'Сделать обычным' : 'Сделать срочным'}</button>`}
          <button class="rq-sbtn" data-a="cancel" data-id="${it.id}">Отменить</button>`}</div>`;
    items.sort((a, b) => a.ts - b.ts || String(a.id).localeCompare(String(b.id)));
    const urg = items.filter(i => i.prio === 'urgent'), reg = items.filter(i => i.prio === 'regular');
    const reach = st.reason === 'unreachable' ? '<b>Сервер сейчас недоступен.</b> Новые запросы ждут в роутере и отправятся сами, когда в машине появится интернет. '
      : '';
    const gpu = tw ? (tw.transcoding ? 'Видеокарты сервера сейчас конвертируют ваши запросы.' : tw.miner === 'on' ? 'Видеокарты сервера заняты другой задачей. Срочные запросы забирают их сразу, обычные идут одной ежедневной пачкой.' : 'Видеокарты сервера свободны.') : '';
    body.innerHTML = `<div class="rq-q"><div class="rq-info">${reach}${gpu}${st.phone ? ' Готовые файлы копируются в машину по Wi-Fi, а не через телефон, если вы не разрешили иное.' : ''}</div>
      <h3>Срочные</h3>${urg.length ? urg.map(row).join('') : '<div class="rq-empty">Срочных нет.</div>'}
      <h3>Обычные · в течение 24 часов</h3>${reg.length ? reg.map(row).join('') : '<div class="rq-empty">Ничего не ждёт.</div>'}</div>`;
    body.querySelectorAll('.rq-sbtn').forEach(b => b.onclick = async () => {
      if (b.dataset.a === 'cancel' && !confirm('Отменить этот запрос?')) return;
      b.disabled = true;
      const qs = `a=${b.dataset.a}&id=${encodeURIComponent(b.dataset.id)}${b.dataset.p ? '&p=' + b.dataset.p : ''}`;
      try { const r = await post(qs); if (r.ok === false) toast(r.msg || 'Ошибка'); } catch { toast('Роутер не ответил'); }
      loadStatus();
    });
  }
})();
