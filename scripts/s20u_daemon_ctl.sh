#!/system/bin/sh
# Control script for s20u-daemon on Android Host root userspace.
# Usage: s20u_daemon_ctl.sh {start|stop|restart|status}

BIN="/data/adb/bin/s20u-daemon"
CFG="/data/adb/s20u-daemon.yaml"
PID_FILE="/dev/.s20u-daemon.pid"
LOCK_FILE="${PID_FILE}.flock"
LOCK_DIR="${PID_FILE}.lock"
RECLAIM_LOCK="${LOCK_DIR}.reclaim"
RECLAIM_OWNED=0
MY_OWNER=""
LOCK_WAIT_SEC=10
OOM_SCORE_ADJ="-900"
STOP_WAIT_SEC=8

is_ctl_pid_alive() {
    pid="$1"
    [ -n "$pid" ] || return 1
    case "$pid" in
        *[!0-9]*) return 1 ;;
    esac
    kill -0 "$pid" 2>/dev/null || return 1
    if [ -r "/proc/${pid}/stat" ]; then
        stat_line=$(cat "/proc/${pid}/stat" 2>/dev/null || true)
        if [ -n "$stat_line" ]; then
            stat_rest=${stat_line##*) }
            proc_state=${stat_rest%% *}
            case "$proc_state" in
                Z|X|x) return 1 ;;
            esac
        fi
    fi
    exe=$(readlink "/proc/${pid}/exe" 2>/dev/null || true)
    if [ -n "$exe" ]; then
        case "$exe" in
            */sh|*/mksh|*/ash|*/bash|*/dash|*/busybox|*/toybox)
                return 0
                ;;
            */sh" (deleted)"|*/mksh" (deleted)"|*/ash" (deleted)"|*/bash" (deleted)"|*/dash" (deleted)"|*/busybox" (deleted)"|*/toybox" (deleted)")
                return 0
                ;;
            *)
                return 1
                ;;
        esac
    fi
    if [ -r "/proc/${pid}/comm" ]; then
        comm=$(cat "/proc/${pid}/comm" 2>/dev/null || true)
        case "$comm" in
            sh|mksh|ash|bash|dash|busybox|toybox|s20u_daemon_ctl*)
                return 0
                ;;
        esac
    fi
    return 1
}

is_dir_older_than() {
    dir="$1"
    min_age="$2"
    [ -d "$dir" ] || return 1
    case "$min_age" in
        ''|*[!0-9]*) return 1 ;;
    esac
    dir_mtime=$(stat -c %Y "$dir" 2>/dev/null) || return 1
    now_ts=$(date +%s 2>/dev/null) || return 1
    case "$dir_mtime" in
        ''|*[!0-9]*) return 1 ;;
    esac
    case "$now_ts" in
        ''|*[!0-9]*) return 1 ;;
    esac
    [ $((now_ts - dir_mtime)) -ge "$min_age" ]
}

release_reclaim_lock() {
    if [ -d "$RECLAIM_LOCK" ]; then
        rpid=$(cat "${RECLAIM_LOCK}/pid" 2>/dev/null || true)
        if [ "$rpid" = "$$" ]; then
            rm -rf "$RECLAIM_LOCK" 2>/dev/null || true
        elif [ "$RECLAIM_OWNED" = "1" ] && [ ! -f "${RECLAIM_LOCK}/pid" ]; then
            rm -f "${RECLAIM_LOCK}/.pid.$$" 2>/dev/null || true
            rmdir "$RECLAIM_LOCK" 2>/dev/null || true
        fi
    fi
    RECLAIM_OWNED=0
}

