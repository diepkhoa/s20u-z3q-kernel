#!/system/bin/sh
set -eu

ADB_DIR="/data/adb"
SERVICE_DIR="$ADB_DIR/service.d"
BIN_DIR="$ADB_DIR/bin"
CONF_FILE="$ADB_DIR/s20u_server.conf"
CPU_CONF_FILE="$ADB_DIR/s20u_cpu_cap.conf"
BOOT_SCRIPT="$SERVICE_DIR/s20u_server_boot.sh"
CPU_BOOT_SCRIPT="$SERVICE_DIR/s20u_cpu_cap.sh"
CHARGE_SCRIPT="$BIN_DIR/s20u_charge_limit.sh"
CPU_SCRIPT="$BIN_DIR/s20u_cpu_cap.sh"
WATCHDOG_SCRIPT="$BIN_DIR/s20u_net_watchdog.sh"
UDHCPC_SCRIPT="$BIN_DIR/s20u_udhcpc_noop.sh"
RAW_BASE="https://raw.githubusercontent.com/diepkhoa/s20u-z3q-kernel/main/scripts"

echo "=== Thiet lap Server, Limit Sac 50-60%, Watchdog & CPU Cap cho S20 Ultra ==="

mkdir -p "$SERVICE_DIR" "$BIN_DIR" "$ADB_DIR/backups"

# 1. Tao file cau hinh mac dinh neu chua co (nguoi dung co the sua truc tiep)
if [ ! -f "$CONF_FILE" ]; then
    cat << 'CONF_EOF' > "$CONF_FILE"
# Che do nguon:
#   battery_limit : Dung pin that cam sac 24/7, gioi han muc sac CHARGE_MIN..CHARGE_LIMIT% (khuyen nghi)
#   psu_bypass    : Chi dung khi da mod nguon truc tiep khong pin (gia lap 100% AC)
POWER_MODE="battery_limit"

# Nguong gioi han sac (hysteresis 50-60% toi uu tuoi tho pin khi cam nguon 24/7)
CHARGE_LIMIT=60
CHARGE_MIN=50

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

if [ ! -f "$CPU_CONF_FILE" ]; then
    cat << 'CPU_CONF_EOF' > "$CPU_CONF_FILE"
# S20U CPU max frequency profile: 1.8 | 1.9 | 2.0 | 2.1 | 2.2 | 2.25 | max
# Khuyen nghi: "2.0" cho may zin, "max" cho may da mod tan nhiet nhom/quat
PROFILE="max"
CPU_CONF_EOF
fi

# 2. Cai dat cac helper script vao /data/adb/bin/
SCRIPT_DIR=""
if [ -f "$0" ]; then
    SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
fi

install_bin_script() {
    name="$1"
    dest="$2"
    if [ -n "$SCRIPT_DIR" ] && [ -f "$SCRIPT_DIR/$name" ]; then
        cp "$SCRIPT_DIR/$name" "$dest"
    elif command -v curl >/dev/null 2>&1; then
        curl -fsSL "$RAW_BASE/$name" -o "$dest"
    else
        echo "WARN: Khong tim thay $name cuc bo va khong co curl -> bo qua $dest"
        return 1
    fi
    chmod 755 "$dest"
}

install_bin_script "s20u_charge_limit.sh" "$CHARGE_SCRIPT"
install_bin_script "s20u_cpu_cap.sh" "$CPU_SCRIPT"
install_bin_script "s20u_net_watchdog.sh" "$WATCHDOG_SCRIPT"
if ! install_bin_script "s20u_udhcpc_noop.sh" "$UDHCPC_SCRIPT"; then
    cat << 'NOOP_EOF' > "$UDHCPC_SCRIPT"
#!/system/bin/sh
# No-op hook for busybox udhcpc: let Android netd keep IP/policy-routing untouched,
# only log DHCP lease renewal events.
exit 0
NOOP_EOF
    chmod 755 "$UDHCPC_SCRIPT"
fi

# 3. Tao service.d/s20u_cpu_cap.sh tu dong ap dung tran xung CPU sau boot
cat << 'CPU_BOOT_EOF' > "$CPU_BOOT_SCRIPT"
#!/system/bin/sh
until [ "$(getprop sys.boot_completed)" = "1" ]; do
    sleep 2
done
sleep 10
/data/adb/bin/s20u_cpu_cap.sh apply >/data/adb/s20u_cpu_cap.log 2>&1
CPU_BOOT_EOF
chmod 755 "$CPU_BOOT_SCRIPT"

# 4. Tao service.d/s20u_server_boot.sh tu dong chay moi lan khoi dong
cat << 'BOOT_EOF' > "$BOOT_SCRIPT"
#!/system/bin/sh
exec > /data/adb/s20u_boot.log 2>&1

delegate_cgroupv2_root() {
    [ -f /sys/fs/cgroup/cgroup.controllers ] || return 0
    local avail ctrl enabled="" failed=""
    avail="$(cat /sys/fs/cgroup/cgroup.controllers 2>/dev/null)"
    for ctrl in $avail; do
        case "$ctrl" in
            memory|pids|io|cpu|cpuset)
                if echo "+$ctrl" > /sys/fs/cgroup/cgroup.subtree_control 2>/dev/null; then
                    enabled="$enabled +$ctrl"
                else
                    failed="$failed +$ctrl"
                fi
                ;;
        esac
    done
    [ -n "$enabled" ] && echo "  cgroup v2 root delegated:${enabled}"
    [ -n "$failed" ] && echo "  WARN: failed to delegate cgroup v2 root:${failed}"
    return 0
}
delegate_cgroupv2_root

echo "=================================================="
echo "=== [$(date)] S20 Ultra Server Boot Triggered ==="
echo "=================================================="

