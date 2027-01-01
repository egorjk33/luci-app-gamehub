#!/bin/sh
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
action=__ACTION__
view=/www/luci-static/resources/view/gamehub.js
rpc=/usr/share/rpcd/ucode/gamehubwifi
acl=/usr/share/rpcd/acl.d/luci-app-gamehub-wifi.json
tool=/usr/libexec/gamehub-wifi
db=/etc/gamehub-wifi
amz=/usr/libexec/gamehub-amz
norm=/usr/libexec/gamehub-amz.uc
cron=/etc/crontabs/root
job='*/3 * * * * /usr/libexec/gamehub-amz tick >/dev/null 2>&1 # GameHub-Premium'
files="$tool $rpc $acl $amz $norm"
lock=/var/run/gamehub-install.lock
lists='/etc/gamehub131/manifest /etc/gamehub131/gt132/current.sha'
fail(){ echo "STOP: $1" >&2; exit 1; }
sum(){ sha256sum "$1" | awk '{print $1}'; }
write(){
    local f
    f=$(mktemp "${2%/*}/.ghwifi.XXXXXX") || return 1
    cat "$1" >"$f" && chmod "$3" "$f" && mv -f "$f" "$2" || { rm -f "$f";return 1; }
}
reload(){
    rm -f /tmp/luci-indexcache /tmp/luci-indexcache.*
    /etc/init.d/rpcd reload
}
cleanup(){
    trap - EXIT INT TERM HUP
    set +e
    if [ "$dirty" = 1 ]; then
        echo 'Restoring the previous Game Hub files.'
        for f in "$view" $files "$cron" "$db/installed.sha" $lists; do
            if [ -f "$tmp/orig/${f##*/}" ]; then
                cp -p "$tmp/orig/${f##*/}" "$f"
            else
                rm -f "$f"
            fi
        done
        if [ "$fresh" = 1 ]; then rm -rf "$db"; fi
        reload
    fi
    [ -z "$tmp" ] || rm -rf "$tmp"
    rmdir "$lock" 2>/dev/null
}
[ -f /etc/openwrt_release ] && [ -f "$view" ] && [ -f /usr/share/rpcd/ucode/gamehub ] || fail 'Existing LuCI Game Hub required.'
[ ! -d /var/run/ghpz.lock ] || fail 'Another VPN update is running.'
mkdir "$lock" 2>/dev/null || fail 'Game Hub installer is busy.'
dirty=0 fresh=0 tmp=''
trap cleanup EXIT
trap 'exit 1' INT TERM HUP
tmp=$(mktemp -d /tmp/ghwifi.XXXXXX)
mkdir "$tmp/orig"
for f in "$view" $files "$cron" "$db" "$db/installed.sha" $lists; do
    [ ! -L "$f" ] || fail 'Unexpected symlink.'
    if [ -f "$f" ]; then cp -p "$f" "$tmp/orig/${f##*/}"; fi
done
prior=$(sum "$view")
if [ -x "$amz" ] && [ -f "$db/installed.sha" ] && grep -q "  $amz$" "$db/installed.sha"; then
    "$amz" status | grep -q '"busy":false' || fail 'VPN client is busy.'
fi
for f in "$amz" "$norm"; do
    if [ -e "$f" ]; then
        [ -f "$db/installed.sha" ] && grep -q "  $f$" "$db/installed.sha" || fail 'File path busy.'
    fi
done
if [ -d "$db" ]; then
    [ -s "$db/installed.sha" ] && (cd /; sha256sum -c "$db/installed.sha" >/dev/null) || fail 'Installed files changed. Left untouched.'
    cp "$db/original.js" "$tmp/original.js"
elif [ "$action" = remove ]; then
    echo WIFI-REMOVED;exit 0
else
    for f in "$rpc" "$acl" "$tool"; do [ ! -e "$f" ] || fail 'File path busy.'; done
    cp "$view" "$tmp/original.js"
fi
if [ "$action" = install ]; then
    grep -q "^DISTRIB_ARCH='@ARCH@'" /etc/openwrt_release || fail 'Wrong architecture for this build.'
    for f in awg curl ucode tar sha256sum ping; do command -v "$f" >/dev/null || fail "Missing $f."; done
    [ -x /usr/libexec/ip-full ] || fail 'Missing ip-full.'
    [ "$(df -k /etc | awk 'END{print $4}')" -ge 6250 ] || fail 'Need 6.2 MiB free in overlay.'
    [ "$(df -k /tmp | awk 'END{print $4}')" -ge 20000 ] || fail 'Need 20 MiB in RAM.'
    grep -q '^// Game Hub 1\.3\.[123]' /usr/share/rpcd/ucode/gamehub || fail 'Requires Game Hub 1.3.1-1.3.3.'
    [ "$(grep -c '^    return app;$' "$tmp/original.js")" = 1 ] || fail 'Unsupported LuCI layout.'
    cat > "$tmp/payload" <<'GHPACK'
