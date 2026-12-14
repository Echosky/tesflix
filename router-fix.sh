#!/bin/sh
# Site settings (tower address etc.): deploy-router.sh copies tesflix.conf to /etc/tesla first.
. /etc/tesla/tesflix.conf || { echo "missing /etc/tesla/tesflix.conf"; exit 1; }
# Car router (GL-MT3000) on plain OpenWrt 25.12. Safe to re-run; deploy-router.sh pipes it to the router.
# The GL.iNet firmware version of this script is router-fix-gl.sh (kept for reference only).
# Wi-Fi, hotspot and Tailscale identity are restored once by router-restore.sh, not here.

# ---------- SSD: mount read-only (survives power cuts), link into the webapp, rebuild the library ----------
cat > /usr/bin/tesla-mount <<'EOF'
#!/bin/sh
DEV=$(blkid | grep 'LABEL="TESLA"' | cut -d: -f1 | head -1)
[ -n "$DEV" ] || { logger -t tesla "TESLA drive not found"; exit 1; }
MP=$(awk -v d="$DEV" '$1==d{print $2; exit}' /proc/mounts)
if [ -z "$MP" ]; then
  mkdir -p /mnt/usb
  mount -t ext4 -o ro,noatime "$DEV" /mnt/usb || exit 1
  MP=/mnt/usb
fi
ln -sfn "$MP" /www/tesla/media
logger -t tesla "media -> $MP, scanning"
sh /www/tesla/scan.sh "$MP" > /tmp/library.json.$$ 2>/dev/null && mv /tmp/library.json.$$ /www/tesla/library.json
logger -t tesla "library.json $(wc -c < /www/tesla/library.json) bytes"
EOF
chmod +x /usr/bin/tesla-mount
mkdir -p /etc/hotplug.d/block
cat > /etc/hotplug.d/block/90-tesla <<'EOF'
[ "$ACTION" = "add" ] && case "$DEVNAME" in sd*[0-9]) sleep 3; /usr/bin/tesla-mount & ;; esac
EOF
# The SSD's JMicron enclosure (152d:0576) offers UAS, so usb-storage leaves it for the uas driver, which this
# image doesn't have: nothing attaches. Tell usb-storage to take it (plain bulk-only transport).
echo 'usb-storage quirks=152d:0576:u' > /etc/modules.d/usb-storage
# That file isn't enough on its own: preinit loads usb-storage from the read-only image (no quirk) before
# the overlay is mounted, and the SSD enumerates at that moment and is skipped for good. So at boot (and now)
# set the quirk at runtime and attach any USB disk that no driver took; hotplug then mounts it.
cat > /usr/bin/tesla-usbfix <<'EOF'
#!/bin/sh
Q=/sys/module/usb_storage/parameters/quirks
grep -q 152d:0576 $Q 2>/dev/null || echo 152d:0576:u > $Q
for i in /sys/bus/usb/devices/*:*; do
  [ "$(cat $i/bInterfaceClass 2>/dev/null)" = 08 ] && [ ! -e $i/driver ] || continue
  echo "${i##*/}" > /sys/bus/usb/drivers/usb-storage/bind 2>/dev/null && logger -t tesla "attached USB disk ${i##*/}"
done
EOF
chmod +x /usr/bin/tesla-usbfix
grep -q tesla-usbfix /etc/rc.local || sed -i 's#^exit 0#/usr/bin/tesla-usbfix\nexit 0#' /etc/rc.local
/usr/bin/tesla-usbfix
# fstools would otherwise auto-mount the SSD read-write under /mnt/sda1
uci -q set fstab.@global[0].anon_mount='0' && uci commit fstab

# ---------- Tesla software-update blocking ----------
# /etc/tesla/update-domains.txt: one hostname per line, learned from /tmp/dns-queries.log
mkdir -p /etc/tesla
[ -f /etc/tesla/updates-allowed ] || echo 0 > /etc/tesla/updates-allowed
touch /etc/tesla/update-domains.txt
uci set dhcp.@dnsmasq[0].confdir='/tmp/dnsmasq.d'
cat > /usr/bin/tesla-updates-apply <<'EOF'
#!/bin/sh
DIR=$(uci -q get dhcp.@dnsmasq[0].confdir || echo /tmp/dnsmasq.d)
mkdir -p "$DIR"
if [ "$(cat /etc/tesla/updates-allowed 2>/dev/null)" = 1 ]; then
  rm -f "$DIR/tesla-updates.conf"
else
  grep -E '^[A-Za-z0-9.-]+$' /etc/tesla/update-domains.txt 2>/dev/null | sed 's|.*|address=/&/|' > "$DIR/tesla-updates.conf"
fi
/etc/init.d/dnsmasq restart >/dev/null 2>&1
EOF
chmod +x /usr/bin/tesla-updates-apply

# Log DNS lookups so the Tesla's update servers can be identified; capped at ~2 MB
uci set dhcp.@dnsmasq[0].logqueries='1'
uci set dhcp.@dnsmasq[0].logfacility='/tmp/dns-queries.log'
uci commit dhcp
grep -q dns-queries /etc/crontabs/root 2>/dev/null || \
  echo '*/15 * * * * f=/tmp/dns-queries.log; [ $(wc -c < $f 2>/dev/null || echo 0) -gt 2000000 ] && tail -n 8000 $f > $f.1 && mv $f.1 $f' >> /etc/crontabs/root

# ---------- Small CGI scripts, run by a second uhttpd on 127.0.0.1:8099 (OpenWrt 25.12 has no fcgiwrap) ----------
# nginx is the only way in, and it checks the X-Tesla-Home header before passing on a POST to /api/updates.
mkdir -p /www/tesla-cgi/cgi-bin
cat > /www/tesla-cgi/cgi-bin/tesla-api <<'EOF'
#!/bin/sh
printf 'Content-Type: application/json\r\nCache-Control: no-store\r\n\r\n'
if [ "$REQUEST_METHOD" = POST ]; then
  case "$QUERY_STRING" in
    *allowed=1*) echo 1 > /etc/tesla/updates-allowed ;;
    *allowed=0*) echo 0 > /etc/tesla/updates-allowed ;;
  esac
  /usr/bin/tesla-updates-apply
