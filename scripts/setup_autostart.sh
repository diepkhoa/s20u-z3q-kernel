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

# Tat giao dien Android (stop) de giai phong RAM sau khi boot:
#   0 = Giu Android UI (khuyen nghi khi dang cai dat & test Docker)
#   1 = Tat Android UI (Headless 24/7 giai phong ~11GB RAM)
HEADLESS_STOP=0

# Tu dong bat container Droidspaces neu da cai CLI
AUTO_START_DROIDSPACES=1
DROIDSPACES_CONTAINER="ubuntu"

# Tat Wi-Fi neu ban chi dung USB-LAN (0 = giu Wi-Fi, 1 = tat Wi-Fi)
DISABLE_WIFI=0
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
echo "=================================================="
echo "=== [$(date)] S20 Ultra Server Boot Triggered ==="
echo "=================================================="

CONF_FILE="/data/adb/s20u_server.conf"
POWER_MODE="battery_limit"
CHARGE_LIMIT=80
HEADLESS_STOP=0
AUTO_START_DROIDSPACES=1
DROIDSPACES_CONTAINER="ubuntu"
DISABLE_WIFI=0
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
settings put global low_power 0
settings put global low_power_trigger_level 0
settings put global stay_on_while_plugged_in 7
if [ -w /sys/power/wake_lock ]; then
    echo "s20u_server" > /sys/power/wake_lock 2>/dev/null || true
fi

# 3. Bat IP Forwarding & Bridge Netfilter cho Docker / Droidspaces
echo "[3/6] Bat IP Forwarding & Bridge Netfilter..."
echo 1 > /proc/sys/net/ipv4/ip_forward
echo 1 > /proc/sys/net/ipv4/conf/all/forwarding
if [ -d /proc/sys/net/bridge ]; then
    echo 1 > /proc/sys/net/bridge/bridge-nf-call-iptables 2>/dev/null || true
    echo 1 > /proc/sys/net/bridge/bridge-nf-call-ip6tables 2>/dev/null || true
fi

# 4. Tat phan cung thua de giam nhiet
echo "[4/6] Tat Bluetooth va NFC..."
service call bluetooth_manager 8 >/dev/null 2>&1 || true
svc nfc disable >/dev/null 2>&1 || true
if [ "$DISABLE_WIFI" = "1" ]; then
    svc wifi disable >/dev/null 2>&1 || true
fi

# 5. Khoi dong container Droidspaces (neu da cai)
echo "[5/6] Kiem tra Droidspaces..."
if [ "$AUTO_START_DROIDSPACES" = "1" ] && command -v droidspaces >/dev/null 2>&1; then
    droidspaces start "$DROIDSPACES_CONTAINER" || echo "Droidspaces start failed"
else
    echo "Bo qua Droidspaces (chua cai CLI hoac da tat trong conf)"
fi

# 6. Tuy chon tat Android UI (chi khi HEADLESS_STOP=1)
if [ "$HEADLESS_STOP" = "1" ]; then
    echo "[6/6] HEADLESS_STOP=1 -> Tat Android UI de giai phong RAM..."
    sleep 5
    stop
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
settings put global low_power 0
settings put global low_power_trigger_level 0
settings put global stay_on_while_plugged_in 7
[ -w /sys/power/wake_lock ] && echo "s20u_server" > /sys/power/wake_lock 2>/dev/null || true
echo 1 > /proc/sys/net/ipv4/ip_forward
echo 1 > /proc/sys/net/ipv4/conf/all/forwarding
if [ -d /proc/sys/net/bridge ]; then
    echo 1 > /proc/sys/net/bridge/bridge-nf-call-iptables 2>/dev/null || true
    echo 1 > /proc/sys/net/bridge/bridge-nf-call-ip6tables 2>/dev/null || true
fi

echo "=================================================="
echo " CAI DAT THANH CONG!"
echo " - Cau hinh: $CONF_FILE"
echo " - Boot script: $BOOT_SCRIPT"
echo " - Kiem tra pin: $CHARGE_SCRIPT status"
echo " - Log boot: /data/adb/s20u_boot.log"
echo "=================================================="
