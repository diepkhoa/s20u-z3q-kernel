#!/system/bin/sh
# S20 Ultra Headless Network Watchdog, Periodic DHCP Renew & NetBird UDP DNAT Guard
# Supports both Wi-Fi (wlan0) and USB-to-LAN (eth0/enx*) seamlessly.

CONF_FILE="/data/adb/s20u_server.conf"
LOG_FILE="/data/adb/s20u_watchdog.log"
PID_FILE="/dev/.s20u_watchdog.pid"
UDHCPC_SCRIPT="/data/adb/bin/s20u_udhcpc_noop.sh"
WPA_CLI="/vendor/bin/wpa_cli"
WPA_SOCK="/data/vendor/wifi/wpa/sockets"
HOSTNAME_DHCP="Galaxy-S20-Ultra-5G"

# Find busybox with udhcpc
BUSYBOX=""
for b in /data/adb/ksu/bin/busybox /data/adb/magisk/busybox /data/adb/ap/bin/busybox /system/bin/busybox; do
    if [ -x "$b" ]; then
        BUSYBOX="$b"
        break
    fi
done

log_msg() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$LOG_FILE"
    if [ -f "$LOG_FILE" ]; then
        lines=$(wc -l < "$LOG_FILE" 2>/dev/null || echo 0)
        if [ "$lines" -gt 250 ]; then
            tail -n 200 "$LOG_FILE" > "${LOG_FILE}.tmp" 2>/dev/null && mv "${LOG_FILE}.tmp" "$LOG_FILE"
        fi
    fi
}

stop_android_ui_safe() {
    setprop sys.usb.config adb 2>/dev/null || true
    stop surfaceflinger >/dev/null 2>&1 || true
    stop zygote_secondary >/dev/null 2>&1 || true
    stop zygote >/dev/null 2>&1 || true
    if [ "${HEADLESS_STOP_MEDIA:-0}" = "1" ]; then
        for s in powersnd vendor.audio-hal vendor.adsprpcd_audiopd sec-camera-provider-4-0 cameraserver audioserver media media.swcodec mediaextractor; do
            stop "$s" >/dev/null 2>&1 || true
        done
    else
        stop powersnd >/dev/null 2>&1 || true
    fi
    pkill -9 crash_dump32 >/dev/null 2>&1 || true
    pkill -9 crash_dump64 >/dev/null 2>&1 || true
    sleep 2
    sync
    echo 3 > /proc/sys/vm/drop_caches 2>/dev/null || true
}

start_android_ui_safe() {
    start surfaceflinger >/dev/null 2>&1 || true
    start zygote_secondary >/dev/null 2>&1 || true
    start zygote >/dev/null 2>&1 || true
}

# Re-ensure IP forwarding & CONTAINER_UDP_FORWARD DNAT (netd restart flushes nat PREROUTING)
ensure_container_udp_forward() {
    if [ "$(cat /proc/sys/net/ipv4/ip_forward 2>/dev/null)" != "1" ]; then
        echo 1 > /proc/sys/net/ipv4/ip_forward 2>/dev/null || true
        echo 1 > /proc/sys/net/ipv4/conf/all/forwarding 2>/dev/null || true
    fi
    for fwd in ${CONTAINER_UDP_FORWARD:-}; do
        f_ip="${fwd%:*}"
        f_port="${fwd##*:}"
        if [ -n "$f_ip" ] && [ -n "$f_port" ] && [ "$f_ip" != "$f_port" ]; then
            if ! iptables -t nat -C PREROUTING ! -i ds-br0 -p udp --dport "$f_port" -j DNAT --to-destination "${f_ip}:${f_port}" 2>/dev/null; then
                if iptables -t nat -I PREROUTING 1 ! -i ds-br0 -p udp --dport "$f_port" -j DNAT --to-destination "${f_ip}:${f_port}" 2>/dev/null; then
                    log_msg "[NAT] Restored DNAT UDP :$f_port -> ${f_ip}:${f_port}"
                fi
            fi
        fi
    done
}

