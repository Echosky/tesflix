# Changelog

## 1.0.0 (2026-12-12)

First public release.

**Car**
- Netflix-style library for the Tesla browser: featured title, genres, rows, search, show pages.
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
