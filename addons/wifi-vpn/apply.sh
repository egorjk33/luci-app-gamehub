#!/bin/sh
# Replace only the tunnel configuration of one existing OpenWrt AWG peer.
# No change to wireless, firewall, policy routes, global DNS or peer routes.
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
action=$1
trying=0 changed=0
case "$action" in trial|renew) trying=1;; esac
net=/etc/config/network
backup=/etc/pzawg-previous
lock=/var/run/ghpz.lock
fail(){ echo "STOP: $1" >&2; exit 1; }
get(){ uci -q get "network.$1"; }
hash(){ sha256sum "$1" | awk '{print $1}'; }
write_network(){
    stage=$(mktemp /etc/config/.pzswap.XXXXXX) || return 1
    cat "$1" >"$stage" && chmod 600 "$stage" && [ -s "$stage" ] &&
        [ "$(hash "$stage")" = "$(hash "$1")" ] && mv -f "$stage" "$net" || return 1
    stage=''
}
save_before(){
    mkdir -p "$backup"
    chmod 700 "$backup"
    cp "$tmp/before" "$backup/network.new"
    chmod 600 "$backup/network.new"
    hash "$next" >"$backup/after.new"
    mv -f "$backup/network.new" "$backup/network"
    mv -f "$backup/after.new" "$backup/after"
}
cleanup(){
    trap - EXIT INT TERM HUP
    if [ "$trying" = 1 ] && [ "$changed" = 1 ]; then
        set +e
        if [ "$(hash "$net")" = "$candidate" ] && [ -z "$(uci -q changes network)" ] &&
            write_network "$tmp/before" && ifup pzawg >/dev/null 2>&1; then
            echo TRIAL-RESTORED
        else
            echo RESTORE-ERROR
        fi
    fi
    [ -z "$stage" ] || rm -f "$stage"
    [ -z "$tmp" ] || rm -rf "$tmp"
    rmdir "$lock" 2>/dev/null || :
}
[ -f /etc/openwrt_release ] && [ -f "$net" ] && [ ! -L "$net" ] || fail 'OpenWrt required.'
[ "$(get pzawg.proto)" = amneziawg ] || fail 'Missing pzawg.'
[ -z "$(uci -q changes network)" ] || fail 'Pending network changes in LuCI.'
mkdir "$lock" 2>/dev/null || fail 'Another VPN update is running.'
stage='' tmp=''
trap cleanup EXIT
trap 'exit 1' INT TERM HUP
tmp=$(mktemp -d /tmp/pzload.XXXXXX)
cp "$net" "$tmp/before"
before=$(hash "$tmp/before")
[ ! -L "$backup" ] || fail 'Invalid backup path.'
case "$action" in
install|trial|renew)
    if [ "$trying" = 1 ]; then
        [ "$before" = "$2" ] || fail 'Network changed.'
        [ -z "$(uci -q changes wireless)" ] || fail 'Pending Wi-Fi changes.'
        ip4(){ /usr/libexec/ip-full -color=never -4 "$@"; }
        ip4 rule show |grep -Eq 'iif br-pzvpn .*lookup 42153' || fail 'Missing VPN Wi-Fi policy.'
        ip4 rule show |grep -Eq 'iif br-pzvpn .*unreachable' || fail 'Missing VPN isolation.'
        wan=$(ip4 route show default)
        [ -n "$wan" ] && ! echo "$wan" |grep -qw pzawg || fail 'Invalid WAN route.'
    fi
    cat >"$tmp/profile"
    for required in addresses private_key public_key endpoint_host endpoint_port; do
        grep -q "^$required " "$tmp/profile" || fail 'Incomplete profile.'
    done
    peer=$(uci -q show network |awk -F '[.=]' '/^network\.[^.=]+=amneziawg_pzawg$/{print $2}')
    [ -n "$peer" ] && [ "$(echo "$peer"|wc -l)" = 1 ] || fail 'Expected one pzawg peer.'
    case "$peer" in *[!A-Za-z0-9_@\[\]-]*) fail 'Unknown peer format.';; esac
    proto=/lib/netifd/proto/amneziawg.sh
    if grep -qw awg_jc "$proto" || get pzawg.awg_jc >/dev/null; then pre=awg_
    elif grep -qw jc "$proto" || get pzawg.jc >/dev/null; then pre=''
    else fail 'Unknown AmneziaWG driver.'; fi
    {
        for k in jc jmin jmax s1 s2 s3 s4 h1 h2 h3 h4 i1 i2 i3 i4 i5 \
            header_protection_key rekey_after_time rekey_timeout reject_after_time keepalive_timeout max_handshake_attempts content_padding_addition random_trailers disable_cookies; do
            if get "pzawg.$pre$k" >/dev/null; then echo "delete network.pzawg.$pre$k"; fi
        done
        if get "$peer.preshared_key" >/dev/null; then echo "delete network.$peer.preshared_key"; fi
        if get pzawg.addresses >/dev/null; then echo 'delete network.pzawg.addresses'; fi
        while IFS=' ' read -r k v; do
            case "$v" in *"'"*|*'\'*|'') fail 'Invalid value.';; esac
            case "$k" in
                addresses) echo "add_list network.pzawg.addresses='$v'";;
                private_key) echo "set network.pzawg.private_key='$v'";;
                public_key|preshared_key|endpoint_host|endpoint_port|persistent_keepalive) echo "set network.$peer.$k='$v'";;
                dns) :;;
                jc|jmin|jmax|s[1-4]|h[1-4]|i[1-5]|header_protection_key|rekey_after_time|rekey_timeout|reject_after_time|keepalive_timeout|max_handshake_attempts|content_padding_addition|random_trailers|disable_cookies)
                    grep -qw "$pre$k" "$proto" || fail "Unsupported driver option: $k"
                    echo "set network.pzawg.$pre$k='$v'";;
                *) fail 'Invalid profile field.';;
            esac
        done <"$tmp/profile"
        echo 'commit network'
    } >"$tmp/changes"
    mkdir "$tmp/uci" "$tmp/delta"
    cp "$tmp/before" "$tmp/uci/network"
    uci -q -c "$tmp/uci" -t "$tmp/delta" batch <"$tmp/changes" >/dev/null 2>&1 || fail 'Cannot import profile.'
    next="$tmp/uci/network"
    uci -q show network | sort >"$tmp/old-options"
    uci -q -c "$tmp/uci" -t "$tmp/delta" show network | sort >"$tmp/new-options"
    if cmp -s "$tmp/old-options" "$tmp/new-options"; then
        next="$tmp/before"
    elif [ "$trying" = 0 ]; then
        save_before
    fi
    ;;
