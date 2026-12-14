# Changelog

## 1.1.0 (2026-12-14)

**Car**
- `http://tesflix.lan/`: the Tesla browser refuses private addresses, so the router answers on a name that
  points to a non-private address (240.3.3.4) and redirects it to itself.
- Plex and Readeck cards open through the router (ports 32400 and 7999), at home and away.
- Chrome button below the cards: an address box (open a page, or add it) and your own favorites list,
  with drag to reorder and swipe left to remove.
- GO FULLSCREEN: opens the home page through YouTube's redirect, which hides the car's address bar.

**Router**
- netui is the landing page when installed, with Tesflix and Travel buttons; router-fix.sh re-adds them after netui updates.
- Topologifi and the Flux Topology page are removed (netui has a topology view).
- Settings > Travel in netui: the travel controls (saved networks, scan and join, sign-in page check, MAC borrowing,
  options) as a netui page, using netui's own sign-in. router-fix.sh no longer resets the phone-avoidance option.

## 1.0.0 (2026-12-12)

First public release.

**Car**
- Library for the Tesla browser: featured title, genres, rows, search, show pages.
- Touch player: tap for controls, ±10 s, swipe for brightness and volume, speed, subtitles and audio tracks, episodes, next episode, resume.
- Request page: any series, season, episode or movie on the server; urgent or daily batch; phone data per request.
- Home page with cards for Tesflix, Plex, live streams and your own links.

**Router (OpenWrt 25.12)**
- nginx with byte ranges; SSD mounted read-only; SSD attached at boot even when the USB quirk loads late.
- Request relay to the server over a forced-command SSH key; deliveries over Wi-Fi only unless allowed.
- Library updates as diffs against a cached copy, small enough for phone data.
- Uplink switching: Ethernet (e.g. Starlink) first when it reaches the internet, then Wi-Fi; 3-strike health checks.
- Direct path to the server on the home LAN, only after the Wi-Fi name, gateway MAC, server MAC and server host key all match.
- Flux pages: Travel (hotel Wi-Fi, MAC cloning, phone-hotspot priority), Topology, Tesla Home.
- Ad-block list refreshes that skip phone data.

**Server (Unraid)**
- NVENC conversion in `lscr.io/linuxserver/ffmpeg`, one worker per GPU, optional GPU hand-off.
- Request queue, versioned catalogue built from Sonarr and Radarr.

**Project**
- Demo library with invented titles, demo server, screenshot and animation capture.
- English edition (`eng`) and Russian edition (`rus`). MIT licence.
