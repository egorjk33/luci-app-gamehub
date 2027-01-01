# Game Hub strategy tests for OpenWrt / Windows PowerShell 5.1+
[CmdletBinding()]
param(
    [ValidateSet('Install','Remove')][string]$Action='Install',
    [string]$Router='192.168.1.1',
    [ValidateRange(1,65535)][int]$Port=22
)
$ErrorActionPreference='Stop'
function Test-HubIPv4([string]$Value) {
    if ($Value -cnotmatch '\A(?:[0-9]{1,3}\.){3}[0-9]{1,3}\z') {return $false}
    foreach ($n in $Value.Split('.')) { if ([int]$n -gt 255 -or ([int]$n).ToString() -cne $n) {return $false} }
    return $true
}
if (!(Test-HubIPv4 $Router)) {throw 'Use the IPv4 address of your router.'}
$mode=$Action.ToLowerInvariant()
$body=@'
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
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
PACK
    ucode -e 'import { readfile } from "fs"; print(b64dec(replace(readfile(ARGV[0]),/\s+/g,"")));' "$stage/b64" >"$stage/files.tgz"
    [ "$(sha256sum "$stage/files.tgz" | awk '{print $1}')" = '7ea41401ba33485a473889112c70dd6078fd126325597363632ffe5f93dcee14' ] || stop_install 'Bad transfer.'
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

'@
$body=$body.Replace('__ACTION__',$mode)
Write-Host "Game Hub strategy tests - $mode - $Router"
$ok=$false
$body | & ssh.exe -4 -T -p $Port -o ConnectTimeout=12 "root@$Router" "tr -d '\r' | sh -s" | ForEach-Object {
    if ($_ -ceq "STRATEGY-OK-$mode") { $ok=$true }
    Write-Host $_
}
if ($LASTEXITCODE -ne 0 -or !$ok) { throw 'Setup did not finish. See the OpenWrt message above.' }
if ($mode -eq 'install') { Write-Host 'LuCI > Services > Game Hub - Strategy Test. Refresh the page (Ctrl+F5).' }
