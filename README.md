# Tesflix

A Netflix-style media library for the Tesla browser, served from a small travel router in the car,
with a home page of car apps and an Unraid side that converts media for it on NVIDIA GPUs.

- **Tesflix** (`webapp/index.html`): browse and play what's on the car's SSD. A touch player
  (tap for controls, ±10 s, brightness and volume swipes, speed, episodes, subtitles, next episode)
  that remembers where you stopped.
- **Requests** (`webapp/request.js`): pick a series, season, episode or movie from the server's whole
  library. *Urgent* starts converting at once; *regular* goes into a daily batch. Finished files are
  copied to the car over Wi-Fi (or phone data, if you allow it per request).
- **Home page** (`webapp/home.html`): cards for Tesflix, Plex, live streams and your own links.
- **Router** (OpenWrt 25.12, tested on a GL.iNet GL-MT3000): nginx with byte ranges for video
  seeking, the request relay, a Flux "Travel" page (hotel Wi-Fi, MAC cloning, phone-hotspot
  priority) and ad-block list refreshes that skip metered phone data.
- **Server** (Unraid): NVENC conversion in `lscr.io/linuxserver/ffmpeg`, a request queue with an
  optional GPU hand-off (pause another GPU job while converting, resume it afterwards).

## Layout

| Path | Runs on | What |
|---|---|---|
| `tesflix.conf.example` | — | every site-specific setting; copy to `tesflix.conf` |
| `deploy-router.sh`, `router-fix.sh`, `router/` | PC → router | install/update the car router |
| `deploy-tower.sh`, `tower/` | PC → server | request queue, catalogue, GPU scheduler (cron every minute) |
| `run.sh`, `worker.sh`, `pop.sh`, `probe.sh`, `common.sh` | server | batch conversion pipeline |
| `add.ps1`, `pc.sh`, `meta.py`, `webapp/server.js` | PC | queue titles, PC-side encoding, metadata, local test server |
| `webapp/` | router | the web apps |

## Setup

1. **Settings.** `cp tesflix.conf.example tesflix.conf` and fill it in: server and router addresses,
   media paths, Sonarr/Radarr databases and home-page links.
   `tesflix.conf` is in `.gitignore`; nothing personal lives anywhere else.
2. **SSH.** Add `Host` entries for the server and router (names as in `TOWER_SSH`, `ROUTER_SSH`,
   `ROUTER_TS_SSH`) to `~/.ssh/config`, with key login.
3. **Server:** `bash deploy-tower.sh`.
4. **Router:** format the car SSD as ext4 labelled `TESLA`, then `bash deploy-router.sh <router-ssh-host>`.
   It copies the settings, the web apps and `router-fix.sh`, which configures the router.
5. **Router → server key** (for requests). On the router: `dropbearkey -t ed25519 -f /etc/tesla/tower_key`,
   and add its public key to the server's `/root/.ssh/authorized_keys`, locked to the request API:

   ```
   command="bash /boot/config/tesla-req/req.sh api",from="100.64.0.0/10",no-port-forwarding,no-X11-forwarding,no-agent-forwarding,no-pty ssh-ed25519 AAAA... car-router
   ```

   Then pin the server's host key in the router's `/root/.ssh/known_hosts` (keyed by `TOWER_TS_IP`).

## Notes

- Logos for the home-page cards (`plex.jpg`, `bloomberg.png`, `readeck.png`) are not included; drop your own into
  `webapp/` and the deploy copies whichever exist. Cards whose address is empty in `tesflix.conf`
  are hidden.
- The SSD is mounted read-only in the car so power cuts can't corrupt it; delivery remounts it
  read-write only while copying.
