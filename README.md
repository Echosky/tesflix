<div align="center">

<img src="docs/hero.png" alt="Tesflix: a media library for the Tesla browser" width="100%">

# Tesflix

**Your own movies and shows in the car, even where there's no signal.**

Tesflix is a media library for the Tesla browser. A small travel router in the car serves it<br>
from a USB SSD, and your Unraid server at home converts and delivers whatever you request from the road.

[![CI](https://github.com/Echosky/tesflix/actions/workflows/ci.yml/badge.svg)](https://github.com/Echosky/tesflix/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-e50914.svg)](LICENSE)
![OpenWrt 25.12](https://img.shields.io/badge/OpenWrt-25.12-00b5e2.svg)
![Unraid](https://img.shields.io/badge/server-Unraid-f15a2c.svg)
![NVENC](https://img.shields.io/badge/encode-NVIDIA%20NVENC-76b900.svg)
![Frameworks: none](https://img.shields.io/badge/frameworks-none-1f9254.svg)

[Try the demo](#try-it-without-a-car) · [Screenshots](#screenshots) · [Features](#features) · [How it works](#how-it-works) · [Setup](#setup) · [FAQ](#faq) · [Русская версия](https://github.com/Echosky/tesflix/tree/rus)

</div>

---

## Why Tesflix

The Tesla screen is a good place to watch something while you charge or wait, but the car's own
apps all stream. On a road trip that means no signal, hotel Wi-Fi, or your phone's data.

Tesflix keeps the library *in the car*:

- **Plays offline.** Videos sit on an SSD plugged into a travel router; the car's browser plays them over the router's Wi-Fi. No signal needed.
- **Made for the car screen.** Big touch targets, a player built for a 15-inch touchscreen, and it remembers where you stopped.
- **Request from anywhere.** Browse your *whole* server library from the car, tap *Request*, and the server converts it and copies it over next time the car is on Wi-Fi.
- **Careful with phone data.** Nothing big moves over your hotspot unless you say so for that request.
- **Plain parts.** Shell scripts, nginx, one HTML page per app and plain JavaScript. No framework, no database, no build step.

## Screenshots

<table>
<tr>
<td width="50%"><img src="docs/en/tesflix.png" alt="Library"><br><sub><b>Library.</b> Featured title, genres, rows of movies and shows.</sub></td>
<td width="50%"><img src="docs/en/show.png" alt="Show page"><br><sub><b>Show page.</b> Seasons, episodes, what you've watched.</sub></td>
</tr>
<tr>
<td><img src="docs/en/player.png" alt="Player"><br><sub><b>Player.</b> Tap for controls, ±10 s, swipe for brightness and volume.</sub></td>
<td><img src="docs/en/player-episodes.png" alt="Episodes in the player"><br><sub><b>Episodes</b> without leaving the player.</sub></td>
</tr>
<tr>
<td><img src="docs/en/request.png" alt="Request"><br><sub><b>Request.</b> Anything on the server: urgent now, or in the daily batch.</sub></td>
<td><img src="docs/en/home.png" alt="Home page"><br><sub><b>Home page.</b> Car apps, live streams and your own links.</sub></td>
</tr>
</table>

<div align="center"><img src="docs/en/tesflix-scroll.gif" alt="Scrolling through Tesflix" width="80%"></div>

<sub>Every title, description and picture here comes from the demo library and is invented.</sub>

## Try it without a car

```sh
pip install pillow                 # ffmpeg is optional (sample video for the player)
python demo/make_demo.py en        # invented library, artwork and catalogue in demo/site-en/
python demo/serve.py en            # http://localhost:8080/
```

Open it in any browser; a window about the size of the car screen (1280 × 800) looks most like the real thing.
`node demo/capture.mjs en 8080` retakes the screenshots and the animation (needs Edge or Chrome).

## Features

<table>
<tr><td width="50%" valign="top">

### 🎬 Watch
- Library: featured title, genre filters, rows, search
- Touch player for the car: tap for controls, ±10 s, speed, subtitles and audio tracks
- Swipe up and down for brightness and volume
- Episode list and *Next episode* inside the player
- Remembers where you stopped, per title and episode

</td><td width="50%" valign="top">

### 📥 Request
- Browse the server's whole library (Sonarr and Radarr), not only what's in the car
- Pick a series, season, episode or movie
- *Urgent*: converts now. *Regular*: daily batch
- *Use phone data* per request, off by default
- Library updates arrive as small diffs, cached on the router

</td></tr>
<tr><td valign="top">

### 🖥️ Server (Unraid)
- NVENC conversion in `lscr.io/linuxserver/ffmpeg`, one worker per GPU
- Optional GPU hand-off: pause another GPU job while converting, resume it after
- Request queue over a locked-down SSH key: the car can only call the request API
- Catalogue versioning, so the car downloads only what changed

</td><td valign="top">

### 📡 Router (OpenWrt)
- nginx with byte ranges for instant seeking
- SSD mounted read-only, so pulling power can't corrupt it
- Picks its uplink by itself: Ethernet (e.g. Starlink), home Wi-Fi, phone hotspot, hotel
- Talks to the server directly on the home LAN, after proving it's home; Tailscale everywhere else
- Ad-block list refreshes that skip phone data
- Settings > Travel inside netui: hotel/phone Wi-Fi, sign-in page check, MAC borrowing
- Answers as `tesflix.lan`, because the Tesla browser refuses private addresses like `192.168.8.1`
- Plex and Readeck from the server, passed through the router so the car can open them

</td></tr>
<tr><td valign="top">

### 🏠 Home page
- Cards for Tesflix, Plex, live streams and your own links
- Cards with no address in the settings are hidden
- Chrome button: an address box and your own favorites (drag to reorder, swipe left to remove)
- GO FULLSCREEN: reopens the page without the car's address bar

</td><td valign="top">

### 🔧 Simple to run
- One settings file, `tesflix.conf`; nothing personal anywhere else
- Two deploy scripts: one for the router, one for the server
- English edition on `eng`, Russian on `rus`

</td></tr>
</table>

## How it works

```
 ┌───────────── car ─────────────┐                        ┌────────── home ──────────┐
 │ Tesla browser                 │                        │ Unraid server            │
 │   │  Wi-Fi                    │   home Wi-Fi (direct)  │  request queue           │
 │   ▼                           │ ─────────────────────► │  NVENC conversion        │
 │ travel router (OpenWrt)       │   or Tailscale away    │  catalogue + diffs       │
 │   nginx ── USB SSD (videos)   │ ◄───────────────────── │  Sonarr / Radarr data    │
 │   request relay, uplinks      │   finished videos      │                          │
 └───────────────────────────────┘                        └──────────────────────────┘
```

1. In the car you browse the library on the SSD and play it; nothing leaves the router.
2. *Request* goes from the router to the server's request API over SSH (a key that can do nothing else).
3. The server converts the title for the car's browser (H.264/AAC MP4) on the GPU.
4. Every few minutes the router asks what's ready and copies it to the SSD, over Wi-Fi only unless you allowed phone data. Interrupted copies resume.

## Setup

You need a Tesla, an OpenWrt travel router with USB (tested on a GL.iNet GL-MT3000 running OpenWrt 25.12),
a USB SSD, and an Unraid server with an NVIDIA GPU. Tailscale on both is recommended for requests from the road.

1. **Settings.** `cp tesflix.conf.example tesflix.conf` and fill it in: server and router addresses,
   media paths, Sonarr/Radarr databases and home-page links. `tesflix.conf` is in `.gitignore`.
2. **SSH.** Add `Host` entries for the server and router (names as in `TOWER_SSH`, `ROUTER_SSH`,
   `ROUTER_TS_SSH`) to `~/.ssh/config`, with key login.
3. **Server:** `bash deploy-tower.sh`.
4. **Router:** format the SSD as ext4 labelled `TESLA`, then `bash deploy-router.sh <router-ssh-host>`.
   It copies the settings, the web apps and `router-fix.sh`, which configures the router.
5. **Router → server key** (for requests). On the router: `dropbearkey -t ed25519 -f /etc/tesla/tower_key`,
   and add its public key to the server's `/root/.ssh/authorized_keys`, locked to the request API
   (use your Tailscale range and your home LAN):

   ```
   command="bash /boot/config/tesla-req/req.sh api",from="100.64.0.0/10,192.168.1.0/24",no-port-forwarding,no-X11-forwarding,no-agent-forwarding,no-pty ssh-ed25519 AAAA... car-router
   ```

   Then pin the server's host key in the router's `/root/.ssh/known_hosts` (keyed by `TOWER_TS_IP`);
   `router-fix.sh` copies it for the home-LAN address.
6. **Optional: direct home path.** Fill in `HOME_WIFI_SSID`, `HOME_GATEWAY_MAC` and `TOWER_LAN_MAC`.
   On home Wi-Fi the router then skips Tailscale, but only when the Wi-Fi name, both MACs and the
   server's host key all match. `tesla-req home` on the router shows the verdict.
7. **In the car:** join the router's Wi-Fi and open `http://tesflix.lan/` (type the `http://`), then bookmark it.

## FAQ

<details><summary><b>Does the car need internet to play?</b></summary>

No. The car joins the router's Wi-Fi and plays from the SSD. Internet is only needed to request and
receive new titles.
</details>

<details><summary><b>Will it eat my phone data?</b></summary>

Videos are only copied over Wi-Fi or Ethernet unless you tick *Use phone data* on that request. Library
updates are small diffs. The router recognises a phone hotspot by name or by the iPhone hotspot's addresses.
</details>

<details><summary><b>Why convert at all?</b></summary>

The Tesla browser plays H.264 video with AAC audio in MP4 reliably; many files on a media server
(HEVC, DTS, MKV) won't play in it. NVENC makes the conversion fast and leaves the CPU free.
</details>

<details><summary><b>Can I use another router or server?</b></summary>

The router side is plain OpenWrt (nginx, travelmate, ucode), so other OpenWrt routers with USB should work.
The server side is shell scripts and Docker; it's written for Unraid paths but not tied to Unraid otherwise.
</details>

<details><summary><b>Why tesflix.lan and not the router's address?</b></summary>

The Tesla browser won't open private addresses (`192.168.x.x`, `10.x.x.x`, `172.16–31.x.x`); the request never
leaves the car. The router's DNS answers `tesflix.lan` with `240.3.3.4`, which isn't private, and the router
redirects that address to itself. Plex and Readeck links on the home page go through the router the same way.
</details>

<details><summary><b>How does GO FULLSCREEN work?</b></summary>

It opens the home page through YouTube's redirect page; tap *Go to site* there and the car shows the page
without its address bar. It needs internet. The Chrome button below the cards stands in for the address bar.
</details>

<details><summary><b>What about Starlink?</b></summary>

Plug it into the router's WAN port. The router prefers Ethernet whenever it reaches the internet and falls
back to Wi-Fi (home or phone) within about 30 seconds when it doesn't. `tesla-wan status` shows the choice.
</details>

## Project layout

| Path | Runs on | What |
|---|---|---|
| `tesflix.conf.example` | — | every site-specific setting; copy to `tesflix.conf` |
| `deploy-router.sh`, `router-fix.sh`, `router/` | PC → router | install/update the car router |
| `deploy-tower.sh`, `tower/` | PC → server | request queue, catalogue, GPU scheduler (cron every minute) |
| `run.sh`, `worker.sh`, `pop.sh`, `probe.sh`, `common.sh` | server | batch conversion pipeline |
| `add.ps1`, `pc.sh`, `meta.py`, `webapp/server.js` | PC | queue titles, PC-side encoding, metadata, local test server |
| `webapp/` | router | the web apps |
| `demo/` | PC | demo library, demo server, screenshot capture |
| `i18n/ru.py` | — | turns the English pages into the Russian edition |

## Notes

- Logos for the home-page cards (`plex.jpg`, `bloomberg.png`, `readeck.png`) are not included; drop your own into
  `webapp/` and the deploy copies whichever exist.
- The code is also on [GitFlic](https://gitflic.ru/project/dreamland/homepage_car).

## Contributing

Issues and pull requests are welcome; see [CONTRIBUTING.md](CONTRIBUTING.md). For security problems, see [SECURITY.md](SECURITY.md).
Changes are listed in [CHANGELOG.md](CHANGELOG.md).

## Credits and licence

Built with [Claude Code](https://claude.com/claude-code) (Anthropic's AI coding assistant): I designed and tested
it on my own server, router and car; Claude wrote most of the code. MIT licence, see [LICENSE](LICENSE).
Not affiliated with Tesla, Plex, Starlink or Unraid.
