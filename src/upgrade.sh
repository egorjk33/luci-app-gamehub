# In-place migration. Do not reload firewall, network, cron or media services.
patch=$db/gt132
gtfiles='usr/libexec/gamehub www/luci-static/resources/view/gamehub.js usr/share/rpcd/ucode/gamehub'
meta='etc/gamehub131/manifest etc/gamehub131/portable'
rescue=''
gt_idle(){
    [ ! -e /var/run/gamehub/session ] && [ ! -e /var/run/gh131-update ] &&
    [ ! -e /var/run/gamehub-media/lock ] && ! nft list table ip gh_gt1 >/dev/null 2>&1 ||
        fail 'Stop GT in LuCI and wait for any updates. Zapret can stay on.'
    [ "$(space /etc)" -ge 512 ] && [ "$(space /tmp)" -ge 2048 ] || fail 'Insufficient space for backup.'
}
snapshot(){
    local f
    for f in $changed; do
        [ -f "/$f" ] && [ ! -L "/$f" ] || fail "Unexpected file: /$f"
        mkdir -p "$1/${f%/*}"
        cp -p "/$f" "$1/$f"
    done
    (cd /; sha256sum $changed) >"$1.sha"
    (cd "$1"; sha256sum -c "$1.sha" >/dev/null) || fail 'Backup did not verify.'
}
replace_gt(){
    local f tmp
    for f in $2; do
        tmp=$(mktemp "/${f%/*}/.gt132.XXXXXX") || return 1
        cp -p "$1/$f" "$tmp" && mv -f "$tmp" "/$f" || { rm -f "$tmp"; return 1; }
    done
}
restore_gt(){
    say 'Restoring the previous installation.'
    replace_gt "$stage/rescue" "$changed" && (cd /; sha256sum -c "$stage/rescue.sha" >/dev/null) ||
        { say "Restore failed. Recovery files kept in $stage/rescue"; stage=''; return 1; }
    if [ "$rescue" = upgrade ]; then rm -rf "$patch"; fi
    reload
}
gt_api(){
    local i
    reload || return 1
    i=0
    until ubus -S call gamehub status 2>/dev/null | grep -Fq "\"version\":\"$1\""; do
        i=$((i+1)); [ "$i" -lt 12 ] || return 1
        sleep 1
    done
}
legacy_adapter(){
    # Only from the exact previous USB edition verified below. Keep its local
    # device binding, ext4 UUID check, pinned binary and update path.
    local old gaming
    old=$stage/rescue/usr/libexec/gamehub
    gaming=$(awk '/^ *ip saddr != /{print $4;exit}' "$old")
    [ -n "$gaming" ] || fail 'Missing client address.'
    printf '%s br-lan wan mipsel mipsel /mnt/usb\n' "$gaming" >"$patch/device"
    {
        sed -n '/^usb=\/mnt\/usb$/,/^}$/p; /^try_update() {$/,/^}$/p' "$old"
        cat <<'ADAPTER'
read -r pc lan wan za ta store < /etc/gamehub131/gt132/device || exit 1
storage_ok(){ usb_ok && [ -f "$core" ] && [ ! -L "$core" ]; }
unpack_core(){
    if [ "$1" != base ]; then try_update; return $?; fi
    storage_ok && dd if="$core" of=core bs=65536 count=240 2>/dev/null &&
        matches ./core "$pinned" && chmod 700 core && write_config &&
        ./core check -c config.json >/dev/null 2>&1 || return 1
    echo 0.7.7 >version
}
ADAPTER
    } >"$patch/legacy"
    sh -n "$patch/legacy"
}
upgrade_or_existing(){
    local kind sig current f
    changed=$gtfiles
    [ ! -L "$patch" ] || fail 'Unexpected backup link.'
    if [ -f "$db/portable" ]; then
        kind=portable
        changed="$changed $meta"
        current=$(cat "$db/portable")
        if [ "$current" = GameHub-Portable-1.3.2 ] && [ ! -d "$patch" ]; then
            case "$action" in rollback|upgrade) fail 'Already 1.3.2. No previous version archived.';; esac
            existing; return 0
        fi
        (cd /; sha256sum -c "$db/manifest" >/dev/null) || fail 'Modified portable files. Left intact.'
    else kind=usb; fi
    if [ -d "$patch" ]; then
        (cd /; sha256sum -c "$patch/current.sha" >/dev/null) || fail 'Changed or incomplete upgrade. Left intact.'
        case "$action" in
            install|check|upgrade) say '1.3.2 already installed. No changes.'; ubus -S call gamehub status; return 0;;
            rebind|remove) [ "$kind" = portable ] || fail 'Not available for the USB edition.'; existing; return 0;;
            rollback) ;;
            *) fail 'Unknown operation.';;
        esac
        gt_idle
        (cd "$patch/old"; sha256sum -c "$patch/old.sha" >/dev/null) || fail 'Invalid rollback backup.'
        snapshot "$stage/rescue"
        rescue=rollback
        replace_gt "$patch/old" "$changed" || fail 'Cannot restore 1.3.1.'
        (cd /; sha256sum -c "$patch/old.sha" >/dev/null) && gt_api 1.3.1 || fail 'Rollback check failed.'
        rescue=''
        rm -rf "$patch"
        say 'Restored 1.3.1. Settings retained.'
        return 0
    fi
    case "$action" in install|upgrade|check) ;; *) fail 'Upgrade from 1.3.1 first. No changes.';; esac
    sig=$(cd /; sha256sum $gtfiles | awk '{printf "%s",$1}')
    case "$kind:$sig" in
      usb:ad107ee8d8609c78b26ad625f19cd90dc0eeb1d002c03cdd14f6f1cb3f64b8a923a7f0de70c3560466747dfeccfb81911e26e6ac0be77b901afba5600f36e44259af90d69b21119707fe935efc7f385d86981e9dba3c8b77db3d6550d30a85ea) ;;
      portable:f18a07a4ddd6179db441992badc93706b72db43dad155bbbf4971e199ddb011d6dfb0acb40baf0dfd3d3f3fd91bf893017ce6f15cf182520ed9633e998a3f1d975eae9e7ec9a65031d5c5589126126f8210aa3b9710218d2418d25e83869d0bd) [ "$current" = GameHub-Portable-1.3.1 ] || fail 'Unknown portable edition.';;
      *) fail 'Unrecognized or modified Game Hub 1.3.1. Nothing overwritten.';;
    esac
    say "Verified $kind 1.3.1. Upgrade to 1.3.2 will keep active media, settings and updates."
    [ "$action" != check ] || return 0
    gt_idle
    payload
    ucode "$stage/usr/share/rpcd/ucode/gamehub" >/dev/null
    sh -n "$stage/usr/libexec/gamehub"
    snapshot "$stage/rescue"
    mkdir "$patch"
    rescue=upgrade
    cp -Rp "$stage/rescue" "$patch/old"
    cp "$stage/rescue.sha" "$patch/old.sha"
    (cd "$patch/old"; sha256sum -c "$patch/old.sha" >/dev/null) || fail 'Invalid rollback copy.'
    if [ "$kind" = usb ]; then legacy_adapter; fi
    (cd "$stage"; sh usr/libexec/gamehub preflight) || fail 'GT rules are not supported.'
    replace_gt "$stage" "$gtfiles" || fail 'Copy error.'
    (cd "$stage"; sha256sum $gtfiles) >"$patch/current.sha"
    (cd /; sha256sum -c "$patch/current.sha" >/dev/null) || fail 'Copy verification failed.'
    if [ "$kind" = portable ]; then
        (cd /; sha256sum $items; find usr/share/gamehub131 -type f | while read -r f; do sha256sum "$f"; done) >"$db/manifest"
        echo GameHub-Portable-1.3.2 >"$db/portable"
    else
        (cd /; sha256sum etc/gamehub131/gt132/legacy etc/gamehub131/gt132/device) >>"$patch/current.sha"
    fi
    gt_api 1.3.2 || fail 'API check failed.'
    rescue=''
    say '1.3.2 ready. GT is off. Use -Action Rollback to restore 1.3.1.'
}