# If netd restarted while headless, Android host loses its default ip rule while
# table 1009 (or eth table) still holds the valid default route. Restore pref 22000.
repair_host_ip_rule() {
    ip route get 1.1.1.1 >/dev/null 2>&1 && return 0
    cand=$(ip -4 route show table all 2>/dev/null | awk '
        $1 == "default" && $2 == "via" {
            gw=""; dev=""; tbl=""
            for (i=1; i<=NF; i++) {
                if ($i == "via") gw=$(i+1)
                if ($i == "dev") dev=$(i+1)
                if ($i == "table") tbl=$(i+1)
            }
            if (dev != "" && dev !~ /^(lo|dummy|ds-br)/ && tbl ~ /^[0-9]+$/) {
                print tbl, dev, gw
                exit
            }
        }')
    [ -z "$cand" ] && return 1
    set -- $cand
    tbl="$1"; dev="$2"; gw="$3"
    ip -4 addr show dev "$dev" 2>/dev/null | grep -q "inet " || return 1
    if ! ip rule show 2>/dev/null | grep -qE "^22000:.*lookup ${tbl}\b"; then
        ip rule del pref 22000 >/dev/null 2>&1 || true
        if ip rule add pref 22000 lookup "$tbl" 2>/dev/null; then
            log_msg "[ROUTE] Restored host ip rule: pref 22000 lookup $tbl (dev=$dev, gw=$gw)"
            return 0
        fi
    fi
    return 1
}

get_net_info() {
    NET_GW=""
    NET_DEV=""
    NET_SRC=""
    rline=$(ip route get 1.1.1.1 2>/dev/null | head -n 1)
    if [ -z "$rline" ]; then
        repair_host_ip_rule >/dev/null 2>&1 || true
        rline=$(ip route get 1.1.1.1 2>/dev/null | head -n 1)
    fi
    [ -z "$rline" ] && return 1
    set -- $rline
    while [ $# -gt 0 ]; do
        case "$1" in
            via) shift; NET_GW="$1" ;;
            dev) shift; NET_DEV="$1" ;;
            src) shift; NET_SRC="$1" ;;
        esac
        shift 2>/dev/null || break
    done
    [ -n "$NET_DEV" ] || return 1
    return 0
}

has_real_network() {
    get_net_info || return 1
    if [ -n "$NET_GW" ]; then
        ping -c 2 -W 2 "$NET_GW" >/dev/null 2>&1 && return 0
    fi
    ping -c 1 -W 2 1.1.1.1 >/dev/null 2>&1 && return 0
    return 1
}

renew_dhcp_lease() {
    [ -n "$BUSYBOX" ] || return 1
    [ -x "$UDHCPC_SCRIPT" ] || return 1
    get_net_info || return 1
    [ -n "$NET_DEV" ] && [ -n "$NET_SRC" ] || return 1
    case "$NET_DEV" in
        lo|dummy*|ds-br*) return 1 ;;
    esac
    out=$("$BUSYBOX" udhcpc -n -q -f -t 3 -T 2 -i "$NET_DEV" -r "$NET_SRC" \
        -x "hostname:${HOSTNAME_DHCP}" -s "$UDHCPC_SCRIPT" 2>&1)
    rc=$?
    if [ "$rc" -eq 0 ]; then
        log_msg "[DHCP] Renew OK on $NET_DEV ($NET_SRC)"
        return 0
    else
        log_msg "[DHCP] Renew FAILED on $NET_DEV ($NET_SRC): $(echo "$out" | tail -n 1)"
        return 1
    fi
}

wait_wpa_completed() {
    max_s="${1:-12}"
    waited=0
    while [ "$waited" -lt "$max_s" ]; do
        st=$("$WPA_CLI" -i wlan0 -p "$WPA_SOCK" status 2>/dev/null | awk -F= '$1=="wpa_state"{print $2; exit}')
        if [ "$st" = "COMPLETED" ]; then
            return 0
        fi
        sleep 2
        waited=$((waited + 2))
    done
    return 1
}

echo "$$" > "$PID_FILE"
log_msg "Watchdog started (pid=$$, busybox=${BUSYBOX:-none})"

WATCHDOG_INTERVAL=60
DHCP_RENEW_INTERVAL=14400
last_dhcp_ts=$(date +%s)

