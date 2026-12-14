#!/system/bin/sh
# Quan ly gioi han sac voi hysteresis cho Samsung Galaxy S20 Ultra (SM-G988N / z3q)
# Su dung sysfs cap kernel: batt_full_capacity (hardware bypass) + batt_slate_mode (hysteresis)

BATT_DIR="/sys/class/power_supply/battery"
CONF_FILE="/data/adb/s20u_server.conf"
CHARGE_LIMIT=60
CHARGE_MIN=50
[ -f "$CONF_FILE" ] && . "$CONF_FILE"

apply_limit() {
    max_lim="${1:-$CHARGE_LIMIT}"
    min_lim="${2:-$CHARGE_MIN}"
    do_settings="${3:-0}"

    if [ "$do_settings" = "1" ]; then
        settings put system adaptive_fast_charging 0 2>/dev/null || true
        settings put system super_fast_charging 0 2>/dev/null || true
        settings put system wireless_fast_charging 0 2>/dev/null || true
    fi

    if [ -w "$BATT_DIR/batt_full_capacity" ]; then
        cur_full=$(cat "$BATT_DIR/batt_full_capacity" 2>/dev/null || echo "")
        [ "$cur_full" != "$max_lim" ] && echo "$max_lim" > "$BATT_DIR/batt_full_capacity"
    fi

    if [ -r "$BATT_DIR/capacity" ] && [ -w "$BATT_DIR/batt_slate_mode" ]; then
        cap=$(cat "$BATT_DIR/capacity" 2>/dev/null || echo 0)
        cur_slate=$(cat "$BATT_DIR/batt_slate_mode" 2>/dev/null || echo 0)
        if [ "$cap" -gt $((max_lim + 1)) ]; then
            [ "$cur_slate" != "1" ] && echo 1 > "$BATT_DIR/batt_slate_mode"
        elif [ "$cap" -le "$min_lim" ]; then
            [ "$cur_slate" != "0" ] && echo 0 > "$BATT_DIR/batt_slate_mode"
        fi
    fi
}

case "${1:-apply}" in
    loop)
        while true; do
            [ -f "$CONF_FILE" ] && . "$CONF_FILE"
            [ "${POWER_MODE:-battery_limit}" = "battery_limit" ] && apply_limit "$CHARGE_LIMIT" "${CHARGE_MIN:-50}" 0 >/dev/null 2>&1 || true
            sleep 60
        done
        ;;
    status)
        echo "CONF: CHARGE_MIN=${CHARGE_MIN:-50}% CHARGE_LIMIT=${CHARGE_LIMIT}% POWER_MODE=${POWER_MODE:-battery_limit}"
        for f in capacity status health temp voltage_now current_now batt_full_capacity batt_slate_mode; do
            [ -r "$BATT_DIR/$f" ] && echo "$f=$(cat "$BATT_DIR/$f")"
        done
        ;;
    *)
        if [ "${1:-}" = "apply" ]; then
            apply_limit "$CHARGE_LIMIT" "${CHARGE_MIN:-50}" 1
        else
            apply_limit "$1" "${2:-$CHARGE_MIN}" 1
        fi
        ;;
esac
