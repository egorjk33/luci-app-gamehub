#!/bin/ash
set -eu
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
cd /
action=__ACTION__
items='usr/libexec/gamehub-probe usr/share/rpcd/ucode/ghstrategy usr/share/rpcd/acl.d/luci-app-ghstrategy.json usr/share/luci/menu.d/luci-app-ghstrategy.json www/luci-static/resources/view/ghstrategy.js'
manifest=etc/ghstrategy.sha
stop_install(){ echo "STOP: $1"; exit 1; }
[ ! -d /var/run/gamehub-probe/job ] || stop_install 'Stop the strategy test first.'
stage=$(mktemp -d /tmp/ghstrategy.XXXXXX)
mkdir /var/run/ghstrategy-setup || { rmdir "$stage"; stop_install 'Another installation is running.'; }
refresh(){
    rm -f /tmp/luci-indexcache /tmp/luci-indexcache.*
    /etc/init.d/rpcd reload
}
dirty=no
finish() {
    trap - EXIT INT HUP TERM
    if [ "$dirty" = yes ]; then
        echo 'Restoring previous files.'
        for f in $items "$manifest"; do
            if [ -f "$stage/old/$f" ]; then cp -p "$stage/old/$f" "$f"; else rm -f "$f"; fi
        done
        refresh || :
    fi
    rm -rf "$stage"
    rmdir /var/run/ghstrategy-setup
}
trap finish EXIT
trap 'exit 1' INT TERM HUP
if [ -f "$manifest" ]; then
    sha256sum -c "$manifest" >/dev/null || stop_install 'Locally edited add-on. No changes.'
fi
for f in $items "$manifest"; do
    [ ! -L "$f" ] || stop_install 'Unexpected symlink.'
    if [ -e "$f" ]; then
        [ -f "$manifest" ] && [ -f "$f" ] || stop_install 'File conflict.'
        mkdir -p "$stage/old/$(dirname "$f")"
        cp -p "$f" "$stage/old/$f"
    fi
done
case "$action" in
 install)
    case "$(sha256sum usr/libexec/gamehub-media | awk '{print $1}')" in
      65ce0e849b335503ad64ac108caaf8ed6dd98dee3e0a24d35fe0cb96932188c1|e087ea5e479751b2ebfc2f36a8a086be704db8086d386f3d2f456a793db4d6f2) ;;
      *) stop_install 'Unsupported Game Hub media module. No changes.';;
    esac
    for cmd in nft curl start-stop-daemon ubus ucode; do command -v "$cmd" >/dev/null || stop_install "Missing $cmd"; done
    cat >"$stage/b64" <<'PACK'
@DATA@
PACK
    ucode -e 'import { readfile } from "fs"; print(b64dec(replace(readfile(ARGV[0]),/\s+/g,"")));' "$stage/b64" >"$stage/files.tgz"
    [ "$(sha256sum "$stage/files.tgz" | awk '{print $1}')" = '@SHA@' ] || stop_install 'Bad transfer.'
    tar -xzf "$stage/files.tgz" -C "$stage"
    sh -n "$stage/usr/libexec/gamehub-probe"
    ucode "$stage/usr/share/rpcd/ucode/ghstrategy" >/dev/null
    dirty=yes
    for f in $items; do cp -p "$stage/$f" "$f"; done
    sha256sum $items >"$manifest"
    refresh
    tries=0
    until ubus -S call ghstrategy status 2>/dev/null | grep -q '"state"'; do
        tries=$((tries+1))
        [ "$tries" -lt 6 ] || stop_install 'LuCI API did not start.'
        sleep 1
    done;;
 remove)
    [ -f "$manifest" ] || stop_install 'Add-on is absent.'
    dirty=yes
    rm -f $items "$manifest"
    refresh;;
 *) stop_install 'Unknown action.';;
esac
dirty=no
echo "STRATEGY-OK-$action"
