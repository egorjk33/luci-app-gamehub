# Run the portable upgrader in a separate shell so its EXIT trap has released
# the install lock before starting the monitor. Do not stop a running match.
set -eu
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
mode=__ACTION__
if [ "$mode" = upgrade ]; then
    if [ -d /var/run/gamehub/session ] && ! grep -qx 'active auto smart' /var/run/gamehub/state; then
        echo 'STOP: Stop the previous GT mode in Game Hub first. Leave Zapret running.'
        exit 1
    fi
    [ -f /etc/gamehub131/gt132/legacy ] || [ -f /etc/gamehub131/device ] || { echo 'STOP: Existing Game Hub required.'; exit 1; }
fi
sh -s <<'HUB_INSTALLER'
@BODY@
HUB_INSTALLER
if [ "$mode" = upgrade ]; then
    if [ ! -d /var/run/gamehub/session ]; then
        r=$(/usr/libexec/gamehub start auto smart)
        [ "$r" = ok ] || { echo "Router updated. GT did not start ($r). Check Game Hub."; exit 1; }
    fi
    for i in $(seq 1 45); do
        if grep -qx 'active auto smart' /var/run/gamehub/state &&
           [ -L /etc/rc.d/S97gamehub-gt ] &&
           nft list chain ip gh_gt1 inbound >/dev/null 2>&1; then
            echo 'GT-AUTO-OK: Direct -> GT1 -> GT2 -> GT3 -> GT4. Boot enabled.'
            break
        fi
        [ -d /var/run/gamehub/session ] && [ "$i" -lt 45 ] || {
            echo "Router updated. GT is not ready yet. State: $(cut -d' ' -f1 /var/run/gamehub/state)."
            exit 1
        }
        sleep 1
    done
    if ! ubus -S list gamehubwifi 2>/dev/null | grep -qx gamehubwifi; then
        echo 'NOTE: Country selection needs the Game Hub Premium add-on.'
    fi
    if ! awk '$2=="0101A8C0:45E3" && $4=="0A"{ok=1} END{exit !ok}' /proc/net/tcp; then
        echo 'NOTE: The router SOCKS service is not listening on 192.168.1.1:17891. Check ghchrome.'
    fi
fi
echo "DESKTOP-OK-$mode"