fi
n=$(grep -cE '^[A-Za-z0-9.-]+$' /etc/tesla/update-domains.txt 2>/dev/null); n=${n:-0}
[ "$(cat /etc/tesla/updates-allowed 2>/dev/null)" = 1 ] && a=true || a=false
printf '{"allowed":%s,"domains":%s}\n' "$a" "$n"
EOF

chmod +x /www/tesla-cgi/cgi-bin/*
# Tesflix requests relay (deploy-router.sh copies it): every 5 min send waiting requests and copy finished files
if [ -f /www/tesla-cgi/cgi-bin/tesla-req ]; then
  chmod 755 /www/tesla-cgi/cgi-bin/tesla-req; ln -sf /www/tesla-cgi/cgi-bin/tesla-req /usr/bin/tesla-req
  grep -q 'tesla-req sync' /etc/crontabs/root 2>/dev/null || echo '*/5 * * * * /usr/bin/tesla-req sync' >> /etc/crontabs/root
  # Uplink switcher: Ethernet WAN (e.g. Starlink) first whenever it reaches the internet, else the Wi-Fi uplink.
  # netifd's own default routes: wan 10, trm_wwan 20; tesla-wan adds the chosen one at metric 1.
  [ "$(uci -q get network.wan.metric)" = 10 ] || { uci set network.wan.metric=10; uci set network.wan6.metric=10; uci commit network; ubus call network reload; }
  if [ -x /usr/bin/tesla-wan ]; then
    cat > /etc/init.d/tesla-wan <<'EOF'
