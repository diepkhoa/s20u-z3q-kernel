#!/system/bin/sh
set -eu

ADB_DIR="/data/adb"
SERVICE_DIR="$ADB_DIR/service.d"
BIN_DIR="$ADB_DIR/bin"
CONF_FILE="$ADB_DIR/s20u_server.conf"
BOOT_SCRIPT="$SERVICE_DIR/s20u_server_boot.sh"
CHARGE_SCRIPT="$BIN_DIR/s20u_charge_limit.sh"

echo "=== Thiet lap Server, Limit Sac & Docker Prep cho S20 Ultra ==="

mkdir -p "$SERVICE_DIR" "$BIN_DIR"

# 1. Tao file cau hinh mac dinh neu chua co (nguoi dung co the sua truc tiep)
if [ ! -f "$CONF_FILE" ]; then
    cat << 'CONF_EOF' > "$CONF_FILE"
# Che do nguon:
#   battery_limit : Dung pin that cam sac 24/7, gioi han muc sac CHARGE_LIMIT% (khuyen nghi)
#   psu_bypass    : Chi dung khi da mod nguon truc tiep khong pin (gia lap 100% AC)
POWER_MODE="battery_limit"

# Nguong gioi han sac (40..95). Khuyen nghi 75 hoac 80 cho server cam nguon 24/7
CHARGE_LIMIT=80

# Tat giao dien Android UI (zygote/surfaceflinger, GIU NGUYEN netd/adbd) sau khi boot:
#   0 = Giu Android UI (khuyen nghi khi dang cai dat & test Docker)
#   1 = Tat Android UI (Headless 24/7 giai phong ~3+ GB RAM cho AI/Docker)
HEADLESS_STOP=0

# Neu HEADLESS_STOP=1 va khong dung camera/loa/media Android, dat 1 de tat them HAL camera/audio/media
HEADLESS_STOP_MEDIA=0

# Tu dong bat container Droidspaces neu da cai CLI
AUTO_START_DROIDSPACES=1
DROIDSPACES_CONTAINER="AI-local-node"

# Tat Wi-Fi neu ban chi dung USB-LAN (0 = giu Wi-Fi, 1 = tat Wi-Fi)
DISABLE_WIFI=0

# Bat ADB qua TCP/IP (khong day & cau noi Debian -> Android host), dat 0 de tat
ADB_TCP_PORT=5555

# Chuyen tiep cong UDP tu Android host vao container NAT (vd NetBird P2P: "172.28.162.7:60015")
CONTAINER_UDP_FORWARD=""

# Giam swappiness (Samsung mac dinh 130) de uu tien giu model AI trong RAM vat ly truoc khi dung ZRAM
VM_SWAPPINESS=10
CONF_EOF
fi

# 2. Cai dat script quan ly limit sac
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
if [ -f "$SCRIPT_DIR/s20u_charge_limit.sh" ]; then
    cp "$SCRIPT_DIR/s20u_charge_limit.sh" "$CHARGE_SCRIPT"
else
    cat << 'CHG_EOF' > "$CHARGE_SCRIPT"
#!/system/bin/sh
BATT_DIR="/sys/class/power_supply/battery"
CONF_FILE="/data/adb/s20u_server.conf"
CHARGE_LIMIT=80
[ -f "$CONF_FILE" ] && . "$CONF_FILE"

apply_limit() {
    limit="${1:-$CHARGE_LIMIT}"
    settings put system adaptive_fast_charging 0 2>/dev/null || true
    settings put system super_fast_charging 0 2>/dev/null || true
    settings put system wireless_fast_charging 0 2>/dev/null || true
    [ -w "$BATT_DIR/batt_full_capacity" ] && echo "$limit" > "$BATT_DIR/batt_full_capacity"
    if [ -r "$BATT_DIR/capacity" ] && [ -w "$BATT_DIR/batt_slate_mode" ]; then
        cap=$(cat "$BATT_DIR/capacity" 2>/dev/null || echo 0)
        if [ "$cap" -gt $((limit + 2)) ]; then
            echo 1 > "$BATT_DIR/batt_slate_mode"
        else
            echo 0 > "$BATT_DIR/batt_slate_mode"
        fi
    fi
}