reclaim_stale_lock() {
    reclaimed=1

    if ! mkdir "$RECLAIM_LOCK" 2>/dev/null; then
        if [ -f "${RECLAIM_LOCK}/pid" ]; then
            rpid=$(cat "${RECLAIM_LOCK}/pid" 2>/dev/null || true)
            if [ -n "$rpid" ] && ! is_ctl_pid_alive "$rpid"; then
                stale_reclaim="${RECLAIM_LOCK}.stale.$$"
                if [ ! -e "$stale_reclaim" ] && mv "$RECLAIM_LOCK" "$stale_reclaim" 2>/dev/null; then
                    moved_pid=$(cat "${stale_reclaim}/pid" 2>/dev/null || true)
                    if [ "$moved_pid" = "$rpid" ]; then
                        echo "WARN: removing stale reclaim lock held by dead pid ${rpid}" >&2
                        rm -rf "$stale_reclaim" 2>/dev/null || true
                    elif [ ! -e "$RECLAIM_LOCK" ]; then
                        mv "$stale_reclaim" "$RECLAIM_LOCK" 2>/dev/null || \
                            echo "WARN: failed to restore reclaim lock ${stale_reclaim} to ${RECLAIM_LOCK}" >&2
                    else
                        echo "WARN: cannot restore reclaim lock ${stale_reclaim}; ${RECLAIM_LOCK} already exists" >&2
                    fi
                fi
            fi
        else
            if is_dir_older_than "$RECLAIM_LOCK" 30; then
                if rmdir "$RECLAIM_LOCK" 2>/dev/null; then
                    echo "WARN: removing orphan reclaim lock" >&2
                fi
            fi
        fi
        return 1
    fi

    RECLAIM_OWNED=1
    trap 'release_reclaim_lock' EXIT
    trap 'release_reclaim_lock; exit 130' INT
    trap 'release_reclaim_lock; exit 143' TERM

    if ! echo "$$" > "${RECLAIM_LOCK}/.pid.$$" 2>/dev/null || \
       ! ln "${RECLAIM_LOCK}/.pid.$$" "${RECLAIM_LOCK}/pid" 2>/dev/null; then
        rm -f "${RECLAIM_LOCK}/.pid.$$" 2>/dev/null || true
        rmdir "$RECLAIM_LOCK" 2>/dev/null || true
        RECLAIM_OWNED=0
        trap - EXIT INT TERM
        echo "WARN: failed to claim reclaim lock ${RECLAIM_LOCK}" >&2
        return 1
    fi
    rm -f "${RECLAIM_LOCK}/.pid.$$" 2>/dev/null || true

    if [ -d "$LOCK_DIR" ]; then
        if [ -f "${LOCK_DIR}/owner" ]; then
            old_owner=$(cat "${LOCK_DIR}/owner" 2>/dev/null || true)
            owner_pid=${old_owner%%:*}
            if [ -n "$owner_pid" ] && ! is_ctl_pid_alive "$owner_pid"; then
                stale_dir="${LOCK_DIR}.stale.$$"
                if [ ! -e "$stale_dir" ] && mv "$LOCK_DIR" "$stale_dir" 2>/dev/null; then
                    moved_owner=$(cat "${stale_dir}/owner" 2>/dev/null || true)
                    moved_pid=${moved_owner%%:*}
                    if [ "$moved_owner" = "$old_owner" ] || { [ -n "$moved_pid" ] && ! is_ctl_pid_alive "$moved_pid"; }; then
                        echo "WARN: removing stale lock held by dead pid ${moved_pid:-$owner_pid}" >&2
                        rm -rf "$stale_dir" 2>/dev/null || true
                        reclaimed=0
                    elif [ -n "$moved_pid" ] && is_ctl_pid_alive "$moved_pid"; then
                        if [ ! -e "$LOCK_DIR" ]; then
                            mv "$stale_dir" "$LOCK_DIR" 2>/dev/null || \
                                echo "WARN: failed to restore live lock ${stale_dir} to ${LOCK_DIR}" >&2
                        else
                            echo "WARN: cannot restore live lock ${stale_dir}; ${LOCK_DIR} already exists" >&2
                        fi
                    else
                        if [ ! -e "$LOCK_DIR" ]; then
                            mv "$stale_dir" "$LOCK_DIR" 2>/dev/null || \
                                echo "WARN: failed to restore unexpected lock ${stale_dir} to ${LOCK_DIR}" >&2
                        else
                            echo "WARN: leaving unexpected lock tombstone ${stale_dir}; ${LOCK_DIR} already exists" >&2
                        fi
                    fi
                fi
            fi
        elif is_dir_older_than "$LOCK_DIR" 5; then
            if rmdir "$LOCK_DIR" 2>/dev/null; then
                echo "WARN: removing orphan empty lock directory" >&2
                reclaimed=0
            elif [ ! -f "${LOCK_DIR}/owner" ] && is_dir_older_than "$LOCK_DIR" 10; then
                stale_dir="${LOCK_DIR}.stale.$$"
                if [ ! -e "$stale_dir" ] && mv "$LOCK_DIR" "$stale_dir" 2>/dev/null; then
                    if [ ! -f "${stale_dir}/owner" ]; then
                        echo "WARN: removing orphan lock without owner file" >&2
                        rm -rf "$stale_dir" 2>/dev/null || true
                        reclaimed=0
                    else
                        moved_owner=$(cat "${stale_dir}/owner" 2>/dev/null || true)
                        moved_pid=${moved_owner%%:*}
                        if [ -n "$moved_pid" ] && ! is_ctl_pid_alive "$moved_pid"; then
                            echo "WARN: removing stale lock held by dead pid ${moved_pid}" >&2
                            rm -rf "$stale_dir" 2>/dev/null || true
                            reclaimed=0
                        elif [ ! -e "$LOCK_DIR" ]; then
                            mv "$stale_dir" "$LOCK_DIR" 2>/dev/null || \
                                echo "WARN: failed to restore live lock ${stale_dir} to ${LOCK_DIR}" >&2
                        else
                            echo "WARN: cannot restore live lock ${stale_dir}; ${LOCK_DIR} already exists" >&2
                        fi
                    fi
                fi
            fi
        fi
    fi

    release_reclaim_lock
    trap - EXIT INT TERM
    return "$reclaimed"
}