#!/bin/sh /etc/rc.common
START=99
USE_PROCD=1
start_service() { procd_open_instance; procd_set_param command /usr/bin/tesla-wan; procd_set_param respawn; procd_close_instance; }
EOF
    chmod 755 /etc/init.d/tesla-wan; /etc/init.d/tesla-wan enable; /etc/init.d/tesla-wan restart
  fi
  # Home-LAN shortcut to the tower: tesla-req adds a route rule for TOWER_LAN_IP only after proving the car is
  # home (Wi-Fi name, gateway MAC, tower MAC, host key), and removes it otherwise. Re-check on every uplink change.
  uci -q delete network.lan_first && { uci commit network; ubus call network reload; }   # old always-on rule
  mkdir -p /etc/hotplug.d/iface
  cat > /etc/hotplug.d/iface/90-tesla-home <<'EOF'
[ "$INTERFACE" = trm_wwan ] || exit 0
case "$ACTION" in ifup|ifdown|ifupdate) ( sleep 3; /usr/bin/tesla-req home ) >/dev/null 2>&1 & ;; esac
EOF
  # home-LAN shortcut to the tower (tesla-req pick_host): pin the LAN address to the same host key
  # already trusted for the Tailscale address
  KH=/root/.ssh/known_hosts
  if [ -n "${TOWER_LAN_IP:-}" ] && [ -n "${TOWER_TS_IP:-}" ] && [ -f $KH ] && ! grep -q "^$TOWER_LAN_IP " $KH; then
    grep "^$TOWER_TS_IP " $KH | sed "s/^$TOWER_TS_IP /$TOWER_LAN_IP /" >> $KH
  fi
fi
/etc/init.d/cron enable; /etc/init.d/cron restart

uci -q delete uhttpd.tesla
uci set uhttpd.tesla=uhttpd
uci add_list uhttpd.tesla.listen_http='127.0.0.1:8099'
uci set uhttpd.tesla.home='/www/tesla-cgi'
uci set uhttpd.tesla.cgi_prefix='/cgi-bin'
uci set uhttpd.tesla.script_timeout='90'
uci set uhttpd.tesla.max_requests='4'
uci set uhttpd.tesla.no_dirlists='1'
uci commit uhttpd
/etc/init.d/uhttpd restart

