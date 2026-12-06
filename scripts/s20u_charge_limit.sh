#!/system/bin/sh
# Quan ly gioi han sac cho Samsung Galaxy S20 Ultra (SM-G988N / z3q)
# Su dung sysfs cap kernel: batt_full_capacity + batt_slate_mode

BATT_DIR="/sys/class/power_supply/battery"
CONF_FILE="/data/adb/s20u_server.conf"

# Gia tri mac dinh
CHARGE_LIMIT=80

if [ -f "$CONF_FILE" ]; then
    # shellcheck disable=SC1090
    . "$CONF_FILE"
fi

show_status() {
    echo "=== Trang thai Pin & Sac S20 Ultra ==="
    for f in capacity status health temp voltage_now current_now batt_full_capacity batt_slate_mode store_mode; do
        if [ -r "$BATT_DIR/$f" ]; then
            val=$(cat "$BATT_DIR/$f" 2>/dev/null || echo "N/A")
            echo "  $f = $val"
        fi
    done
    echo "  super_fast_charging = $(settings get system super_fast_charging 2>/dev/null || echo N/A)"
    echo "  adaptive_fast_charging = $(settings get system adaptive_fast_charging 2>/dev/null || echo N/A)"
}

apply_limit() {
    limit="${1:-$CHARGE_LIMIT}"
    if [ "$limit" -lt 40 ] || [ "$limit" -gt 95 ] 2>/dev/null; then
        echo "ERROR: CHARGE_LIMIT ($limit) phai nam trong khoang 40..95"
        exit 1
    fi

    # 1. Tat sac nhanh / sac sieu nhanh de giu nhiet do thap khi chay 24/7
    settings put system adaptive_fast_charging 0 2>/dev/null || true
    settings put system super_fast_charging 0 2>/dev/null || true
    settings put system wireless_fast_charging 0 2>/dev/null || true

    # 2. Dat nguong bao ve pin cap kernel Samsung (ngat sac tai limit%, sac lai khi <= limit-2%)
    if [ -w "$BATT_DIR/batt_full_capacity" ]; then
        echo "$limit" > "$BATT_DIR/batt_full_capacity"
        echo "Da dat batt_full_capacity = ${limit}%"
    else
        echo "WARN: Khong ghi duoc $BATT_DIR/batt_full_capacity (can quyen root)"
    fi

    # 3. Neu pin hien tai cao hon nguong + 2%, tam bat batt_slate_mode=1 de xa nhe ve nguong
    if [ -r "$BATT_DIR/capacity" ] && [ -w "$BATT_DIR/batt_slate_mode" ]; then
        cap=$(cat "$BATT_DIR/capacity" 2>/dev/null || echo 0)
        if [ "$cap" -gt $((limit + 2)) ]; then
            echo 1 > "$BATT_DIR/batt_slate_mode"
            echo "Pin hien tai (${cap}%) > ${limit}% -> bat tam batt_slate_mode=1 de ha ve nguong"
        else
            echo 0 > "$BATT_DIR/batt_slate_mode"
        fi
    fi
}

case "${1:-apply}" in
    status)
        show_status
        ;;
    loop)
        # Vong lap nhe kiem tra moi 60s de tu nha batt_slate_mode khi pin da ve nguong
        while true; do
            if [ -f "$CONF_FILE" ]; then
                # shellcheck disable=SC1090
                . "$CONF_FILE"
            fi
            if [ "${POWER_MODE:-battery_limit}" = "battery_limit" ]; then
                apply_limit "$CHARGE_LIMIT" >/dev/null 2>&1 || true
            fi
            sleep 60
        done
        ;;
    *)
        if [ "${1:-}" = "apply" ]; then
            apply_limit "$CHARGE_LIMIT"
        else
            apply_limit "$1"
        fi
        show_status
        ;;
esac
