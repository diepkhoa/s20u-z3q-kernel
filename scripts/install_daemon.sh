#!/system/bin/sh
# One-line installer/updater for s20u-daemon (arm64 Go daemon) on Samsung Galaxy S20 Ultra (z3q)
# Usage:
#   su -c "curl -fsSL https://raw.githubusercontent.com/diepkhoa/s20u-z3q-kernel/main/scripts/install_daemon.sh | sh"
# Optional env override:
#   DAEMON_TAG=s20u-daemon-v1.0.0 su -c "curl -fsSL ... | sh"

set -eu

REPO="diepkhoa/s20u-z3q-kernel"
DAEMON_TAG="${DAEMON_TAG:-s20u-daemon-v1.0.0}"
RELEASE_BASE="https://github.com/${REPO}/releases/download/${DAEMON_TAG}"
RAW_BASE="https://raw.githubusercontent.com/${REPO}/main/scripts"

ADB_DIR="/data/adb"
BIN_DIR="${ADB_DIR}/bin"
BK_DIR="${ADB_DIR}/backups"
BIN_PATH="${BIN_DIR}/s20u-daemon"
CTL_PATH="${BIN_DIR}/s20u_daemon_ctl.sh"
CFG_PATH="${ADB_DIR}/s20u-daemon.yaml"
SERVER_CONF="${ADB_DIR}/s20u_server.conf"

if [ "$(id -u)" != "0" ]; then
    echo "ERROR: Please run as root (su -c ...)." >&2
    exit 1
fi

if ! command -v curl >/dev/null 2>&1; then
    echo "ERROR: curl is required on Android host." >&2
    exit 1
fi

ARCH="$(uname -m 2>/dev/null || echo unknown)"
case "$ARCH" in
    aarch64|arm64) ;;
    *)
        echo "ERROR: Unsupported architecture '${ARCH}' (expected aarch64/arm64)." >&2
        exit 1
        ;;
esac

mkdir -p "$BIN_DIR" "$BK_DIR"
TMP_DIR="/dev/.s20u_daemon_install.$$"
rm -rf "$TMP_DIR"
mkdir -p "$TMP_DIR"
trap 'rm -rf "$TMP_DIR"' EXIT INT TERM

echo "=== Installing s20u-daemon (${DAEMON_TAG}) ==="
echo "[1/5] Downloading arm64 binary & SHA256SUMS..."
curl -fsSL "${RELEASE_BASE}/s20u-daemon-linux-arm64" -o "${TMP_DIR}/s20u-daemon"
curl -fsSL "${RELEASE_BASE}/SHA256SUMS" -o "${TMP_DIR}/SHA256SUMS"

EXPECTED_SHA="$(awk '$2 == "s20u-daemon-linux-arm64" {print $1; exit}' "${TMP_DIR}/SHA256SUMS")"
if [ -z "$EXPECTED_SHA" ]; then
    echo "ERROR: Missing checksum entry in SHA256SUMS." >&2
    exit 1
fi
ACTUAL_SHA="$(sha256sum "${TMP_DIR}/s20u-daemon" | awk '{print $1}')"
if [ "$ACTUAL_SHA" != "$EXPECTED_SHA" ]; then
    echo "ERROR: SHA-256 mismatch! expected=${EXPECTED_SHA} got=${ACTUAL_SHA}" >&2
    exit 1
fi
echo "  SHA-256 verified: ${ACTUAL_SHA}"

echo "[2/5] Downloading control script & config template..."
curl -fsSL "${RAW_BASE}/s20u_daemon_ctl.sh" -o "${TMP_DIR}/s20u_daemon_ctl.sh"
/system/bin/sh -n "${TMP_DIR}/s20u_daemon_ctl.sh"

TS="$(date +%Y%m%d-%H%M%S)"
prune_bk() {
    pat="$1"
    ls -1t "${BK_DIR}"/$pat 2>/dev/null | tail -n +3 | while IFS= read -r old; do
        [ -n "$old" ] && rm -f "$old"
    done
}

