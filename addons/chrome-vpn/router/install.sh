#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-only
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
action=__ACTION__
app=/etc/gamehub-chrome
svc=/etc/init.d/ghchrome
lock=/var/run/ghchrome-install.lock
fail(){ echo "STOP: $1" >&2; exit 1; }
ip4(){ /usr/libexec/ip-full -color=never -4 "$@"; }
listening(){ awk '$2=="0101A8C0:45E3" && $4=="0A"{ok=1} END{exit !ok}' /proc/net/tcp; }
inuse(){ cat /proc/net/tcp /proc/net/tcp6 2>/dev/null | awk '$2 ~ /:45E3$/ && $4=="0A"{ok=1} END{exit !ok}'; }
tmp='' rollback=0 old=0 active=0 enabled=0
cleanup(){
    trap - EXIT INT TERM HUP
    set +e
    if [ "$rollback" = 1 ]; then
        echo 'Restoring the previous browser service.'
        if [ -f "$svc" ]; then "$svc" stop >/dev/null 2>&1; "$svc" disable >/dev/null 2>&1; fi
        rm -f "$app/proxy" "$app/client" "$app/sha" "$svc"
        rmdir "$app" 2>/dev/null
        if [ "$old" = 1 ]; then
            mkdir -p "$app"
            chmod 755 "$app"
            cp -p "$tmp/prev/proxy" "$tmp/prev/client" "$tmp/prev/sha" "$app/"
            cp -p "$tmp/prev/ghchrome" "$svc"
            if [ "$enabled" = 1 ]; then "$svc" enable; fi
            if [ "$active" = 1 ]; then "$svc" start; fi
        fi
    fi
    if [ -n "$tmp" ]; then rm -rf "$tmp"; fi
    rmdir "$lock" 2>/dev/null || :
}
[ -f /etc/openwrt_release ] && [ -x /usr/libexec/ip-full ] || fail 'OpenWrt with ip-full required.'
mkdir "$lock" 2>/dev/null || fail 'Browser installer is busy.'
trap cleanup EXIT
trap 'exit 1' INT TERM HUP
for f in "$app" "$svc" "$app/proxy" "$app/client" "$app/sha"; do [ ! -L "$f" ] || fail 'Unexpected link.'; done
if [ -e "$app" ] || [ -e "$svc" ]; then
    [ -s "$app/sha" ] && [ -x "$svc" ] && [ -x "$app/proxy" ] && [ -f "$app/client" ] &&
      grep -qx '# Game Hub Chrome VPN v1' "$svc" && sha256sum -c "$app/sha" >/dev/null || fail 'Existing files changed. Left untouched.'
    old=1
    "$svc" enabled && enabled=1 || :
    listening && active=1 || :
fi
if [ "$action" = remove ]; then
    if [ "$old" = 1 ]; then
        "$svc" stop
        "$svc" disable || :
        rm -f "$app/proxy" "$app/sha" "$app/client" "$svc"
        rmdir "$app" 2>/dev/null || :
    fi
    echo CHROME-REMOVED
    exit 0
fi
[ "$(uci -q get network.pzawg.proto)" = amneziawg ] || fail 'Existing pzawg required.'
[ -n "${SSH_CONNECTION:-}" ] || fail 'Use an SSH session from the PC.'
client=${SSH_CONNECTION%% *}
echo "$client" |grep -Eq '^192\.168\.1\.([2-9]|[1-9][0-9]|1[0-9][0-9]|2[0-4][0-9]|25[0-4])$' || fail 'Use the PC connected directly to the primary LAN.'
ip4 addr show dev br-lan |grep -q 'inet 192\.168\.1\.1/' && ip4 route get "$client" |grep -qw br-lan || fail 'Expected 192.168.1.1 and this PC on br-lan.'
if [ "$action" = install ]; then
    grep -q "^DISTRIB_ARCH='@ARCH@'" /etc/openwrt_release || fail 'Not the supported router architecture.'
    ip4 rule show |grep -Eq 'iif br-pzvpn .*lookup 42153' || fail 'VPN Wi-Fi policy missing.'
    ip4 rule show |grep -Eq 'iif br-pzvpn .*unreachable' || fail 'VPN Wi-Fi isolation missing.'
    [ ! -d /var/run/ghpz.lock ] || fail 'VPN update in progress.'
    if [ "$old" = 0 ]; then
        if inuse || ip4 rule show |grep -Eq '^1053[45]:'; then fail 'Port 17891 or routing priorities already used.';fi
    fi
    [ "$(df -k /etc | awk 'END{print $4}')" -ge 4000 ] || fail 'Need 4 MiB free in overlay.'
    [ "$(df -k /tmp | awk 'END{print $4}')" -ge 13000 ] || fail 'Need 13 MiB of tmpfs.'
    tmp=$(mktemp -d /tmp/ghchrome.XXXXXX)
    cat >"$tmp/bin" <<'GHBIN'
@BINARY@
GHBIN
    ucode -e 'import { readfile } from "fs"; print(b64dec(replace(readfile(ARGV[0]),/\s+/g,"")));' "$tmp/bin" | gzip -dc >"$tmp/proxy"
    [ "$(sha256sum "$tmp/proxy" |awk '{print $1}')" = '@HASH@' ] || fail 'Corrupt payload.'
    chmod 755 "$tmp/proxy"
    [ "$("$tmp/proxy" version)" = gamehub-chrome-1 ] || fail 'Incompatible CPU.'
    cat >"$tmp/ghchrome" <<'GHSVC'
@SERVICE@
GHSVC
    sh -n "$tmp/ghchrome"
    if [ "$old" = 1 ]; then
        mkdir "$tmp/prev"
        cp -p "$app/proxy" "$app/client" "$app/sha" "$svc" "$tmp/prev/"
        rollback=1
        "$svc" stop
        sleep 1
    else
        mkdir -m 755 "$app"
        rollback=1
    fi
    cp "$tmp/proxy" "$app/proxy"
    echo "$client" > "$app/client"
    cp "$tmp/ghchrome" "$svc"
    chmod 755 "$svc" "$app/proxy"
    chmod 600 "$app/client"
    sha256sum "$svc" "$app/proxy" "$app/client" >"$app/sha"
    "$svc" enable
    "$svc" start || fail 'Service failed to start.'
    n=0
    until listening; do n=$((n+1)); [ "$n" -lt 9 ] || fail 'Listener failed.'; sleep 1; done
else
    [ "$old" = 1 ] && listening || fail 'Browser service is not running.'
    [ "$(cat "$app/client")" = "$client" ] || fail 'PC address changed. Run Install from the intended PC.'
fi
ip4 rule show |grep -Eq '^10534:.*oif pzawg( .*| )lookup 42153( |$)' &&
ip4 rule show |grep -Eq '^10535:.*oif pzawg( .*| )unreachable' || fail 'Missing VPN guard.'
rollback=0
echo "SOCKS5 192.168.1.1:17891 | PC $client | pzawg only"
if ip4 route show table 42153 default 2>/dev/null |grep -qw pzawg; then
   echo 'VPN-ROUTE-OK'
else
   echo 'VPN-ROUTE-DOWN: choose a country in Game Hub first.'
fi
echo CHROME-READY