while true; do
    sleep "$WATCHDOG_INTERVAL"

    HEADLESS_STOP=0
    HEADLESS_STOP_MEDIA=0
    CONTAINER_UDP_FORWARD=""
    [ -f "$CONF_FILE" ] && . "$CONF_FILE"
    [ "${HEADLESS_STOP:-0}" = "1" ] || continue
    [ "$(getprop init.svc.zygote)" = "stopped" ] || continue

    if has_real_network; then
        ensure_container_udp_forward
        now_ts=$(date +%s)
        elapsed=$((now_ts - last_dhcp_ts))
        if [ "$elapsed" -ge "$DHCP_RENEW_INTERVAL" ]; then
            if renew_dhcp_lease; then
                last_dhcp_ts="$now_ts"
            else
                last_dhcp_ts=$((now_ts - DHCP_RENEW_INTERVAL + 600))
            fi
        fi
        continue
    fi

    # Double-check after 15s to avoid false positive during brief jitter
    log_msg "[WARN] Ping check failed (dev=${NET_DEV:-none}, gw=${NET_GW:-none}) -> rechecking in 15s..."
    sleep 15
    if has_real_network; then
        ensure_container_udp_forward
        log_msg "[INFO] Network self-recovered on recheck."
        continue
    fi

    # TIER 1: Zero-UI Wi-Fi recovery (2 attempts + host ip rule + DNAT repair)
    if [ "${NET_DEV:-wlan0}" = "wlan0" ] && [ -x "$WPA_CLI" ] && [ -d "$WPA_SOCK" ]; then
        t1_ok=0
        for attempt in 1 2; do
            if [ "$attempt" -eq 1 ]; then
                log_msg "[TIER-1] Attempt 1: wpa_cli reassociate on wlan0..."
                "$WPA_CLI" -i wlan0 -p "$WPA_SOCK" reassociate >/dev/null 2>&1 || true
                wait_wpa_completed 12 || true
            else
                log_msg "[TIER-1] Attempt 2: wpa_cli disconnect + reconnect on wlan0..."
                "$WPA_CLI" -i wlan0 -p "$WPA_SOCK" disconnect >/dev/null 2>&1 || true
                sleep 2
                "$WPA_CLI" -i wlan0 -p "$WPA_SOCK" enable_network 0 >/dev/null 2>&1 || true
                "$WPA_CLI" -i wlan0 -p "$WPA_SOCK" reconnect >/dev/null 2>&1 || true
                wait_wpa_completed 15 || true
            fi
            repair_host_ip_rule >/dev/null 2>&1 || true
            if has_real_network; then
                ensure_container_udp_forward
                log_msg "[TIER-1] Wi-Fi recovered on attempt $attempt without starting Android UI!"
                renew_dhcp_lease && last_dhcp_ts=$(date +%s)
                t1_ok=1
                break
            fi
        done
        [ "$t1_ok" -eq 1 ] && continue
        log_msg "[TIER-1] Both attempts failed -> escalating to TIER-2."
    fi

    # TIER 2: Full recovery via Android UI (last resort)
    log_msg "[TIER-2] Starting Android UI temporarily to restore network & DHCP..."
    start_android_ui_safe
    rw=0
    recovered=0
    while [ "$rw" -lt 90 ]; do
        if has_real_network; then
            recovered=1
            break
        fi
        sleep 3
        rw=$((rw + 3))
    done

    if [ "$recovered" -eq 1 ]; then
        sleep 15
        ensure_container_udp_forward
        last_dhcp_ts=$(date +%s)
        if [ ! -f /dev/.s20u_ui_manual_on ]; then
            log_msg "[TIER-2] Network restored (${NET_DEV}/${NET_SRC}) -> Stopping Android UI."
            stop_android_ui_safe
        else
            log_msg "[TIER-2] Network restored, keeping UI on (/dev/.s20u_ui_manual_on present)."
        fi
    else
        log_msg "[TIER-2] Still no network after 90s -> Stopping UI & cooling down 5m."
        if [ ! -f /dev/.s20u_ui_manual_on ]; then
            stop_android_ui_safe
        fi
        sleep 240
    fi
done
