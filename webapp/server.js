const http = require('http');
const fs = require('fs');
const path = require('path');
const { execSync, exec } = require('child_process');
const WEBAPP = path.join(__dirname);
// settings from ../tesflix.conf (KEY=value lines)
const CONF = {};
for (const line of fs.readFileSync(path.join(__dirname, '..', 'tesflix.conf'), 'utf8').split(/\r?\n/)) {
  const m = line.match(/^\s*([A-Z_]+)=(.*)$/);
  if (m) CONF[m[1]] = m[2].replace(/\s+#.*$/, '').trim().replace(/^['"]|['"]$/g, '');
}
const MEDIA = CONF.PC_MEDIA.replace(/^\/([a-z])\//, '$1:/');
const TOWER = CONF.TOWER_SSH, TMEDIA = CONF.MEDIA_ROOT, JOB = CONF.OUTBOX + '/_job';
const HAVE = path.join(MEDIA, '_state', 'have.txt');
let updatesAllowed = false;
const MIME = {'.html':'text/html','.js':'application/javascript','.css':'text/css','.json':'application/json','.jpg':'image/jpeg','.png':'image/png','.mp4':'video/mp4','.vtt':'text/vtt','.webm':'video/webm'};

function ssh(cmd) {
  return execSync(`ssh -n -o BatchMode=yes -o ConnectTimeout=5 ${TOWER} "${cmd.replace(/"/g, '\\"')}"`, {encoding:'utf8', timeout:60000}).trim();
}

function getConverted() {
  try {
    const lines = fs.readFileSync(HAVE, 'utf8').split('\n').filter(Boolean);
    const titles = {};
    for (const l of lines) {
      let m = l.match(/^movies\/([^/]+)\//);
      if (m) { titles[m[1]] = (titles[m[1]]||0) + 1; continue; }
      m = l.match(/^tv shows\/([^/]+)\//);
      if (m) titles[m[1]] = (titles[m[1]]||0) + 1;
    }
    return { titles, total: lines.length };
  } catch { return { titles: {}, total: 0 }; }
}

function jsonRes(res, data) {
  const body = JSON.stringify(data);
  res.writeHead(200, {'Content-Type':'application/json','Content-Length':Buffer.byteLength(body)});
  res.end(body);
}

http.createServer((req, res) => {
  let url = decodeURIComponent(req.url.split('?')[0]);
  const qs = new URL(req.url, 'http://localhost').searchParams;

  // API: list tower library
  if (url === '/api/library') {
    try {
      const converted = getConverted();
      const movies = ssh(`ls "${TMEDIA}/movies/"`).split('\n').filter(Boolean);
      const shows = ssh(`ls "${TMEDIA}/tv shows/"`).split('\n').filter(Boolean);
      const q = (qs.get('q') || '').toLowerCase();
      const type = qs.get('type') || '';
      const result = [];
      if (type !== 'show') {
        for (const m of movies) {
          if (q && !m.toLowerCase().includes(q)) continue;
          result.push({ title: m, type: 'movie', converted: converted.titles[m] || 0 });
        }
      }
      if (type !== 'movie') {
        for (const s of shows) {
          if (q && !s.toLowerCase().includes(q)) continue;
          result.push({ title: s, type: 'show', converted: converted.titles[s] || 0 });
        }
      }
      jsonRes(res, { items: result, totalConverted: converted.total });
    } catch (e) { jsonRes(res, { error: e.message }); }
    return;
  }

  // API: probe a title (get file details)
  if (url === '/api/probe') {
    const title = qs.get('title');
    const type = qs.get('type');
    if (!title) { jsonRes(res, { error: 'missing title' }); return; }
    const rel = type === 'movie' ? `movies/${title}` : `tv shows/${title}`;
    try {
      const raw = ssh(`bash ${JOB}/probe.sh ${TMEDIA} '${rel.replace(/'/g, "'\\''")}'`);
      const haveLines = new Set();
      try { fs.readFileSync(HAVE,'utf8').split('\n').forEach(l => haveLines.add(l)); } catch {}
      const files = raw.split('\n').filter(Boolean).map(line => {
        const [t, vc, ac, h, src, dur, sz] = line.split('|');
        const srcRel = src.replace(/^\/data\//, '');
        let checkPath;
        if (srcRel.startsWith('movies/')) checkPath = `movies/${title}/${title}.mp4`;
        else checkPath = srcRel.replace(/\.[^.]+$/, '.mp4').replace(/: /g, ' - ').replace(/[:\*\?"<>|]/g, '-');
        return {
          title: t, codec: vc, audio: ac, height: h,
          path: src, durationMs: parseInt(dur)||0, sizeBytes: parseInt(sz)||0,
          converted: haveLines.has(checkPath), queueLine: line
        };
      });
      const totalSize = files.reduce((a,f) => a + f.sizeBytes, 0);
      const totalDur = files.reduce((a,f) => a + f.durationMs, 0);
      const pending = files.filter(f => !f.converted);
      jsonRes(res, { title, type, files, totalSize, totalDur, pendingCount: pending.length, convertedCount: files.length - pending.length });
    } catch (e) { jsonRes(res, { error: e.message }); }
    return;
  }

  // API: add to queue
  if (url === '/api/queue' && req.method === 'POST') {
    let body = '';
    req.on('data', c => body += c);
    req.on('end', () => {
      try {
        const { lines } = JSON.parse(body);
        if (!lines || !lines.length) { jsonRes(res, { error: 'no lines' }); return; }
        const data = lines.join('\n') + '\n';
        execSync(`echo '${data.replace(/'/g, "'\\''")}' | ssh ${TOWER} 'cat >> ${JOB}/queue.txt'`, {timeout:10000});
        const qSize = ssh(`wc -l < ${JOB}/queue.txt`);
        jsonRes(res, { queued: lines.length, queueTotal: parseInt(qSize) });
      } catch (e) { jsonRes(res, { error: e.message }); }
    });
    return;
  }

  // API: pipeline status
  if (url === '/api/status') {
    try {
      const queueCount = parseInt(ssh(`wc -l < ${JOB}/queue.txt 2>/dev/null || echo 0`));
      const doneCount = parseInt(ssh(`wc -l < ${JOB}/done.txt 2>/dev/null || echo 0`));
      const failCount = parseInt(ssh(`wc -l < ${JOB}/failed.txt 2>/dev/null || echo 0`));
      const towerDone = ssh(`[ -f ${JOB}/tower.finished ] && echo yes || echo no`) === 'yes';
      const converted = getConverted();
      let recentLog = [];
      try { recentLog = fs.readFileSync(path.join(MEDIA,'_state','pc.log'),'utf8').split('\n').filter(Boolean).slice(-8); } catch {}
      jsonRes(res, { queueCount, doneCount, failCount, towerDone, totalOnPC: converted.total, recentLog });
    } catch (e) { jsonRes(res, { error: e.message }); }
    return;
  }

  // API: start live transcode on tower (HLS → H.264 MP4 stream via NVENC)
  if (url === '/api/live/start' && req.method === 'POST') {
    let body = '';
    req.on('data', c => body += c);
    req.on('end', () => {
      try {
        const { url: streamUrl, streamId } = JSON.parse(body);
        if (!streamUrl) { jsonRes(res, { error: 'missing url' }); return; }
        const port = 9090;
        // Kill any existing live transcode
        try { ssh("docker rm -f tesla_live 2>/dev/null"); } catch {}
        // Start ffmpeg in a container: pull HLS, transcode to H.264 via NVENC, serve as HTTP MP4 stream
        const cmd = [
          "docker run -d --rm --name tesla_live",
          "--runtime=nvidia -e NVIDIA_VISIBLE_DEVICES=0 -e NVIDIA_DRIVER_CAPABILITIES=all",
          `-p ${port}:${port}`,
          "lscr.io/linuxserver/ffmpeg:latest",
          `-hwaccel cuda -hwaccel_output_format cuda`,
          `-reconnect 1 -reconnect_streamed 1 -reconnect_delay_max 5`,
          `-i "${streamUrl}"`,
          `-vf "scale_cuda=w=1280:h=-2:format=nv12"`,
          `-c:v h264_nvenc -preset p4 -tune ll -b:v 3M -maxrate 4M -bufsize 8M`,
          `-c:a aac -b:a 128k -ac 2`,
          `-f mp4 -movflags +frag_keyframe+empty_moov+default_base_moof`,
          `-listen 1 http://0.0.0.0:${port}/live.mp4`
        ].join(' ');
        ssh(cmd);
        // Give it a moment to start
        setTimeout(() => {
          jsonRes(res, { playUrl: `http://${CONF.TOWER_LAN_IP}:${port}/live.mp4`, streamId });
        }, 2000);
      } catch (e) { jsonRes(res, { error: e.message }); }
    });
    return;
  }

  // API: keepalive for live stream (Tesla pings every 30s)
  if (url === '/api/live/keepalive') {
    // Just acknowledge — the stream stays alive as long as the client is consuming
    jsonRes(res, { ok: true, ts: Date.now() });
    return;
  }

  // API: Tesla updates toggle (dev stand-in; the router's /usr/libexec/tesla-api is the real one)
  if (url === '/api/updates') {
    if (req.method === 'POST') updatesAllowed = qs.get('allowed') === '1';
    jsonRes(res, { allowed: updatesAllowed, domains: 0 });
    return;
  }

  // API: stop live transcode
  if (url === '/api/live/stop' && req.method === 'POST') {
    try { ssh("docker rm -f tesla_live 2>/dev/null"); } catch {}
    jsonRes(res, { stopped: true });
    return;
  }

  // Static files
  let filePath;
  if (url.startsWith('/media/')) {
    filePath = path.join(MEDIA, url.slice(7));
  } else {
    filePath = path.join(WEBAPP, url === '/' ? 'index.html' : url);
  }
  const ext = path.extname(filePath).toLowerCase();
  const mime = MIME[ext] || 'application/octet-stream';

  fs.stat(filePath, (err, stat) => {
    if (err) { res.writeHead(404); res.end('Not found'); return; }
    const range = req.headers.range;
    if (range && ext === '.mp4') {
      const parts = range.replace(/bytes=/, '').split('-');
      const start = parseInt(parts[0], 10);
      const end = parts[1] ? parseInt(parts[1], 10) : Math.min(start + 5*1024*1024, stat.size - 1);
      res.writeHead(206, {'Content-Range':`bytes ${start}-${end}/${stat.size}`,'Accept-Ranges':'bytes','Content-Length':end-start+1,'Content-Type':mime});
      fs.createReadStream(filePath, {start, end}).pipe(res);
    } else {
      res.writeHead(200, {'Content-Type':mime,'Content-Length':stat.size,'Accept-Ranges':'bytes'});
      fs.createReadStream(filePath).pipe(res);
    }
  });
}).listen(process.env.PORT || 8080, () => console.log('Tesla Theater on http://localhost:' + (process.env.PORT || 8080)));