case "${1:-apply}" in
    loop)
        while true; do
            [ -f "$CONF_FILE" ] && . "$CONF_FILE"
            [ "${POWER_MODE:-battery_limit}" = "battery_limit" ] && apply_limit "$CHARGE_LIMIT" >/dev/null 2>&1 || true
            sleep 60
        done
        ;;
    status)
        for f in capacity status health temp voltage_now current_now batt_full_capacity batt_slate_mode; do
            [ -r "$BATT_DIR/$f" ] && echo "$f=$(cat "$BATT_DIR/$f")"
        done
        ;;
    *)
        [ "${1:-}" = "apply" ] && apply_limit "$CHARGE_LIMIT" || apply_limit "$1"
        ;;
esac
CHG_EOF
fi
chmod 755 "$CHARGE_SCRIPT"

# 3. Tao service.d script tu dong chay moi lan khoi dong
cat << 'BOOT_EOF' > "$BOOT_SCRIPT"
#!/system/bin/sh
exec > /data/adb/s20u_boot.log 2>&1
if [ -n "${ADB_TCP_PORT:-}" ] && [ "$ADB_TCP_PORT" -gt 0 ] 2>/dev/null; then
    if [ "$(getprop service.adb.tcp.port)" != "$ADB_TCP_PORT" ]; then
        setprop service.adb.tcp.port "$ADB_TCP_PORT"
        setprop ctl.restart adbd
    fi
fi

echo "=================================================="
echo "=== [$(date)] S20 Ultra Server Boot Triggered ==="
if [ -n "${ADB_TCP_PORT:-}" ] && [ "$ADB_TCP_PORT" -gt 0 ] 2>/dev/null; then
    if [ "$(getprop service.adb.tcp.port)" != "$ADB_TCP_PORT" ]; then
        setprop service.adb.tcp.port "$ADB_TCP_PORT"
        setprop ctl.restart adbd
    fi
fi

echo "=================================================="

CONF_FILE="/data/adb/s20u_server.conf"
POWER_MODE="battery_limit"
CHARGE_LIMIT=80
HEADLESS_STOP=0
HEADLESS_STOP_MEDIA=0
AUTO_START_DROIDSPACES=1
DROIDSPACES_CONTAINER="AI-local-node"
DISABLE_WIFI=0
ADB_TCP_PORT=5555
CONTAINER_UDP_FORWARD=""
VM_SWAPPINESS=10
[ -f "$CONF_FILE" ] && . "$CONF_FILE"

# Doi he thong boot xong han (tranh ghi settings qua som)
until [ "$(getprop sys.boot_completed)" = "1" ]; do
    sleep 2
done
sleep 5

# 1. Quan ly nguon & gioi han sac
echo "[1/6] Cau hinh nguon (POWER_MODE=$POWER_MODE, CHARGE_LIMIT=$CHARGE_LIMIT)..."
if [ "$POWER_MODE" = "psu_bypass" ]; then
    dumpsys battery set level 100
    dumpsys battery set status 2
    dumpsys battery set ac 1
    dumpsys battery set usb 0
    dumpsys battery set wireless 0
else
    dumpsys battery reset >/dev/null 2>&1 || true
    /data/adb/bin/s20u_charge_limit.sh "$CHARGE_LIMIT" || true
    # Chay nen kiem tra moi 60s de nha batt_slate_mode neu pin tu muc cao ha ve nguong
    pkill -f "s20u_charge_limit.sh loop" >/dev/null 2>&1 || true
    nohup /data/adb/bin/s20u_charge_limit.sh loop >/dev/null 2>&1 &
fi

# 2. Tat Doze Mode & giu CPU/Mang thuc khi cam nguon
echo "[2/6] Vo hieu hoa Doze Mode & giu WakeLock..."
dumpsys deviceidle disable >/dev/null 2>&1 || true
settings put global low_power 0 2>/dev/null || true
settings put global low_power_trigger_level 0 2>/dev/null || true
settings put global stay_on_while_plugged_in 7 2>/dev/null || true
if [ -w /sys/power/wake_lock ]; then
    echo "s20u_server" > /sys/power/wake_lock 2>/dev/null || true
fi
if [ -n "${VM_SWAPPINESS:-}" ] && [ -w /proc/sys/vm/swappiness ]; then
    echo "$VM_SWAPPINESS" > /proc/sys/vm/swappiness 2>/dev/null || true
fi