# ---------- nginx: webapp on :8080 (uhttpd has no byte ranges, which video seeking needs) ----------
uci set nginx.global.uci_enable='false' && uci commit nginx
mkdir -p /etc/nginx/conf.d
cat > /etc/nginx/nginx.conf <<'EOF'
user nobody nogroup;
worker_processes 1;
pid /var/run/nginx.pid;
error_log syslog:server=unix:/dev/log warn;
events { worker_connections 256; }
http {
    include mime.types;
    default_type application/octet-stream;
    access_log off;
    sendfile on;
    tcp_nopush on;
    keepalive_timeout 30;
    server_tokens off;
    gzip on;
    gzip_types application/json application/javascript text/css text/plain image/svg+xml;
    gzip_min_length 1024;
    include conf.d/*.conf;
}
EOF
cat > /etc/nginx/conf.d/tesla.conf <<'EOF'
server {
    listen 8080;
    root /www/tesla;
    index home.html;
    location = /library.json { add_header Cache-Control "no-cache"; }
    location /media/ { add_header Accept-Ranges bytes; }
    location ~* \.vtt$ { default_type text/vtt; }
    location = /api/updates {
        set $guard "";
        if ($request_method = POST) { set $guard "post"; }
        if ($http_x_tesla_home != "1") { set $guard "${guard}-nohdr"; }
        if ($guard = "post-nohdr") { return 403 '{"error":"forbidden"}'; }
        proxy_pass http://127.0.0.1:8099/cgi-bin/tesla-api$is_args$args;
    }
    # Tesflix requests: same header guard on POST, relayed to the tower by the tesla-req CGI
    location = /api/req {
        set $rguard "";
        if ($request_method = POST) { set $rguard "post"; }
        if ($http_x_tesla_home != "1") { set $rguard "${rguard}-nohdr"; }
        if ($rguard = "post-nohdr") { return 403 '{"error":"forbidden"}'; }
        client_max_body_size 256k;
        proxy_read_timeout 60s;
        proxy_pass http://127.0.0.1:8099/cgi-bin/tesla-req$is_args$args;
    }
}
EOF
nginx -t 2>&1 | tail -1
/etc/init.d/nginx enable
/etc/init.d/nginx restart

# ---------- Tailscale: own firewall zone; the car reaches the tower's home LAN through it ----------
if ! uci -q get firewall.tailscale >/dev/null; then
  uci set firewall.tailscale=zone
  uci set firewall.tailscale.name='tailscale'
  uci add_list firewall.tailscale.device='tailscale0'
  uci set firewall.tailscale.input='ACCEPT'
  uci set firewall.tailscale.output='ACCEPT'
  uci set firewall.tailscale.forward='REJECT'
  uci set firewall.tailscale.masq='1'
  uci set firewall.tailscale.mtu_fix='1'
  uci set firewall.lan_tailscale=forwarding
  uci set firewall.lan_tailscale.src='lan'
  uci set firewall.lan_tailscale.dest='tailscale'
  uci commit firewall
  /etc/init.d/firewall reload
fi

# ---------- Hardware flow offloading: established connections bypass the CPU (less heat in the car) ----------
uci set firewall.@defaults[0].flow_offloading='1'
uci set firewall.@defaults[0].flow_offloading_hw='1'
uci commit firewall
/etc/init.d/firewall reload >/dev/null 2>&1

# ---------- Wi-Fi power: car and phone are within a couple of metres ----------
for r in radio0 radio1; do
  [ "$(uci -q get wireless.$r.txpower)" = 10 ] || { uci set wireless.$r.txpower='10'; uci set wireless.$r.country='CA'; CHANGED=1; }
done
[ -n "$CHANGED" ] && { uci commit wireless; wifi reload; }

# ---------- Travel service for Flux (deploy-router.sh copies /usr/libexec/rpcd/tesla.travel) ----------
if [ -f /usr/libexec/rpcd/tesla.travel ]; then
  chmod 755 /usr/libexec/rpcd/tesla.travel
  cat > /usr/share/rpcd/acl.d/tesla-travel.json <<'ACL'
{ "tesla-travel": { "description": "Tesla router travel controls (Flux Travel page)",
  "read": { "ubus": { "tesla.travel": [ "status", "scan" ] } },
  "write": { "ubus": { "tesla.travel": [ "*" ] } } } }
ACL
  /etc/init.d/rpcd reload
fi

# ---------- adblock-lean-plus (installed separately): no list downloads over the phone hotspot ----------
# Its own boot start would re-download every list on every drive; tesla-adblock loads the copy on flash instead.
if [ -x /etc/init.d/adblock-lean ] && [ -x /usr/bin/tesla-adblock ]; then
  C=/etc/adblock-lean/blockset-01.conf
  sed -i 's#^persist_blockset_mode=.*#persist_blockset_mode="managed"#; s#^persist_blockset_dir=.*#persist_blockset_dir="/etc/adblock-lean/persist"#' $C
  mkdir -p /etc/adblock-lean/persist
  /etc/init.d/adblock-lean disable 2>/dev/null
  sed -i '/adblock-lean start/d; /tesla-adblock/d' /etc/crontabs/root
  echo '0 5 * * * /usr/bin/tesla-adblock daily' >> /etc/crontabs/root
  grep -q tesla-adblock /etc/rc.local || sed -i 's#^exit 0#(trap "" HUP; /usr/bin/tesla-adblock boot) >/dev/null 2>\&1 \&\nexit 0#' /etc/rc.local
  /etc/init.d/cron restart
fi

# ---------- cron: busybox logs every job start at error level; only log real failures ----------
uci set system.@system[0].cronloglevel='9'; uci commit system

# ---------- travelmate only uses a saved Wi-Fi uplink if its own config lists it too ----------
# (missing after the OpenWrt migration: the router never joined the phone hotspot)
for sec in $(uci show wireless | sed -n "s/^wireless\.\([^.=]*\)\.network='trm_wwan'$/\1/p"); do
  [ "$(uci -q get wireless.$sec.mode)" = sta ] || continue
  dev=$(uci -q get wireless.$sec.device); ssid=$(uci -q get wireless.$sec.ssid); i=0; found=0
  while uci -q get travelmate.@uplink[$i] >/dev/null; do
    [ "$(uci -q get travelmate.@uplink[$i].device)" = "$dev" ] && [ "$(uci -q get travelmate.@uplink[$i].ssid)" = "$ssid" ] && found=1
    i=$((i + 1))
  done
  if [ $found = 0 ]; then u=$(uci add travelmate uplink); uci set travelmate.$u.device="$dev"; uci set travelmate.$u.ssid="$ssid"; uci set travelmate.$u.enabled=1; fi
done
uci set travelmate.global.trm_debug='0'
[ -n "$(uci changes travelmate)" ] && { uci commit travelmate; /etc/init.d/travelmate restart; }

# ---------- Landing page: netui when installed (with Tesflix/Travel buttons), else Flux ----------
# Prefer saved Wi-Fi over the phone hotspot.
if [ -f /www/netui/index.html ]; then
  # netui upgrades replace index.html, so the button script tag is re-added on every run
  [ -f /www/netui/tesla-bar.js ] && ! grep -q tesla-bar.js /www/netui/index.html && \
    sed -i 's#</body>#  <script src="./tesla-bar.js" defer></script>\n  </body>#' /www/netui/index.html
  echo '<!DOCTYPE html><meta charset="utf-8"><meta http-equiv="refresh" content="0; URL=/netui/"><title>netui</title><a href="/netui/">Open netui</a>' > /www/netui-home.html
  LAND=netui-home.html
elif [ -f /www/flux-home.html ]; then
  LAND=flux-home.html
fi
if [ -n "${LAND:-}" ] && [ "$(uci -q get uhttpd.main.index_page)" != "$LAND" ]; then
  uci set uhttpd.main.index_page="$LAND"; uci commit uhttpd; /etc/init.d/uhttpd reload
fi
# netui's own login (rpcd section "netui") may use Settings > Travel (tesla-bar.js); takes effect at next sign-in
if uci -q get rpcd.netui >/dev/null && [ -f /usr/share/rpcd/acl.d/tesla-travel.json ] && \
   ! uci -q get rpcd.netui.read | grep -qw tesla-travel; then
  for k in read write; do
    v=$(uci -q get rpcd.netui.$k); uci -q delete rpcd.netui.$k
    for g in ${v:-netui} tesla-travel; do uci add_list rpcd.netui.$k="$g"; done
  done
  uci commit rpcd; /etc/init.d/rpcd reload
fi
# Prefer saved Wi-Fi over the phone: set once, then Settings > Travel owns the choice
if [ ! -f /etc/tesla/.proactive-default ]; then
  uci set travelmate.global.trm_proactive='1'; uci commit travelmate; touch /etc/tesla/.proactive-default
fi

# ---------- tesflix.lan: a name the Tesla browser will open ----------
# The car's browser refuses private addresses (192.168.x, 10.x, 172.16-31.x) before sending anything,
# so tesflix.lan resolves to 240.3.3.4 (reserved, not private) and the router redirects that address to itself.
mkdir -p /usr/share/nftables.d/chain-pre/dstnat
cat > /usr/share/nftables.d/chain-pre/dstnat/30-tesla-name.nft <<EOF
ip daddr 240.3.3.4 tcp dport 80 counter dnat ip to ${ROUTER_LAN_IP:-192.168.8.1}:8080 comment "tesla-name"
ip daddr 240.3.3.4 tcp dport { 8080, 32400, 7999 } counter dnat ip to ${ROUTER_LAN_IP:-192.168.8.1} comment "tesla-name"
EOF
nft list chain inet fw4 dstnat 2>/dev/null | grep -q "32400" || /etc/init.d/firewall reload >/dev/null 2>&1
# Plex and Readeck on the tower, proxied so the car opens them as tesflix.lan:32400 / :7999 (home.html
# rewrites the tile links). TOWER_LAN_IP goes direct on home Wi-Fi (rule 5200) and over Tailscale elsewhere.
cat > /etc/nginx/conf.d/tesla-tower.conf <<EOF
map \$http_upgrade \$tower_conn { default upgrade; "" close; }
server {
    listen 32400;
    client_max_body_size 0;
    location / {
        proxy_pass http://$TOWER_LAN_IP:32400;
        proxy_http_version 1.1;
        proxy_set_header Host \$host;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection \$tower_conn;
        proxy_buffering off;
        proxy_connect_timeout 8s;
        proxy_read_timeout 3600s;
    }
}
server {
    listen 7999;
    client_max_body_size 32m;
    location / {
        proxy_pass http://$TOWER_LAN_IP:7999;
        proxy_http_version 1.1;
        proxy_set_header Host \$host;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection \$tower_conn;
        proxy_buffering off;
        proxy_connect_timeout 8s;
        proxy_read_timeout 300s;
    }
}
EOF
nginx -t >/dev/null 2>&1 && /etc/init.d/nginx reload
if ! uci -q get dhcp.@dnsmasq[0].address | grep -q "/tesflix.lan/"; then
  uci add_list dhcp.@dnsmasq[0].address='/tesflix.lan/240.3.3.4'; uci commit dhcp; /etc/init.d/dnsmasq reload
fi

# ---------- Topologifi retired (netui has its own topology page) ----------
apk info -e luci-app-topologifi >/dev/null 2>&1 && apk del luci-app-topologifi >/dev/null 2>&1
rm -rf /www/flux/plugins/topology
[ -f /www/flux/plugins/index.json ] && sed -i '/"id": "topology"/d' /www/flux/plugins/index.json

# ---------- Flux plugins: Travel and Tesla Home (deploy-router.sh copies the scripts) ----------
IDX=/www/flux/plugins/index.json
for p in travel tesla-home; do
  if [ -f "$IDX" ] && [ -f /www/flux/plugins/$p/$p.js ] && ! grep -q "\"$p\"" "$IDX"; then
    sed -i "s#\"plugins\": \\[#\"plugins\": [\\n    { \"id\": \"$p\", \"entry\": \"$p/$p.js\" },#" "$IDX"
  fi
done
# Flux's page policy (default-src 'self') blocks the Tesla Home plugin from framing the car home page on :8080.
# Allow exactly that page's origins (LAN and Tailscale address); re-applied after a Flux update.
if [ -f /www/flux/index.html ] && ! grep -q "frame-src" /www/flux/index.html; then
  FR="http://${ROUTER_LAN_IP:-192.168.8.1}:8080"; TSIP=$(tailscale ip -4 2>/dev/null | head -1)
  [ -n "$TSIP" ] && FR="$FR http://$TSIP:8080"
  sed -i "s#default-src 'self';#default-src 'self'; frame-src 'self' $FR;#" /www/flux/index.html
fi
# Flux loads each plugin as <entry>?v=<v>, so browsers keep an old copy until "v" changes: bump it
# whenever any plugin's content changed since the last run.
if [ -f "$IDX" ]; then
  SUM=$(cat /www/flux/plugins/*/*.js 2>/dev/null | md5sum | cut -c1-32)
  if [ "$SUM" != "$(cat /etc/tesla/flux-plugins.md5 2>/dev/null)" ]; then
    sed -i "s#\"v\": *[0-9]*#\"v\": $(date +%s)#" "$IDX" && echo "$SUM" > /etc/tesla/flux-plugins.md5
  fi
fi

# ---------- Start at boot ----------
cat > /etc/init.d/tesla-webapp <<'EOF'
#!/bin/sh /etc/rc.common
START=99
start() { /usr/bin/tesla-updates-apply; ( /usr/bin/tesla-mount & ); }
EOF
chmod +x /etc/init.d/tesla-webapp
/etc/init.d/tesla-webapp enable
/usr/bin/tesla-updates-apply

echo "== mounting + scanning (can take a minute or two) =="
/usr/bin/tesla-mount
ls -la /www/tesla/media /www/tesla/library.json
echo "== listening =="
netstat -tln | grep -E ':(80|8080|8099) '
echo "== WAN =="
ip route show default || true
ping -c1 -W3 1.1.1.1 >/dev/null 2>&1 && echo "internet OK" || echo "no internet"