echo "[3/5] Installing binary & control script atomically (retaining max 2 backups)..."
if [ -f "$BIN_PATH" ]; then
    cp -p "$BIN_PATH" "${BK_DIR}/s20u-daemon.${TS}.bak"
    prune_bk "s20u-daemon.*.bak"
fi
if [ -f "$CTL_PATH" ]; then
    cp -p "$CTL_PATH" "${BK_DIR}/s20u_daemon_ctl.sh.${TS}.bak"
    prune_bk "s20u_daemon_ctl.sh.*.bak"
fi

cp "${TMP_DIR}/s20u-daemon" "${BIN_PATH}.new"
chmod 755 "${BIN_PATH}.new"
chown root:root "${BIN_PATH}.new" 2>/dev/null || true
mv -f "${BIN_PATH}.new" "$BIN_PATH"

cp "${TMP_DIR}/s20u_daemon_ctl.sh" "${CTL_PATH}.new"
chmod 755 "${CTL_PATH}.new"
chown root:root "${CTL_PATH}.new" 2>/dev/null || true
mv -f "${CTL_PATH}.new" "$CTL_PATH"

echo "[4/5] Preparing & validating ${CFG_PATH}..."
if [ ! -f "$CFG_PATH" ]; then
    curl -fsSL "${RAW_BASE}/s20u-daemon.example.yaml" -o "${TMP_DIR}/s20u-daemon.yaml"
    cp "${TMP_DIR}/s20u-daemon.yaml" "${CFG_PATH}.new"
    chmod 600 "${CFG_PATH}.new"
    chown root:root "${CFG_PATH}.new" 2>/dev/null || true
    mv -f "${CFG_PATH}.new" "$CFG_PATH"
    echo "  Created default config at ${CFG_PATH} (edit allowed_lxc_ips / udp_forwards as needed)."
else
    echo "  Keeping existing ${CFG_PATH} untouched."
fi
"$BIN_PATH" --validate-config --config "$CFG_PATH"

echo "[5/5] Enabling USE_GO_DAEMON=1, stopping legacy loops, and starting s20u-daemon..."
if [ -f "$SERVER_CONF" ]; then
    if grep -q '^USE_GO_DAEMON=' "$SERVER_CONF"; then
        sed 's/^USE_GO_DAEMON=.*/USE_GO_DAEMON=1/' "$SERVER_CONF" > "${SERVER_CONF}.new"
        chmod 600 "${SERVER_CONF}.new" 2>/dev/null || true
        mv -f "${SERVER_CONF}.new" "$SERVER_CONF"
    else
        printf '\nUSE_GO_DAEMON=1\n' >> "$SERVER_CONF"
    fi
fi

# Stop legacy shell loops to avoid dual-writer conflict with s20u-daemon
if [ -r /dev/.s20u_watchdog.pid ]; then
    kill "$(cat /dev/.s20u_watchdog.pid)" 2>/dev/null || true
fi
for p in $(ps -ef 2>/dev/null | awk '/s20u_net_watchdog\.sh|s20u_charge_limit\.sh loop/{if ($2 != "") print $2}'); do
    kill -9 "$p" 2>/dev/null || true
done
rm -f /dev/.s20u_vguard_active

"$CTL_PATH" restart
"$CTL_PATH" status

echo "=================================================="
echo " s20u-daemon (${DAEMON_TAG}) INSTALLED & RUNNING!"
echo " - Binary:  ${BIN_PATH}"
echo " - Control: ${CTL_PATH} {start|stop|restart|status}"
echo " - Config:  ${CFG_PATH}"
echo " - Log:     /dev/s20u-daemon.log"
echo " Tip: Add your LXC IP to api.allowed_lxc_ips in ${CFG_PATH} to query /api/v1/power/status & /metrics."
echo "=================================================="
