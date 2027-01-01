set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
umask 077
action=__ACTION__
pc=__CLIENT__
lan=__LAN__
wan=__WAN__
store=__STORE__
base=/usr/share/gamehub131
db=/etc/gamehub131
tool=/usr/libexec/gamehub-media
tab=/etc/crontabs/root
line='17 4 * * 0 /usr/libexec/gamehub-update weekly >/dev/null 2>&1 # GameHub-131-Portable'
items='usr/libexec/gamehub usr/libexec/gamehub-media usr/libexec/gamehub-update usr/share/rpcd/ucode/gamehub usr/share/rpcd/acl.d/luci-app-gamehub.json usr/share/luci/menu.d/luci-app-gamehub.json www/luci-static/resources/view/gamehub.js'
stage='' rolling=0 havecron=0 copied='' ext='' dbmade=0 srcmade=0
fail(){ echo "STOP: $*" >&2; exit 1; }
say(){ echo "Game Hub: $*"; }
space(){ df -k "$1" | awk 'END{print $(NF-2)+0}'; }
mem(){ awk '/MemAvailable:/{print $2}' /proc/meminfo; }
ip4(){ if [ -x /usr/libexec/ip-full ]; then /usr/libexec/ip-full -4 "$@"; else ip -4 "$@"; fi; }
@ARCH@
payload(){
cat >"$stage/b64" <<'GHPACK'
@DATA@
GHPACK
    ucode -e 'import { readfile } from "fs"; print(b64dec(replace(readfile(ARGV[0]),/\s+/g,"")));' "$stage/b64" >"$stage/app.tgz" || fail 'Cannot decode archive.'
    [ "$(sha256sum "$stage/app.tgz"|awk '{print $1}')" = '@SHA@' ] || fail 'Incomplete transfer.'
    tar -xzf "$stage/app.tgz" -C "$stage" || fail 'Cannot unpack files.'
}
interfaces(){
    local route
    if [ "$pc" = auto ]; then pc=${SSH_CONNECTION:-}; pc=${pc%% *}; fi
    printf '%s\n' "$pc" | awk -F '[.]' 'NF==4 && $1!=0 && $1!=127 && $1<224{for(i=1;i<=4;i++)if($i!~/^[0-9]+$/||$i+0>255)exit 1;ok=1} END{exit !ok}' || fail 'Use -ClientIP with the gaming PC IPv4 address.'
    route=$(ip4 route get "$pc" 2>/dev/null |head -1)
    case " $route " in *" via "*|*" dev lo "*|*" local "*) fail 'The gaming PC must be on a directly connected LAN.';; esac
    clientdev=$(echo "$route" |awk '{for(i=1;i<NF;i++)if($i=="dev"){print $(i+1);exit}}')
    [ "$lan" != auto ] || lan=$clientdev
    [ "$lan" = "$clientdev" ] || fail 'ClientIP is not on the specified LAN.'
    if [ "$wan" = auto ]; then
        wan=$(ubus -S call network.interface.wan status 2>/dev/null | jsonfilter -e '@.l3_device' 2>/dev/null || :)
        if [ -z "$wan" ]; then
           wan=$(ip4 route show default |awk '{for(i=1;i<NF;i++)if($i=="dev"){d=$(i+1);n++}} END{if(n==1) print d}')
        fi
    fi
    for v in "$lan" "$wan"; do
        case "$v" in ''|lo|[-.]*|*[!0-9A-Za-z._-]*) fail 'Specify Linux interface names with -Lan and -Wan.';; esac
        [ -d "/sys/class/net/$v" ] || fail "No such interface: $v"
    done
    [ "$lan" != "$wan" ] || fail 'LAN and WAN must be different routed interfaces.'
    say "PC $pc, LAN $lan, WAN $wan."
}
requirements(){
    [ -s /etc/openwrt_release ] || fail 'OpenWrt required.'
    release=$(sed -n "s/^DISTRIB_RELEASE=['\"]*\([0-9.]*\).*/\1/p" /etc/openwrt_release)
    case "$release" in 24.10|24.10.*|25.12|25.12.*) :;; *) fail 'Supported official releases: OpenWrt 24.10.x and 25.12.x.';; esac
    if command -v apk >/dev/null; then pm=apk
    elif command -v opkg >/dev/null; then pm=opkg
    else fail 'No supported package manager.'; fi
    abi=$(sed -n "s/^DISTRIB_ARCH=['\"]*\([a-zA-Z0-9_-]*\).*/\1/p" /etc/openwrt_release)
    if [ -z "$abi" ]; then
       if [ "$pm" = apk ]; then abi=$(apk --print-arch); else abi=$(opkg print-architecture|awk '$2!="all"&&$2!="noarch"&&$3+0>=p{p=$3;a=$2}END{print a}'); fi
    fi
    arches=$(archpair "$abi") || fail "No matching pair of release binaries for $abi."
    ta=${arches% *}; za=${arches#* }
    say "OpenWrt $release, $pm, $abi. Tachyon $ta, Zapret2 $za."
    [ -x /sbin/fw4 ] || [ -x /usr/sbin/fw4 ] || [ -f /usr/share/ucode/fw4.uc ] || fail 'Requires firewall4.'
    interfaces
    say "Free KiB: root $(space /etc), tmp $(space /tmp), available RAM $(mem)."
    [ "$(mem)" -ge 60000 ] && [ "$(space /tmp)" -ge 39000 ] || fail 'Need 60000 KiB free RAM and 39000 KiB in /tmp.'
    [ "$(space /etc)" -ge 6500 ] || fail 'Need 6500 KiB on overlay before dependency installation.'
    if [ "$action" = check ]; then storage; fi
}
storage(){
    if [ "$store" = auto ]; then
       if [ "$(space /etc)" -ge 24000 ]; then selected=internal; else selected=ram; fi
    else selected=$store; fi
    case "$selected" in
      ram) say 'RAM cache. First GT launch after reboot requires GitHub.';;
      internal) [ "$(space /etc)" -ge 23500 ] || fail 'Use -Storage ram or an ext4 mount.';;
      /mnt/*)
        [ ! -L "$selected" ] && [ ! -L /mnt ] &&
        awk -v p="$selected" '$5==p && $6~/^rw,/ && / - ext4 / {ok=1} END{exit !ok}' /proc/self/mountinfo || fail 'Supply a mounted writable ext4 partition. No disk was touched.'
        [ "$(space "$selected")" -ge 26000 ] || fail 'Need 26 MiB on the external volume.'
        [ ! -e "$selected/gamehub131-cores" ] && [ ! -L "$selected/gamehub131-cores" ] || fail 'External folder already exists.';;
      *) fail 'Unknown storage option.';;
    esac
    say "Storage: $selected."
}
installed(){
   if [ "$pm" = apk ]; then
      [ -f "/lib/apk/packages/$1.list" ] || apk info -e "$1" >/dev/null 2>&1
   else
      [ -f "/usr/lib/opkg/info/$1.list" ] || opkg status "$1" 2>/dev/null|grep -q 'Status: .* installed'
   fi
}
deps(){
    list=''
    for p in ca-bundle curl kmod-nft-tproxy kmod-nft-fib kmod-nft-queue kmod-tun kmod-inet-diag rpcd-mod-ucode ucode-mod-fs ucode-mod-ubus; do
        installed "$p" || list="$list $p"
    done
    if [ ! -f /usr/lib/ucode/luci/core.so ] || [ ! -d /www/luci-static/resources/view ] || [ ! -e /usr/share/rpcd/ucode/luci ]; then list="$list luci-ssl"; fi
    if ! nft -j list tables 2>/dev/null|grep -q 'nftables'; then list="$list nftables-json"; fi
    if [ ! -x /usr/libexec/ip-full ] && ! installed ip-full; then
        if [ "$pm" = apk ] && installed ip-tiny; then list="$list !ip-tiny"; fi
        list="$list ip-full"
    fi
    if [ -n "$list" ]; then
        say "Dependencies:$list"
        [ "$action" != check ] || return 0
        if [ "$pm" = apk ]; then
            apk update && apk add --simulate $list >"$stage/plan" 2>&1 || { cat "$stage/plan" 2>/dev/null || :; fail 'apk error. Check repository/kernel compatibility.'; }
            cat "$stage/plan"
            if grep 'Purging ' "$stage/plan" | grep -v 'Purging ip-tiny ' >/dev/null; then fail 'Package plan removes unrelated components.'; fi
            apk add $list || fail 'apk install failed.'
        else
            opkg update && opkg install $list || fail 'opkg error. Check repository/kernel compatibility.'
        fi
    fi
    for cmd in ubus ucode nft ip curl sha256sum tar gzip jsonfilter start-stop-daemon cmp awk; do
        command -v "$cmd" >/dev/null || fail "Missing $cmd"
    done
    [ -x /etc/init.d/cron ] && [ -x /etc/init.d/rpcd ] && [ -f /usr/lib/rpcd/ucode.so ] &&
    [ -f /usr/lib/ucode/luci/core.so ] && [ -d /www/luci-static/resources/view ] || fail 'LuCI, rpcd or cron unavailable.'
}
fetch(){
    say "Fetching $1."
    (ulimit -f 25000; curl -q --proto '=https' --proto-redir '=https' -fLsS --retry 1 --connect-timeout 10 --max-time 140 --max-filesize 12000000 -o "$stage/$1" "$2") || fail "Could not download $1 from GitHub."
    [ "$(sha256sum "$stage/$1"|awk '{print $1}')" = "$3" ] || fail "SHA-256 mismatch: $1"
}
getcores(){
    local root digest member file
    root=zapret2-v1.0.9
    digest=$(cat "$stage$base/zap.sha")
    fetch zap.tgz "https://github.com/bol-van/zapret2/releases/download/v1.0.9/$root-openwrt-embedded.tar.gz" "$digest"
    mkdir "$stage$base/zap"
    tar -xzOf "$stage/zap.tgz" "$root/binaries/linux-$za/nfqws2" >"$stage$base/zap/nfqws2"
    chmod 755 "$stage$base/zap/nfqws2"
    for member in zapret-lib.lua.gz zapret-antidpi.lua.gz; do
        tar -xzOf "$stage/zap.tgz" "$root/lua/$member" >"$stage$base/zap/$member"
        [ -s "$stage$base/zap/$member" ] || fail 'Missing Zapret2 library.'
    done
    rm -f "$stage/zap.tgz"
    digest=$(awk -v a="$ta" '$1==a{print $3}' "$stage$base/cores")
    [ "${#digest}" = 64 ] || fail 'No trusted checksum.'
    file=tachyon-core-$ta-v0.7.7_light.tar.gz
    fetch tach.tgz "https://github.com/Dushnilin/tachyon-core/releases/download/v0.7.7/$file" "$digest"
    say 'Verified both release archives.'
}
reload(){
    rm -f /tmp/luci-indexcache /tmp/luci-indexcache.* 2>/dev/null || :
    /etc/init.d/rpcd reload || return 1
}
cronset(){
    local mode tmp
    mode=$1
    [ ! -L "$tab" ] || return 1
    mkdir -p /etc/crontabs || return 1
    tmp=$(mktemp /etc/crontabs/.gh.XXXXXX) || return 1
    if [ -f "$tab" ]; then awk -v line="$line" '$0!=line' "$tab" >"$tmp" || return 1; fi
    if [ "$mode" = add ]; then echo "$line" >>"$tmp" || return 1; fi
    chmod 600 "$tmp" && mv -f "$tmp" "$tab" || return 1
    if [ "$mode" = add ]; then
        /etc/init.d/cron enabled || /etc/init.d/cron enable || return 1
        pidof crond >/dev/null 2>&1 || /etc/init.d/cron start || return 1
    elif [ -f "$db/cron-was-disabled" ]; then /etc/init.d/cron disable || return 1; fi
    echo root >>/etc/crontabs/cron.update
}
clean(){
    rc=$?
    set +e
    trap - EXIT INT TERM HUP
    if [ -n "$rescue" ]; then restore_gt; fi
    if [ "$rolling" = 1 ]; then
        say 'Undoing Game Hub files. Shared system dependencies are kept.'
        [ "$havecron" != 1 ] || cronset del
        for f in $copied; do rm -f "/$f"; done
        [ -z "$ext" ] || { rm -f "$ext/.owner" "$ext/0.7.7.tgz"; rmdir "$ext" 2>/dev/null; }
        [ "$srcmade" = 0 ] || rm -rf "$base"
        [ "$dbmade" = 0 ] || rm -rf "$db"
        reload
    fi
    case "$stage" in /tmp/gh-port.??????) rm -rf "$stage";; esac
    rmdir /var/run/gamehub-install.lock 2>/dev/null
    exit "$rc"
}
initdev(){
    local d
    case "$selected" in
      internal) d=$db/cores;;
      ram) d=/tmp/gamehub131-cores;;
      *) d=$selected/gamehub131-cores;;
    esac
    mkdir -m 700 "$d" || fail 'Core storage path already in use.'
    ext=$d
    cat /proc/sys/kernel/random/uuid >"$db/owner"
    cp "$db/owner" "$d/.owner"
    mv "$stage/tach.tgz" "$d/0.7.7.tgz"
    echo "$pc $lan $wan $za $ta $selected" >"$db/device"
}
install_hub(){
    local path n cmd
    [ "$(space /etc)" -ge 5600 ] && [ "$(mem)" -ge 55000 ] && [ "$(space /tmp)" -ge 39000 ] || fail 'Not enough room after prerequisites.'
    storage
    payload
    ucode "$stage/usr/share/rpcd/ucode/gamehub" >/dev/null || fail 'Incompatible LuCI or ucode.'
    for f in gamehub gamehub-media gamehub-update; do sh -n "$stage/usr/libexec/$f"; done
    getcores
    rolling=1
    mkdir "$db"; dbmade=1
    mkdir "$db/packs"
    chmod 755 "$db" "$db/packs"
    echo 'bolvan off none 1024-65535 1024-65535 - - -' >"$db/settings"
    echo auto >"$db/schedule"
    echo 1.0.9 >"$db/initial"
    /etc/init.d/cron enabled || touch "$db/cron-was-disabled"
    initdev
    mkdir "$base"; srcmade=1
    cp -R "$stage$base/." "$base/"
    chmod -R a+rX "$base"
    chmod 755 "$base/zap/nfqws2"
    for f in $items; do
        [ -d "/${f%/*}" ] || fail "Missing /${f%/*}"
        copied="$copied $f"
        cp "$stage/$f" "/$f"
        case "$f" in usr/libexec/*) chmod 755 "/$f";; *) chmod 644 "/$f";; esac
    done
    (cd /; sha256sum -c "$stage/data.sha" >/dev/null) || fail 'Damaged Game Hub transfer.'
    (cd /; sha256sum $items; find usr/share/gamehub131 -type f | while read -r path; do sha256sum "$path"; done) >"$db/manifest"
    "$tool" check >"$stage/test" 2>&1 || { tail -10 "$stage/test"; fail 'Zapret2 compatibility check failed.'; }
    (cd "$stage"; /usr/libexec/gamehub selftest) || fail 'Tachyon or TProxy compatibility check failed.'
    say 'Zapret2, Tachyon, nftables and routing checks passed.'
    echo 'GameHub-Portable-1.3.3' >"$db/portable"
    reload || fail 'Cannot reload rpcd.'
    n=0
    until ubus -S call gamehub status 2>/dev/null |grep -Fq '"ready":true'; do
        n=$((n+1)); [ "$n" -lt 12 ] || fail 'Cannot verify Game Hub API.'
        sleep 1
    done
    havecron=1
    cronset add || fail 'Could not schedule weekly updates.'
    rolling=0
    say 'Ready. GT, Zapret and Game Filter are OFF. Weekly updates: Sunday 04:17.'
}
existing(){
    local current ch cl cw cz ct cs q
    [ -f "$db/portable" ] && [ "$(cat "$db/portable")" = GameHub-Portable-1.3.3 ] || fail 'Existing or different Game Hub installation. Left intact.'
    [ -f "$db/manifest" ] && (cd /; sha256sum -c "$db/manifest" >/dev/null) || fail 'Files were modified. Automatic changes stopped.'
    read -r ch cl cw cz ct cs <"$db/device"
    say "Portable 1.3.3 present: PC $ch, LAN $cl, WAN $cw, $ct, $cs."
    case "$action" in
       check|install)
         "$tool" check >"$stage/test" 2>&1 || fail 'Existing installation needs attention.'
         ubus -S call gamehub status || fail 'Game Hub API unavailable.'
         say 'Kept current settings. Use -Action Rebind to change the PC or interfaces.'; return 0;;
    esac
    [ ! -e /etc/rc.d/S97gamehub-gt ] && [ ! -d /var/run/gamehub/session ] && [ ! -d /var/run/gh131-update ] && [ ! -d /var/run/gamehub-media/lock ] && [ "$("$tool" status)" = off ] || fail 'Stop GT and Zapret, then wait for updates to finish.'
    if [ "$action" = rebind ]; then
       interfaces
       echo "$pc $lan $wan $cz $ct $cs" >"$db/next-device"
       mv "$db/next-device" "$db/device"
       say 'PC and interfaces updated.'; return 0
    fi
    [ "$action" = remove ] || fail 'Unknown operation.'
    . "$base/platform"
    if [ "$store" != internal ] && storage_ok; then
        for q in "$core_dir"/*.tgz; do
            [ -f "$q" ] && [ ! -L "$q" ] || continue
            id=${q##*/}; id=${id%.tgz}
            case "$id" in ''|*[!0-9.]*) continue;; esac
            if [ "$id" = 0.7.7 ]; then digest=$(awk -v a="$ta" '$1==a{print $3}' "$base/cores"); else digest=$(cat "$db/packs/tach.$id/digest" 2>/dev/null || :); fi
            if verify "$q" "$digest"; then rm -f "$q"; fi
        done
        rm -f "$core_dir/.owner"
        rmdir "$core_dir" 2>/dev/null || say 'Nonempty cache directory retained.'
    elif [ "$store" != internal ]; then say 'External cache unavailable; left untouched.'; fi
    cronset del || fail 'Could not remove the cron entry.'
    for f in $items; do rm -f "/$f"; done
    rm -rf "$base" "$db"
    reload
    say 'Removed Game Hub and its settings. System packages are retained.'
}
@UPGRADE@
main(){
    [ "$(id -u)" = 0 ] && [ -f /etc/openwrt_release ] || fail 'Connect to OpenWrt as root.'
    mkdir /var/run/gamehub-install.lock 2>/dev/null || fail 'Another installer is running.'
    trap clean EXIT
    trap 'exit 1' INT TERM HUP
    stage=$(mktemp -d /tmp/gh-port.XXXXXX)
    for f in "$db" "$base" "$tab" /etc/crontabs; do [ ! -L "$f" ] || fail "Symlink conflict: $f"; done
    if [ -d "$db" ]; then upgrade_or_existing; echo "HUB-OK-$action"; return 0; fi
    case "$action" in check|install) :;; *) fail 'Game Hub Portable is not installed.';; esac
    for f in $items usr/share/gamehub131 etc/gamehub131; do
        [ ! -e "/$f" ] && [ ! -L "/$f" ] || fail "Existing /$f. Nothing overwritten."
    done
    if [ -f "$tab" ] && grep -q 'gamehub-update' "$tab"; then fail 'An update job already exists.'; fi
    requirements
    deps
    if [ "$action" = install ]; then install_hub; else say 'Plan only. Downloads and module tests run during Install.'; fi
    echo "HUB-OK-$action"
}
main
