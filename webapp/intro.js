// Animated logo intro: the letter appears, the camera dives into its stem,
// and the stem splits into streaks of coloured light. Drawn live on a canvas
// at the screen's native resolution, so it stays sharp on any display.
// Usage: playIntro({ letter: 'T', onDone }) ; tap, click or any key skips.
(function () {
  const RED = '#e50914';
  const PALETTE = ['#e50914', '#ff2d55', '#b0060f', '#ff6a00', '#ffc400', '#d6008f', '#8a2be2', '#3355ff', '#00b7ff', '#00e5c0', '#ff3b8d', '#ffffff'];

  const clamp = (x, a = 0, b = 1) => Math.max(a, Math.min(b, x));
  const smooth = x => { x = clamp(x); return x * x * (3 - 2 * x); };
  const easeOut = x => 1 - Math.pow(1 - clamp(x), 3);
  const easeIn = x => Math.pow(clamp(x), 3);

  function rand(seed) { return () => { seed = (seed * 16807) % 2147483647; return (seed - 1) / 2147483646; }; }

  window.playIntro = function ({ letter = 'T', onDone = () => {} } = {}) {
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    const cv = document.createElement('canvas');
    cv.setAttribute('aria-hidden', 'true');
    Object.assign(cv.style, { position: 'fixed', inset: '0', width: '100vw', height: '100vh', zIndex: 9999, background: '#000', cursor: 'pointer', transition: 'opacity .45s' });
    document.body.appendChild(cv);
    const ctx = cv.getContext('2d');
    let W, H;
    const resize = () => { W = cv.width = Math.round(innerWidth * dpr); H = cv.height = Math.round(innerHeight * dpr); };
    resize();
    addEventListener('resize', resize);

    // Letter geometry, in units of letter height L, origin at letter centre
    const L = () => Math.min(W, H) * 0.46;
    const geo = () => {
      const l = L();
      return { l, barW: l * 0.8, barH: l * 0.21, stemW: l * 0.25, top: -l / 2 };
    };

    // Light strands that make up the stem
    const R = rand(1729);
    const strands = Array.from({ length: 180 }, () => {
      const pick = R();
      return {
        off: R() - 0.5,                 // position across the stem, -0.5..0.5
        w: 0.003 + Math.pow(R(), 4) * 0.035, // width as a fraction of stem width
        depth: 0.35 + R() * 1.6,        // parallax: how fast it slides outward
        hue: pick < 0.45 ? RED : PALETTE[Math.floor(R() * PALETTE.length)],
        core: R() < 0.18,               // bright white-hot centre line
        phase: R() * Math.PI * 2,
        len: 0.55 + R() * 0.45,
      };
    });

    function drawLetter(alpha, glow) {
      const { l, barW, barH, stemW, top } = geo();
      ctx.save();
      ctx.globalAlpha = alpha;
      if (letter === 'T') {
        // Stem, with the crossbar's shadow falling across its top
        const sx = -stemW / 2, sy = top + barH * 0.6, sh = l - barH * 0.6;
        let g = ctx.createLinearGradient(sx, 0, sx + stemW, 0);
        g.addColorStop(0, '#b0060f'); g.addColorStop(0.45, RED); g.addColorStop(1, '#a00510');
        ctx.fillStyle = g; ctx.fillRect(sx, sy, stemW, sh);
        g = ctx.createLinearGradient(0, top + barH, 0, top + barH + l * 0.22);
        g.addColorStop(0, 'rgba(0,0,0,.72)'); g.addColorStop(1, 'rgba(0,0,0,0)');
        ctx.fillStyle = g; ctx.fillRect(sx, top + barH, stemW, l * 0.22);
        // Crossbar, folding over the stem
        g = ctx.createLinearGradient(0, top, 0, top + barH);
        g.addColorStop(0, '#ff1f2b'); g.addColorStop(0.55, RED); g.addColorStop(1, '#9e0510');
        ctx.fillStyle = g; ctx.fillRect(-barW / 2, top, barW, barH);
        g = ctx.createLinearGradient(-barW / 2, 0, barW / 2, 0);
        g.addColorStop(0, 'rgba(0,0,0,.35)'); g.addColorStop(0.5, 'rgba(0,0,0,0)'); g.addColorStop(1, 'rgba(0,0,0,.35)');
        ctx.fillStyle = g; ctx.fillRect(-barW / 2, top, barW, barH);
      } else {
        ctx.fillStyle = RED;
        ctx.font = `900 ${l * 1.25}px Arial Black, Helvetica, sans-serif`;
        ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
        ctx.fillText(letter, 0, 0);
      }
      if (glow > 0) {
        ctx.globalCompositeOperation = 'lighter';
        const rg = ctx.createRadialGradient(0, 0, 0, 0, 0, l);
        rg.addColorStop(0, `rgba(229,9,20,${0.22 * glow})`); rg.addColorStop(1, 'rgba(229,9,20,0)');
        ctx.fillStyle = rg; ctx.fillRect(-l, -l, l * 2, l * 2);
      }
      ctx.restore();
    }

    function drawStrands(z, alpha, t) {
      const { l, stemW } = geo();
      const cx = W / 2;
      const spread = Math.max(0, z - 1.4);
      ctx.save();
      ctx.globalCompositeOperation = 'lighter';
      for (const s of strands) {
        // Strands fan apart as we dive, but stay thin, so they read as separate lines of light
        const x = cx + s.off * stemW * z * (1 + (s.depth - 1) * spread * 0.35);
        const w = Math.max(dpr, s.w * stemW * Math.sqrt(z) * (0.5 + s.depth * 0.3));
        if (x + w < -W * 0.1 || x - w > W * 1.1) continue;
        const flick = 0.7 + 0.3 * Math.sin(t * 0.004 + s.phase);
        const a = alpha * flick;
        const h = Math.min(H * 1.2, l * z * s.len);
        const y = H / 2 - h / 2;
        ctx.fillStyle = s.hue;
        ctx.globalAlpha = a * 0.08;
        ctx.fillRect(x - w * 3, y, w * 6, h);      // soft halo
        ctx.globalAlpha = a * 0.5;
        ctx.fillRect(x - w / 2, y, w, h);          // body
        if (s.core) {
          ctx.globalAlpha = a * 0.7;
          ctx.fillStyle = '#fff';
          ctx.fillRect(x - Math.max(dpr / 2, w * 0.12), y, Math.max(dpr, w * 0.24), h);
        }
      }
      ctx.restore();
      // Fade the strand ends into black
      const v = ctx.createLinearGradient(0, 0, 0, H);
      v.addColorStop(0, 'rgba(0,0,0,1)'); v.addColorStop(0.22, 'rgba(0,0,0,0)');
      v.addColorStop(0.78, 'rgba(0,0,0,0)'); v.addColorStop(1, 'rgba(0,0,0,1)');
      ctx.fillStyle = v; ctx.fillRect(0, 0, W, H);
    }

    const T0 = performance.now();
    const APPEAR = [250, 1250], HOLD = 1850, DIVE = [1850, 3900], OUT = [3600, 4300], END = 4500;
    let raf, done = false;

    function frame(now) {
      const t = now - T0;
      ctx.setTransform(1, 0, 0, 1, 0, 0);
      ctx.globalAlpha = 1; ctx.globalCompositeOperation = 'source-over';
      ctx.fillStyle = '#000'; ctx.fillRect(0, 0, W, H);

      const appear = easeOut((t - APPEAR[0]) / (APPEAR[1] - APPEAR[0]));
      const dive = easeIn((t - DIVE[0]) / (DIVE[1] - DIVE[0]));
      const z = 1 + dive * 38;
      const { l, barH } = geo();
      const letterAlpha = appear * (1 - smooth((z - 2.2) / 3));
      const strandAlpha = smooth((z - 1.6) / 2.5) * (1 - smooth((t - OUT[0]) / (OUT[1] - OUT[0])));

      if (letterAlpha > 0.001) {
        // Dive toward a point inside the stem, just below the crossbar's shadow
        const fy = -l / 2 + barH + l * 0.3;
        const s = (1.18 - 0.18 * appear) * z;
        ctx.setTransform(s, 0, 0, s, W / 2, H / 2 - fy * (z - 1) / z * s);
        ctx.translate(0, 0);
        drawLetter(letterAlpha, appear * (1 - dive));
        ctx.setTransform(1, 0, 0, 1, 0, 0);
      }
      if (strandAlpha > 0.001) drawStrands(z, strandAlpha, t);

      if (t < END) raf = requestAnimationFrame(frame);
      else finish();
    }

    function finish() {
      if (done) return;
      done = true;
      cancelAnimationFrame(raf);
      removeEventListener('resize', resize);
      removeEventListener('keydown', finish);
      cv.style.opacity = '0';
      setTimeout(() => cv.remove(), 480);
      onDone();
    }
    cv.addEventListener('pointerdown', finish);
    addEventListener('keydown', finish);
    raf = requestAnimationFrame(frame);
  };
})();
