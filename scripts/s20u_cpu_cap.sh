#!/system/bin/sh
# Quan ly tran xung CPU cho Samsung Galaxy S20 Ultra (Snapdragon 865 / SM8250)
# Ap dung qua msm_performance cpu_max_freq ket hop cpufreq scaling_max_freq

CONF="/data/adb/s20u_cpu_cap.conf"
[ -f "$CONF" ] && . "$CONF"

apply_profile() {
    local prof="$1"
    case "$prof" in
        1.8)
            P4=1766400; P7=1747200 ;;
        1.9)
            P4=1862400; P7=1862400 ;;
        2.0)
            P4=1958400; P7=1977600 ;;
        2.1)
            P4=2054400; P7=2073600 ;;
        2.2)
            P4=2150400; P7=2169600 ;;
        2.25)
            P4=2246400; P7=2265600 ;;
        max|off|reset)
            P4=4294967295; P7=4294967295 ;;
        *)
            echo "Usage: $0 [status|1.8|1.9|2.0|2.1|2.2|2.25|max]" >&2
            return 1 ;;
    esac

    if [ "$P4" = "4294967295" ]; then
        echo "0:4294967295 1:4294967295 2:4294967295 3:4294967295 4:4294967295 5:4294967295 6:4294967295 7:4294967295" > /sys/module/msm_performance/parameters/cpu_max_freq 2>/dev/null || true
        echo 2419200 > /sys/devices/system/cpu/cpufreq/policy4/scaling_max_freq 2>/dev/null || true
        echo 2841600 > /sys/devices/system/cpu/cpufreq/policy7/scaling_max_freq 2>/dev/null || true
    else
        echo "4:$P4 5:$P4 6:$P4 7:$P7" > /sys/module/msm_performance/parameters/cpu_max_freq 2>/dev/null || true
        echo "$P4" > /sys/devices/system/cpu/cpufreq/policy4/scaling_max_freq 2>/dev/null || true
        echo "$P7" > /sys/devices/system/cpu/cpufreq/policy7/scaling_max_freq 2>/dev/null || true
    fi
}

show_status() {
    echo "Configured PROFILE=${PROFILE:-2.0}"
    echo "msm_performance: $(cat /sys/module/msm_performance/parameters/cpu_max_freq 2>/dev/null)"
    for p in 0 4 7; do
        echo "policy$p: cur=$(cat /sys/devices/system/cpu/cpufreq/policy$p/scaling_cur_freq 2>/dev/null) max=$(cat /sys/devices/system/cpu/cpufreq/policy$p/scaling_max_freq 2>/dev/null)"
    done
}

case "${1:-apply}" in
    status)
        show_status ;;
    apply)
        apply_profile "${PROFILE:-2.0}"
        show_status ;;
    *)
        apply_profile "$1" || exit 1
        printf "# S20U CPU max frequency profile: 1.8 | 1.9 | 2.0 | 2.1 | 2.2 | 2.25 | max\nPROFILE=\"%s\"\n" "$1" > "$CONF"
        show_status ;;
esac