release_lock() {
    if [ -n "$MY_OWNER" ] && [ -f "${LOCK_DIR}/owner" ]; then
        cur_owner=$(cat "${LOCK_DIR}/owner" 2>/dev/null || true)
        if [ "$cur_owner" = "$MY_OWNER" ]; then
            rm -rf "$LOCK_DIR" 2>/dev/null || true
        fi
    fi
}

run_with_lock() {
    # Android mksh sets O_CLOEXEC on `exec 9>`, so attach fd 9 directly to the
    # compound command so child `flock` inherits it and releases on exit.
    if command -v flock >/dev/null 2>&1; then
        {
            i=0
            while ! flock -n 9 2>/dev/null; do
                if [ "$i" -ge "$LOCK_WAIT_SEC" ]; then
                    echo "ERROR: timed out waiting for lock ($LOCK_FILE)" >&2
                    return 1
                fi
                sleep 1
                i=$((i + 1))
            done
            "$@"
        } 9>"$LOCK_FILE"
        return $?
    fi

    i=0
    while ! mkdir "$LOCK_DIR" 2>/dev/null; do
        if reclaim_stale_lock; then
            continue
        fi
        if [ "$i" -ge "$LOCK_WAIT_SEC" ]; then
            echo "ERROR: timed out waiting for lock ${LOCK_DIR}" >&2
            return 1
        fi
        sleep 1
        i=$((i + 1))
    done

    MY_OWNER="$$:$(date +%s 2>/dev/null || echo 0):${RANDOM:-0}"
    if ! echo "$MY_OWNER" > "${LOCK_DIR}/.owner.$$" 2>/dev/null || \
       ! ln "${LOCK_DIR}/.owner.$$" "${LOCK_DIR}/owner" 2>/dev/null; then
        rm -f "${LOCK_DIR}/.owner.$$" 2>/dev/null || true
        MY_OWNER=""
        echo "ERROR: failed to claim lock owner in ${LOCK_DIR}" >&2
        return 1
    fi
    rm -f "${LOCK_DIR}/.owner.$$" 2>/dev/null || true
    trap 'release_lock' EXIT
    trap 'release_lock; exit 130' INT
    trap 'release_lock; exit 143' TERM
    "$@"
    rc=$?
    release_lock
    MY_OWNER=""
    trap - EXIT INT TERM
    return "$rc"
}

is_daemon_pid() {
    pid="$1"
    [ -n "$pid" ] || return 1
    case "$pid" in
        *[!0-9]*) return 1 ;;
    esac
    kill -0 "$pid" 2>/dev/null || return 1
    if [ -r "/proc/${pid}/stat" ]; then
        stat_line=$(cat "/proc/${pid}/stat" 2>/dev/null || true)
        if [ -n "$stat_line" ]; then
            stat_rest=${stat_line##*) }
            proc_state=${stat_rest%% *}
            case "$proc_state" in
                Z|X|x) return 1 ;;
            esac
        fi
    fi
    exe=$(readlink "/proc/${pid}/exe" 2>/dev/null || true)
    if [ -n "$exe" ]; then
        case "$exe" in
            "$BIN"|"$BIN (deleted)"|*/s20u-daemon|*/s20u-daemon" (deleted)") return 0 ;;
            *) return 1 ;;
        esac
    fi
    if [ -r "/proc/${pid}/comm" ]; then
        comm=$(cat "/proc/${pid}/comm" 2>/dev/null || true)
        case "$comm" in
            s20u-daemon) return 0 ;;
        esac
    fi
    return 1
}

