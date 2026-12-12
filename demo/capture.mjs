// Screenshots and the scrolling animation for the README, taken from the demo server.
// Usage: node demo/capture.mjs <lang> <port>    (with demo/serve.py <lang> <port> running)
// Writes docs/<lang>/*.png, tesflix-scroll.gif and tesflix-scroll.mp4. Needs Node 22+, Edge or Chrome, ffmpeg.
import { spawn, execFileSync } from 'node:child_process';
import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path';

const [lang = 'en', port = '8090'] = process.argv.slice(2);
const BASE = `http://127.0.0.1:${port}`;
const OUT = path.join(path.dirname(new URL(import.meta.url).pathname.replace(/^\/(\w:)/, '$1')), '..', 'docs', lang);
const W = 1280, H = 800, DBG = 9333;
const BROWSERS = ['C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe', 'C:/Program Files/Google/Chrome/Application/chrome.exe',
  '/usr/bin/google-chrome', '/usr/bin/chromium', '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'];
const sleep = ms => new Promise(r => setTimeout(r, ms));
fs.mkdirSync(OUT, { recursive: true });

const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'tesflix-cap-'));
const browser = spawn(BROWSERS.find(b => fs.existsSync(b)), ['--headless=new', `--remote-debugging-port=${DBG}`, `--user-data-dir=${profile}`,
  `--window-size=${W},${H}`, '--hide-scrollbars', '--mute-audio', '--autoplay-policy=no-user-gesture-required', 'about:blank'], { stdio: 'ignore' });
let target;
for (let i = 0; i < 50 && !target; i++) {
  await sleep(200);
  try { target = (await (await fetch(`http://127.0.0.1:${DBG}/json/list`)).json()).find(t => t.type === 'page'); } catch {}
}
const ws = new WebSocket(target.webSocketDebuggerUrl);
await new Promise(r => ws.addEventListener('open', r));
let id = 0; const waiting = new Map();
ws.addEventListener('message', e => { const m = JSON.parse(e.data); if (m.id && waiting.has(m.id)) { waiting.get(m.id)(m); waiting.delete(m.id); } });
const cdp = (method, params = {}) => new Promise((res, rej) => { const i = ++id; waiting.set(i, m => m.error ? rej(new Error(m.error.message)) : res(m.result)); ws.send(JSON.stringify({ id: i, method, params })); });
const js = async expr => (await cdp('Runtime.evaluate', { expression: `(async () => { ${expr} })()`, awaitPromise: true, returnByValue: true })).result.value;
const shot = async file => { const { data } = await cdp('Page.captureScreenshot', { format: 'png' }); fs.writeFileSync(path.join(OUT, file), Buffer.from(data, 'base64')); console.log('  ' + file); };
const go = async url => { await cdp('Page.navigate', { url: BASE + url }); await sleep(1800); };

await cdp('Page.enable');
await cdp('Emulation.setDeviceMetricsOverride', { width: W, height: H, deviceScaleFactor: 1, mobile: false });
await cdp('Page.addScriptToEvaluateOnNewDocument', { source: "localStorage.setItem('intro','off')" });

await go('/home.html'); await shot('home.png');
await go('/index.html'); await shot('tesflix.png');
// the scroll animation: down the page and back up, 15 frames a second
const frames = fs.mkdtempSync(path.join(os.tmpdir(), 'tesflix-frames-'));
const maxY = await js('return document.documentElement.scrollHeight - innerHeight');
const ease = t => t < .5 ? 2 * t * t : 1 - Math.pow(-2 * t + 2, 2) / 2;
const ys = [...Array(15).fill(0), ...Array.from({ length: 75 }, (_, i) => ease(i / 74) * maxY), ...Array(15).fill(maxY),
  ...Array.from({ length: 75 }, (_, i) => (1 - ease(i / 74)) * maxY), ...Array(10).fill(0)];
let n = 0;
for (const y of ys) {
  await js(`window.scrollTo(0, ${Math.round(y)}); await new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)));`);
  const { data } = await cdp('Page.captureScreenshot', { format: 'jpeg', quality: 90 });
  fs.writeFileSync(path.join(frames, `f${String(n++).padStart(4, '0')}.jpg`), Buffer.from(data, 'base64'));
}
await js('window.scrollTo(0, 0)');
const ff = (...a) => execFileSync('ffmpeg', ['-v', 'error', '-y', '-framerate', '15', '-i', path.join(frames, 'f%04d.jpg'), ...a]);
ff('-vf', 'fps=10,scale=640:-2:flags=lanczos,split[a][b];[a]palettegen=max_colors=96:stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=5:diff_mode=rectangle', path.join(OUT, 'tesflix-scroll.gif'));
ff('-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-crf', '24', '-movflags', '+faststart', path.join(OUT, 'tesflix-scroll.mp4'));
console.log('  tesflix-scroll.gif, tesflix-scroll.mp4');

// a show page, the player with its controls, the episode list, and the request screen
await js(`openShow(LIB.shows[0].title)`); await sleep(1200); await shot('show.png');
await js(`closeShow(); const s = LIB.shows[0], e = s.seasons[0].episodes[1];
  playMedia(e.path, s.title); await new Promise(r => videoEl.readyState >= 2 ? r() : videoEl.addEventListener('loadeddata', r, { once: true }));
  videoEl.currentTime = videoEl.duration * 0.4; await new Promise(r => setTimeout(r, 900)); videoEl.pause();`);
await sleep(600); await shot('player.png');
await js(`document.querySelector('[data-a=eps]').click()`); await sleep(900); await shot('player-episodes.png');
await js(`document.querySelector('[data-a=sheetx]').click(); closePlayer()`);
await js(`document.getElementById('reqBtn').click()`); await sleep(1500);
await js(`const o = document.querySelector('#reqPage [data-open]'); o && o.click(); await new Promise(r => setTimeout(r, 400));
  [...document.querySelectorAll('#reqPage .rq-tick:not([disabled])')].slice(2, 5).forEach(b => b.click());`);
await sleep(700); await shot('request.png');

ws.close(); browser.kill();
fs.rmSync(frames, { recursive: true, force: true });
try { fs.rmSync(profile, { recursive: true, force: true }); } catch {}