# 3. Bat IP Forwarding, Bridge Netfilter & UDP Forward (cho NetBird P2P trong container NAT)
echo "[3/6] Bat IP Forwarding & Bridge Netfilter..."
echo 1 > /proc/sys/net/ipv4/ip_forward
echo 1 > /proc/sys/net/ipv4/conf/all/forwarding
if [ -d /proc/sys/net/bridge ]; then
    echo 1 > /proc/sys/net/bridge/bridge-nf-call-iptables 2>/dev/null || true
    echo 1 > /proc/sys/net/bridge/bridge-nf-call-ip6tables 2>/dev/null || true
fi
for fwd in ${CONTAINER_UDP_FORWARD:-}; do
    f_ip="${fwd%:*}"
    f_port="${fwd##*:}"
    if [ -n "$f_ip" ] && [ -n "$f_port" ] && [ "$f_ip" != "$f_port" ]; then
        iptables -t nat -C PREROUTING ! -i ds-br0 -p udp --dport "$f_port" -j DNAT --to-destination "${f_ip}:${f_port}" 2>/dev/null || \
        iptables -t nat -I PREROUTING 1 ! -i ds-br0 -p udp --dport "$f_port" -j DNAT --to-destination "${f_ip}:${f_port}" 2>/dev/null || true
        echo "  DNAT UDP :$f_port -> ${f_ip}:${f_port}"
    fi
done

# 4. Tat phan cung thua de giam nhiet & bat ADB TCP neu duoc cau hinh
echo "[4/6] Tat Bluetooth/NFC va cau hinh ADB TCP ($ADB_TCP_PORT)..."
service call bluetooth_manager 8 >/dev/null 2>&1 || true
svc nfc disable >/dev/null 2>&1 || true
if [ "$DISABLE_WIFI" = "1" ]; then
    svc wifi disable >/dev/null 2>&1 || true
fi
if [ -n "${ADB_TCP_PORT:-}" ] && [ "$ADB_TCP_PORT" -gt 0 ] 2>/dev/null; then
    if [ "$(getprop service.adb.tcp.port)" != "$ADB_TCP_PORT" ]; then
        setprop service.adb.tcp.port "$ADB_TCP_PORT"
        setprop ctl.restart adbd
        sleep 2
    fi
fi

# 5. Khoi dong container Droidspaces (neu da cai CLI)
echo "[5/6] Kiem tra Droidspaces ($DROIDSPACES_CONTAINER)..."
DS_BIN=""
if command -v droidspaces >/dev/null 2>&1; then
    DS_BIN="$(command -v droidspaces)"
elif [ -x /data/local/Droidspaces/bin/droidspaces ]; then
    DS_BIN="/data/local/Droidspaces/bin/droidspaces"
fi

if [ "$AUTO_START_DROIDSPACES" = "1" ] && [ -n "$DS_BIN" ]; then
    DS_CONF="/data/local/Droidspaces/Containers/$DROIDSPACES_CONTAINER/container.config"
    # Cho toi da 10s phong truong hop droidspaces daemon dang tu khoi dong container (run_at_boot)
    sleep 3
    if ! "$DS_BIN" show 2>/dev/null | grep -F "$DROIDSPACES_CONTAINER" >/dev/null 2>&1; then
        if [ -f "$DS_CONF" ]; then
            "$DS_BIN" --config "$DS_CONF" start || echo "Droidspaces start failed"
        else
            "$DS_BIN" -n "$DROIDSPACES_CONTAINER" start || echo "Droidspaces start failed"
        fi
    else
        echo "Container $DROIDSPACES_CONTAINER da dang chay."
    fi
else
    echo "Bo qua Droidspaces (chua cai CLI hoac da tat trong conf)"
fi

# 6. Tuy chon tat Android UI an toan (chi dung zygote/surfaceflinger, GIU NGUYEN netd/adbd)
stop_android_ui_safe() {
    # Chuyen USB gadget ve adb thuan de tranh dwc3 bao loi -19 moi giay khi MtpService tat
    setprop sys.usb.config adb 2>/dev/null || true
    stop surfaceflinger >/dev/null 2>&1 || true
    stop zygote_secondary >/dev/null 2>&1 || true
    stop zygote >/dev/null 2>&1 || true
    if [ "${HEADLESS_STOP_MEDIA:-0}" = "1" ]; then
        for s in sec-camera-provider-4-0 cameraserver audioserver media media.swcodec mediaextractor; do
            stop "$s" >/dev/null 2>&1 || true
        done
    fi
    sleep 2
    sync
    echo 3 > /proc/sys/vm/drop_caches 2>/dev/null || true
}

