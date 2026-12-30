#!/system/bin/sh
# Quan ly gioi han sac cho Samsung Galaxy S20 Ultra (SM-G988N / z3q, MAX77705)
# Dung batt_full_capacity (Buck-Only hardware pass-through, giu batt_slate_mode=0 ben bi 24/7 cho USB-C Hub)
# Kem voltage guard (uu tien batt_inbat_voltage_ocv - VBATT that, fallback batt_vfocv)

BATT_DIR="/sys/class/power_supply/battery"
CONF_FILE="/data/adb/s20u_server.conf"
CHARGE_LIMIT=60
CHARGE_MIN=50
# Nguong OCV bao ve chong troi/ket fuel-gauge (mV) cho cell 4.40V S20U
OCV_HIGH_MV=4100
OCV_LOW_MV=3980
VGUARD_STATE="/dev/.s20u_vguard_active"
[ -f "$CONF_FILE" ] && . "$CONF_FILE"

read_ocv_mv() {
    val=""
    if [ -r "$BATT_DIR/batt_inbat_voltage_ocv" ]; then
        val=$(cat "$BATT_DIR/batt_inbat_voltage_ocv" 2>/dev/null || echo "")
    elif [ -r "$BATT_DIR/batt_vfocv" ]; then
        val=$(cat "$BATT_DIR/batt_vfocv" 2>/dev/null || echo "")
    fi
    case "$val" in
        ''|*[!0-9]*) echo 0; return ;;
    esac
    if [ "$val" -gt 100000 ]; then
        val=$((val / 1000))
    fi
    if [ "$val" -ge 2500 ] && [ "$val" -le 4600 ]; then
        echo "$val"
    else
        echo 0
    fi
}

apply_limit() {
    max_lim="${1:-$CHARGE_LIMIT}"
    min_lim="${2:-$CHARGE_MIN}"
    do_settings="${3:-0}"

    if [ "$do_settings" = "1" ]; then
        settings put system adaptive_fast_charging 0 2>/dev/null || true
        settings put system super_fast_charging 0 2>/dev/null || true
        settings put system wireless_fast_charging 0 2>/dev/null || true
    fi

    cap=$(cat "$BATT_DIR/capacity" 2>/dev/null || echo 0)
    case "$cap" in
        ''|*[!0-9]*) cap=0 ;;
    esac
    ocv=$(read_ocv_mv)

    # Hysteresis voltage guard: neu fuel gauge bao % thap gia trong khi cell that >= OCV_HIGH_MV,
    # kep batt_full_capacity duoi % hien tai de buoc IC sac chuyen sang hardware pass-through (Not charging).
    eff_max="$max_lim"
    if [ "$ocv" -ge "$OCV_HIGH_MV" ]; then
        : > "$VGUARD_STATE"
    elif [ "$ocv" -gt 0 ] && [ "$ocv" -le "$OCV_LOW_MV" ]; then
        rm -f "$VGUARD_STATE"
    fi
    if [ -f "$VGUARD_STATE" ] && [ "$cap" -gt 42 ]; then
        vlim=$((cap - 2))
        [ "$vlim" -lt "$eff_max" ] && eff_max="$vlim"
    fi

    if [ -w "$BATT_DIR/batt_full_capacity" ]; then
        cur_full=$(cat "$BATT_DIR/batt_full_capacity" 2>/dev/null || echo "")
        [ "$cur_full" != "$eff_max" ] && echo "$eff_max" > "$BATT_DIR/batt_full_capacity"
    fi

    # Giu batt_slate_mode=0 co dinh de USB-C Hub & Ethernet hoat dong ben bi 24/7:
    # batt_full_capacity da dat Buck-Only pass-through (~0 mA) ma khong ngat CHGIN hay reset PD role.
    if [ -w "$BATT_DIR/batt_slate_mode" ]; then
        cur_slate=$(cat "$BATT_DIR/batt_slate_mode" 2>/dev/null || echo 0)
        [ "$cur_slate" != "0" ] && echo 0 > "$BATT_DIR/batt_slate_mode"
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
        echo "CONF: CHARGE_MIN=${CHARGE_MIN:-50}% CHARGE_LIMIT=${CHARGE_LIMIT}% POWER_MODE=${POWER_MODE:-battery_limit} VGUARD=$([ -f "$VGUARD_STATE" ] && echo active || echo off)"
        for f in capacity status health temp chg_temp voltage_now batt_inbat_voltage_ocv batt_vfocv current_now batt_full_capacity batt_slate_mode; do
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