read_live_pid() {
    [ -f "$PID_FILE" ] || return 1
    pid=$(cat "$PID_FILE" 2>/dev/null)
    if is_daemon_pid "$pid"; then
        echo "$pid"
        return 0
    fi
    return 1
}

set_oom_score() {
    pid="$1"
    if [ -w "/proc/${pid}/oom_score_adj" ]; then
        echo "$OOM_SCORE_ADJ" > "/proc/${pid}/oom_score_adj" 2>/dev/null || \
            echo "WARN: failed to set oom_score_adj for pid ${pid}" >&2
    fi
}

do_start() {
    if pid=$(read_live_pid); then
        echo "s20u-daemon is already running (pid ${pid})"
        return 0
    fi
    rm -f "$PID_FILE"

    if [ ! -x "$BIN" ]; then
        echo "ERROR: binary not executable: ${BIN}" >&2
        return 1
    fi
    if [ ! -f "$CFG" ]; then
        echo "ERROR: config file not found: ${CFG}" >&2
        return 1
    fi

    if ! "$BIN" --validate-config --config "$CFG" >/dev/null; then
        echo "ERROR: config validation failed for ${CFG}" >&2
        return 1
    fi

    umask 077
    if command -v setsid >/dev/null 2>&1; then
        setsid "$BIN" --config "$CFG" </dev/null >/dev/null 2>&1 9>&- &
    else
        nohup "$BIN" --config "$CFG" </dev/null >/dev/null 2>&1 9>&- &
    fi
    pid=$!
    echo "$pid" > "$PID_FILE"

    sleep 1
    if ! is_daemon_pid "$pid"; then
        rm -f "$PID_FILE"
        echo "ERROR: s20u-daemon failed to stay running" >&2
        return 1
    fi

    set_oom_score "$pid"
    echo "s20u-daemon started (pid ${pid})"
    return 0
}

do_stop() {
    if ! pid=$(read_live_pid); then
        rm -f "$PID_FILE"
        echo "s20u-daemon is not running"
        return 0
    fi

    echo "Stopping s20u-daemon (pid ${pid})..."
    kill -TERM "$pid" 2>/dev/null || true

    i=0
    while [ "$i" -lt "$STOP_WAIT_SEC" ]; do
        if ! is_daemon_pid "$pid"; then
            rm -f "$PID_FILE"
            echo "s20u-daemon stopped"
            return 0
        fi
        sleep 1
        i=$((i + 1))
    done

    if is_daemon_pid "$pid"; then
        echo "WARN: sending SIGKILL to s20u-daemon (pid ${pid})" >&2
        kill -KILL "$pid" 2>/dev/null || true
        sleep 1
    fi

    if is_daemon_pid "$pid"; then
        echo "ERROR: failed to stop s20u-daemon (pid ${pid})" >&2
        return 1
    fi
    rm -f "$PID_FILE"
    echo "s20u-daemon stopped"
    return 0
}

do_status() {
    if pid=$(read_live_pid); then
        oom="unknown"
        [ -r "/proc/${pid}/oom_score_adj" ] && oom=$(cat "/proc/${pid}/oom_score_adj" 2>/dev/null)
        echo "s20u-daemon is running (pid ${pid}, oom_score_adj=${oom})"
        return 0
    fi
    echo "s20u-daemon is not running"
    return 1
}

case "$1" in
    start)
        run_with_lock do_start
        ;;
    stop)
        run_with_lock do_stop
        ;;
    restart)
        do_restart() {
            do_stop || return 1
            do_start
        }
        run_with_lock do_restart
        ;;
    status)
        do_status
        ;;
    *)
        echo "Usage: $0 {start|stop|restart|status}" >&2
        exit 2
        ;;
esac