rollback)
    [ -f "$backup/network" ] && [ -s "$backup/after" ] && [ "$before" = "$(cat "$backup/after")" ] || fail 'Backup missing or network changed.'
    next="$backup/network"
    ;;
*) fail 'Unknown action.';;
esac
[ -s "$next" ] && [ "$(hash "$net")" = "$before" ] && [ -z "$(uci -q changes network)" ] || fail 'Network changed.'
candidate=$(hash "$next")
if [ "$before" != "$candidate" ]; then
    changed=1
    write_network "$next" || fail 'Network write failed.'
fi
if [ "$trying" = 1 ]; then
    if [ "$action" = renew ] && [ "$changed" = 0 ] && ip4 route show table 42153 | grep -Eq '^default .*dev pzawg( |$)'; then
        echo TRIAL-OK
        exit 0
    fi
    start=$(date +%s)
    ifup pzawg >/dev/null 2>&1 || fail 'Could not restart pzawg.'
    expected=$(awk '$1=="public_key"{print $2}' "$tmp/profile")
    n=0
    while [ "$n" -lt 12 ]; do
        n=$((n+1))
        sleep 1
        if [ "$(awg show pzawg peers)" = "$expected" ] &&
            ip4 route show table 42153 | grep -Eq '^default .*dev pzawg( |$)' &&
            [ "$(ip4 route show default)" = "$wan" ]; then
            ping -I pzawg -c 1 -W 1 1.1.1.1 >/dev/null 2>&1 || :
            if awg show pzawg latest-handshakes | awk -v t="$start" '$2>0 && $2>=t{ok=1} END{exit !ok}'; then
                [ "$(hash "$net")" = "$candidate" ] || fail 'Network changed during trial.'
                if [ "$changed" = 1 ]; then save_before; fi
                changed=0
                echo TRIAL-OK
                exit 0
            fi
        else sleep 1; fi
    done
    fail 'No new handshake.'
fi
if [ "$action" = rollback ]; then echo PREVIOUS-PROFILE-RESTORED; else echo PROFILE-SAVED; fi
ifup pzawg >/dev/null 2>&1 || { echo 'Profile saved. Could not restart pzawg.'; exit 2; }
echo 'pzawg restart requested.'