CONF_FILE="/data/adb/s20u_server.conf"
POWER_MODE="battery_limit"
CHARGE_LIMIT=60
CHARGE_MIN=50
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
echo "[1/6] Cau hinh nguon (POWER_MODE=$POWER_MODE, CHARGE_MIN=$CHARGE_MIN, CHARGE_LIMIT=$CHARGE_LIMIT)..."
if [ "$POWER_MODE" = "psu_bypass" ]; then
    dumpsys battery set level 100
    dumpsys battery set status 2
    dumpsys battery set ac 1
    dumpsys battery set usb 0
    dumpsys battery set wireless 0
else
    dumpsys battery reset >/dev/null 2>&1 || true
    /data/adb/bin/s20u_charge_limit.sh "$CHARGE_LIMIT" "$CHARGE_MIN" || true
    # Chay nen kiem tra moi 60s de giu hysteresis 50-60% va nha batt_slate_mode khi ha ve nguong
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
delegate_cgroupv2_root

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
        for s in powersnd vendor.audio-hal vendor.adsprpcd_audiopd sec-camera-provider-4-0 cameraserver audioserver media media.swcodec mediaextractor; do
            stop "$s" >/dev/null 2>&1 || true
        done
    else
        stop powersnd >/dev/null 2>&1 || true
    fi
    sleep 2
    sync
    pkill -9 crash_dump32 >/dev/null 2>&1 || true
    pkill -9 crash_dump64 >/dev/null 2>&1 || true
    echo 3 > /proc/sys/vm/drop_caches 2>/dev/null || true
}

has_real_network() {
    gw=$(ip route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="via"){print $(i+1); exit}}')
    if [ -n "$gw" ]; then
        ping -c 1 -W 2 "$gw" >/dev/null 2>&1 && return 0
    fi
    ping -c 1 -W 2 1.1.1.1 >/dev/null 2>&1 && return 0
    return 1
}

if [ "$HEADLESS_STOP" = "1" ]; then
    echo "[6/6] HEADLESS_STOP=1 -> Cho mang & container on dinh truoc khi tat UI..."
    w=0
    while [ "$w" -lt 30 ]; do
        has_real_network && break
        sleep 2
        w=$((w + 2))
    done
    sleep 3
    stop_android_ui_safe
    echo "Da tat Android UI (zygote/surfaceflinger), giu nguyen netd & adbd."

    # Khoi dong watchdog mang + tu gia han DHCP + giu DNAT NetBird (ho tro Wi-Fi & USB-to-LAN)
    if [ -r /dev/.s20u_watchdog.pid ]; then
        kill "$(cat /dev/.s20u_watchdog.pid)" 2>/dev/null || true
    fi
    pkill -f "s20u_net_watchdog.sh" >/dev/null 2>&1 || true
    nohup /data/adb/bin/s20u_net_watchdog.sh </dev/null >/dev/null 2>&1 &
    echo "Da khoi dong s20u_net_watchdog.sh."
else
    echo "[6/6] HEADLESS_STOP=0 -> Giu Android UI hoat dong."
fi

echo "=== [$(date)] S20 Ultra Server Boot Setup Hoan Tat ==="
BOOT_EOF
chmod 755 "$BOOT_SCRIPT"

# 5. Ap dung ngay cac thiet lap khong pha UI ngay bay gio
echo "=== Dang ap dung cau hinh ngay lap tuc (khong can reboot) ==="
. "$CONF_FILE"
if [ "${POWER_MODE:-battery_limit}" = "battery_limit" ]; then
    "$CHARGE_SCRIPT" "${CHARGE_LIMIT:-60}" "${CHARGE_MIN:-50}"
fi
"$CPU_SCRIPT" apply >/dev/null 2>&1 || true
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
delegate_cgroupv2_root() {
    [ -f /sys/fs/cgroup/cgroup.controllers ] || return 0
    local avail ctrl enabled="" failed=""
    avail="$(cat /sys/fs/cgroup/cgroup.controllers 2>/dev/null)"
    for ctrl in $avail; do
        case "$ctrl" in
            memory|pids|io|cpu|cpuset)
                if echo "+$ctrl" > /sys/fs/cgroup/cgroup.subtree_control 2>/dev/null; then
                    enabled="$enabled +$ctrl"
                else
                    failed="$failed +$ctrl"
                fi
                ;;
        esac
    done
    [ -n "$enabled" ] && echo "  cgroup v2 root delegated:${enabled}"
    [ -n "$failed" ] && echo "  WARN: failed to delegate cgroup v2 root:${failed}"
    return 0
}
delegate_cgroupv2_root

if [ -n "${ADB_TCP_PORT:-}" ] && [ "$ADB_TCP_PORT" -gt 0 ] 2>/dev/null; then
    if [ "$(getprop service.adb.tcp.port)" != "$ADB_TCP_PORT" ]; then
        setprop service.adb.tcp.port "$ADB_TCP_PORT"
        setprop ctl.restart adbd
    fi
fi

echo "=================================================="
echo " CAI DAT THANH CONG!"
echo " - Cau hinh server: $CONF_FILE"
echo " - Cau hinh CPU:    $CPU_CONF_FILE"
echo " - Boot scripts:    $BOOT_SCRIPT, $CPU_BOOT_SCRIPT"
echo " - Watchdog mang:   $WATCHDOG_SCRIPT"
echo " - Kiem tra pin:    $CHARGE_SCRIPT status"
echo " - Kiem tra CPU:    $CPU_SCRIPT status"
echo " - Log boot/wd:     /data/adb/s20u_boot.log, /data/adb/s20u_watchdog.log"
echo "=================================================="
