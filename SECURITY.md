# Security

## The threat model in one paragraph

Tesflix runs on networks you control: the car router's own Wi-Fi, your home LAN and your Tailscale tailnet.
**The web apps have no login.** Anyone who joins the car router's Wi-Fi can browse and play the library and
make requests. Use a strong Wi-Fi password and don't expose the router's web ports to the internet.

## What Tesflix does to protect you

- The router's key to the server is locked to one forced command (the request API), limited by `from=` to your tailnet and home LAN, with no port forwarding, agent forwarding or terminal.
- The router checks the server's pinned SSH host key on every connection. The direct home-LAN path is only used when the Wi-Fi name, gateway MAC, server MAC and that host key all match; otherwise traffic goes over Tailscale.
- Requests from the browser are POSTs that need a custom header, so another website can't submit them.
- The SSD is mounted read-only except while a delivery is being copied.
- Personal settings and tokens live only in `tesflix.conf` (git-ignored); on the router, the Readeck token file is readable by root only.

## Known limitations

- Anyone on the car Wi-Fi is trusted, as above.
- The home-page cards link to third-party sites (live streams, Plex); those are outside Tesflix.

## Reporting a vulnerability

Please use GitHub's **private vulnerability reporting** (Security tab → *Report a vulnerability*) rather than a
public issue. Include steps to reproduce and the commit. You'll get a response as soon as possible.