start_android_ui_safe() {
    start surfaceflinger >/dev/null 2>&1 || true
    start zygote_secondary >/dev/null 2>&1 || true
    start zygote >/dev/null 2>&1 || true
}

has_default_route() {
    ip route get 1.1.1.1 >/dev/null 2>&1
}

if [ "$HEADLESS_STOP" = "1" ]; then
    echo "[6/6] HEADLESS_STOP=1 -> Cho mang & container on dinh truoc khi tat UI..."
    w=0
    while [ "$w" -lt 30 ]; do
        has_default_route && break
        sleep 2
        w=$((w + 2))
    done
    sleep 3
    stop_android_ui_safe
    echo "Da tat Android UI (zygote/surfaceflinger), giu nguyen netd & adbd."

    # Watchdog tu phuc hoi Wi-Fi/DHCP neu mat route ra ngoai khi dang headless
    if [ -r /dev/.s20u_watchdog.pid ]; then
        kill "$(cat /dev/.s20u_watchdog.pid)" 2>/dev/null || true
    fi
    (
        while true; do
            sleep 120
            [ -f "$CONF_FILE" ] && . "$CONF_FILE"
            [ "${HEADLESS_STOP:-0}" = "1" ] || continue
            [ "$(getprop init.svc.zygote)" = "stopped" ] || continue
            if ! has_default_route; then
                sleep 30
                has_default_route && continue
                echo "[$(date)] [watchdog] Mat ket noi mang -> Bat tam Android UI de ket noi lai..."
                start_android_ui_safe
                rw=0
                while [ "$rw" -lt 60 ]; do
                    has_default_route && break
                    sleep 3
                    rw=$((rw + 3))
                done
                sleep 15
                if [ ! -f /dev/.s20u_ui_manual_on ]; then
                    echo "[$(date)] [watchdog] Mang da phuc hoi -> Tat lai Android UI."
                    stop_android_ui_safe
                fi
            fi
        done
    ) >/dev/null 2>&1 &
    echo "$!" > /dev/.s20u_watchdog.pid
else
    echo "[6/6] HEADLESS_STOP=0 -> Giu Android UI hoat dong."
fi

echo "=== [$(date)] S20 Ultra Server Boot Setup Hoan Tat ==="
BOOT_EOF
chmod 755 "$BOOT_SCRIPT"

# 4. Ap dung ngay cac thiet lap khong pha UI ngay bay gio
echo "=== Dang ap dung cau hinh ngay lap tuc (khong can reboot) ==="
. "$CONF_FILE"
if [ "${POWER_MODE:-battery_limit}" = "battery_limit" ]; then
    "$CHARGE_SCRIPT" "$CHARGE_LIMIT"
fi
dumpsys deviceidle disable >/dev/null 2>&1 || true
settings put global low_power 0 2>/dev/null || true
settings put global low_power_trigger_level 0 2>/dev/null || true
settings put global stay_on_while_plugged_in 7 2>/dev/null || true
[ -w /sys/power/wake_lock ] && echo "s20u_server" > /sys/power/wake_lock 2>/dev/null || true
[ -n "${VM_SWAPPINESS:-10}" ] && [ -w /proc/sys/vm/swappiness ] && echo "${VM_SWAPPINESS:-10}" > /proc/sys/vm/swappiness 2>/dev/null || true
echo 1 > /proc/sys/net/ipv4/ip_forward
echo 1 > /proc/sys/net/ipv4/conf/all/forwarding
if [ -d /proc/sys/net/bridge ]; then
    echo 1 > /proc/sys/net/bridge/bridge-nf-call-iptables 2>/dev/null || true
    echo 1 > /proc/sys/net/bridge/bridge-nf-call-ip6tables 2>/dev/null || true
fi

if [ -n "${ADB_TCP_PORT:-}" ] && [ "$ADB_TCP_PORT" -gt 0 ] 2>/dev/null; then
    if [ "$(getprop service.adb.tcp.port)" != "$ADB_TCP_PORT" ]; then
        setprop service.adb.tcp.port "$ADB_TCP_PORT"
        setprop ctl.restart adbd
    fi
fi

echo "=================================================="
echo " CAI DAT THANH CONG!"
echo " - Cau hinh: $CONF_FILE"
echo " - Boot script: $BOOT_SCRIPT"
echo " - Kiem tra pin: $CHARGE_SCRIPT status"
echo " - Log boot: /data/adb/s20u_boot.log"
echo "=================================================="