@DATA@
GHPACK
    ucode -e 'import { readfile } from "fs"; print(b64dec(replace(readfile(ARGV[0]),/\s+/g,"")));' "$tmp/payload" >"$tmp/data.tgz"
    [ "$(sum "$tmp/data.tgz")" = '@HASH@' ] || fail 'Transfer incomplete.'
    tar -xzf "$tmp/data.tgz" -C "$tmp"
    chmod 700 "$tmp/amz"
    [ "$("$tmp/amz" version)" = gh-amz-1 ] || fail 'Premium binary cannot start on this router.'
    ucode "$tmp/normalize.uc" scope | grep -Eq '"result"[[:space:]]*:[[:space:]]*"ok"' || fail 'Expected dedicated VPN Wi-Fi, br-pzvpn and pzawg.'
    sh -n "$tmp/apply.sh"
    ucode "$tmp/rpc.uc" >/dev/null
    awk -v file="$tmp/panel.js" '/^    return app;$/{while((getline part <file)>0)print part;close(file)} {print}' "$tmp/original.js" >"$tmp/new.js"
    grep -q 'Game Hub Wi-Fi VPN add-on' "$tmp/new.js" || fail 'Cannot add panel.'
else
    cp "$tmp/original.js" "$tmp/new.js"
fi
: >"$tmp/cron"
if [ -f "$cron" ]; then awk -v line="$job" '$0!=line' "$cron" >"$tmp/cron"; fi
if [ "$action" = install ]; then echo "$job" >>"$tmp/cron"; fi
# Track the new view in installed package inventories. All other entries must stay intact.
new=$(sum "$tmp/new.js")
for f in $lists; do
    [ -f "$f" ] || continue
    awk -v target="${view#/}" -v old="$prior" -v new="$new" '
        $2==target {if($1!=old)exit 1; $0=new "  " target}
        {print}' "$f" >"$tmp/${f##*/}" || fail 'Game Hub view changed.'
done
dirty=1
if [ "$action" = install ]; then
    if [ ! -d "$db" ]; then
        mkdir -m 700 "$db"
        fresh=1
        cp "$view" "$db/original.js"
    fi
    if ! cmp -s "$tmp/amz" "$amz"; then write "$tmp/amz" "$amz" 700; fi
    write "$tmp/normalize.uc" "$norm" 600
    write "$tmp/apply.sh" "$tool" 755
    write "$tmp/rpc.uc" "$rpc" 644
    write "$tmp/acl.json" "$acl" 644
else
    rm -f $files
fi
if [ -s "$tmp/cron" ] || [ -f "$cron" ]; then
    write "$tmp/cron" "$cron" 600
    echo root >> /etc/crontabs/cron.update
fi
write "$tmp/new.js" "$view" 644
for f in $lists; do
    if [ -f "$f" ]; then write "$tmp/${f##*/}" "$f" 600; fi
done
reload || fail 'rpcd reload failed.'
if [ "$action" = install ]; then
    sha256sum "$view" $files "$db/original.js" >"$tmp/installed.sha"
    write "$tmp/installed.sha" "$db/installed.sha" 600
    n=0
    until ubus -S list gamehubwifi 2>/dev/null | grep -qx gamehubwifi; do
        n=$((n+1))
        [ "$n" -lt 10 ] || fail 'Wi-Fi VPN API unavailable.'
        sleep 1
    done
    ubus -S call gamehubwifi premium 2>/dev/null |grep -q '"linked"' || fail 'Premium status unavailable.'
    dirty=0
    if ! pidof crond >/dev/null && [ -x /etc/init.d/cron ] && /etc/init.d/cron enabled; then
        /etc/init.d/cron start >/dev/null 2>&1 || :
    fi
    pidof crond >/dev/null || echo 'NOTE: enable cron for scheduled refresh and failover.'
    echo WIFI-READY
else
    dirty=0
    rm -f /etc/gamehub-amz/account.json /var/run/gamehub-amz/health.json
    rm -f "$db/installed.sha" "$db/original.js"
    rmdir "$db" || :
    echo WIFI-REMOVED
fi
