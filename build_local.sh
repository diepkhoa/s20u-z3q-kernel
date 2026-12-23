#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

BUILD_MODE="${BUILD_MODE:-docker}" # "docker" (default) or "baseline"
CAMERA_MEM_MB="${CAMERA_MEM_MB:-32}" # Headless DTBO camera_mem_region size in MiB (multiple of 32 in 32..1024; 1024 skips headless variant)
if [ "$BUILD_MODE" = "docker" ]; then
    EXTRA_CMDLINE="${EXTRA_CMDLINE-cgroup_no_v1=memory}"
else
    EXTRA_CMDLINE="${EXTRA_CMDLINE-}"
fi
DISABLE_RT_GROUP_SCHED="${DISABLE_RT_GROUP_SCHED:-0}" # "1" disables CONFIG_RT_GROUP_SCHED in docker mode (for cgroup_no_v1=...,cpu)
ARTIFACT_SUFFIX="${ARTIFACT_SUFFIX:-}" # e.g. "_v2max" to avoid colliding with safe fallback tar names

KERNEL_REPO="https://github.com/GoRhanHee/kernel_samsung_sm8250.git"
KERNEL_BRANCH="x1q"
KSU_REPO="https://github.com/KernelSU-Next/KernelSU-Next.git"
KSU_COMMIT="effdc4fc06820afde70dd1b5e94658304efdb2ab"
TOOLCHAIN_REPO="https://github.com/GoRhanHee/aarch64-android-4.9_llvm-10.0.git"
TOOLCHAIN_BRANCH="toolchain"
WIREGUARD_COMPAT_REPO="https://github.com/WireGuard/wireguard-linux-compat.git"
WIREGUARD_COMPAT_TAG="v1.0.20220627"

SRC_DIR="$ROOT_DIR/src"
OUT_DIR="$ROOT_DIR/out"
OUTPUT_DIR="$ROOT_DIR/output"
TOOLCHAIN_DIR="$SRC_DIR/toolchain"
WG_DIR="$ROOT_DIR/wireguard-linux-compat"
CMDLINE_FILE="$SRC_DIR/AIK_z3q/split_img/boot.img-cmdline"
CMDLINE_BACKUP="$OUT_DIR/boot.img-cmdline.bak"

export TERM="${TERM:-xterm}"

python3 - "$CAMERA_MEM_MB" "$DISABLE_RT_GROUP_SCHED" "$ARTIFACT_SUFFIX" <<'PYEOF'
import re, sys
mb = int(sys.argv[1])
disable_rt = sys.argv[2]
suffix = sys.argv[3]
assert 32 <= mb <= 1024 and mb % 32 == 0, f"CAMERA_MEM_MB phai la boi so 32 trong 32..1024, nhan {mb}"
assert disable_rt in ("0", "1"), f"DISABLE_RT_GROUP_SCHED phai la 0 hoac 1, nhan {disable_rt!r}"
assert re.fullmatch(r"[A-Za-z0-9._-]*", suffix), f"ARTIFACT_SUFFIX khong hop le: {suffix!r}"
PYEOF

echo "=== 1. Kiem tra thu vien he thong ==="
if [ -w /lib/x86_64-linux-gnu ]; then
    ln -sf /lib/x86_64-linux-gnu/libtinfo.so.6 /lib/x86_64-linux-gnu/libtinfo.so.5 2>/dev/null || true
    ln -sf /lib/x86_64-linux-gnu/libncurses.so.6 /lib/x86_64-linux-gnu/libncurses.so.5 2>/dev/null || true
fi

echo "=== 2. Chuan bi ma nguon Kernel GoRhanHee ($KERNEL_BRANCH) ==="
if [ ! -d "$SRC_DIR/.git" ]; then
    rm -rf "$SRC_DIR"
    git clone --depth=1 -b "$KERNEL_BRANCH" "$KERNEL_REPO" "$SRC_DIR"
fi

echo "=== 3. Chuan bi KernelSU-Next khop commit ($KSU_COMMIT) ==="
if [ ! -d "$SRC_DIR/KernelSU-Next/.git" ]; then
    rm -rf "$SRC_DIR/KernelSU-Next"
    git clone --filter=blob:none "$KSU_REPO" "$SRC_DIR/KernelSU-Next"
fi
git -C "$SRC_DIR/KernelSU-Next" fetch --depth=1 origin "$KSU_COMMIT" 2>/dev/null || true
git -C "$SRC_DIR/KernelSU-Next" checkout --force "$KSU_COMMIT"

echo "=== 4. Chuan bi Toolchain chinh chu GoRhanHee (LLVM 10.0 + GCC 4.9) ==="
if [ ! -d "$TOOLCHAIN_DIR/gcc" ] || [ ! -d "$TOOLCHAIN_DIR/llvm-arm-toolchain-ship" ]; then
    rm -rf "$TOOLCHAIN_DIR"
    git clone --depth=1 -b "$TOOLCHAIN_BRANCH" "$TOOLCHAIN_REPO" "$TOOLCHAIN_DIR"
fi

Z3Q_OVERLAY_DTS=(
    arch/arm64/boot/dts/samsung/z3q/kona-sec-z3q-kor-overlay-r13.dts
    arch/arm64/boot/dts/samsung/z3q/kona-sec-z3q-kor-overlay-r14.dts
    arch/arm64/boot/dts/samsung/z3q/kona-sec-z3q-kor-overlay-r15.dts
    arch/arm64/boot/dts/samsung/z3q/kona-sec-z3q-kor-overlay-r16.dts
)

restore_z3q_overlay_dts() {
    if [ -d "$SRC_DIR/.git" ]; then
        git -C "$SRC_DIR" checkout -- "${Z3Q_OVERLAY_DTS[@]}"
    fi
}

restore_patched_src() {
    if [ -f "$CMDLINE_BACKUP" ]; then
        if [ -d "$(dirname "$CMDLINE_FILE")" ]; then
            cp "$CMDLINE_BACKUP" "$CMDLINE_FILE"
        fi
        rm -f "$CMDLINE_BACKUP"
    fi
    if [ -d "$SRC_DIR/.git" ]; then
        git -C "$SRC_DIR" checkout -- "${Z3Q_OVERLAY_DTS[@]}" fs/proc/meminfo.c net/Kconfig net/Makefile AIK_z3q/split_img/boot.img-cmdline 2>/dev/null || true
        rm -rf "$SRC_DIR/net/wireguard"
        rm -f "$SRC_DIR/net/Kconfig.orig" "$SRC_DIR/net/Kconfig.rej" "$SRC_DIR/net/Makefile.orig" "$SRC_DIR/net/Makefile.rej"
    fi
}

trap restore_patched_src EXIT
restore_patched_src

cd "$SRC_DIR"
chmod +x tools/dtc mkdtboimg.py AIK_z3q/repackimg.sh AIK_z3q/unpackimg.sh AIK_z3q/cleanup.sh
chmod +x AIK_z3q/bin/linux/x86_64/* 2>/dev/null || true

export ARCH=arm64
export SUBARCH=arm64
CROSS_COMPILE="$TOOLCHAIN_DIR/gcc/linux-x86/aarch64/aarch64-linux-android-4.9/bin/aarch64-linux-android-"
CLANG="$TOOLCHAIN_DIR/llvm-arm-toolchain-ship/10.0/bin/clang"
CLANG_TRIPLE="aarch64-linux-gnu-"
KERNEL_MAKE_ENV="DTC_EXT=$SRC_DIR/tools/dtc CONFIG_BUILD_ARM64_DT_OVERLAY=y"

rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR" "$OUTPUT_DIR"
rm -rf "$OUTPUT_DIR"/*

if [ "$BUILD_MODE" = "docker" ]; then
    echo "=== 4b. Tich hop wireguard-linux-compat ($WIREGUARD_COMPAT_TAG) ==="
    if [ ! -d "$WG_DIR/.git" ]; then
        rm -rf "$WG_DIR"
        git clone --depth 1 --branch "$WIREGUARD_COMPAT_TAG" "$WIREGUARD_COMPAT_REPO" "$WG_DIR"
    else
        git -C "$WG_DIR" fetch --depth 1 origin "refs/tags/$WIREGUARD_COMPAT_TAG:refs/tags/$WIREGUARD_COMPAT_TAG" 2>/dev/null || true
        git -C "$WG_DIR" checkout --force "$WIREGUARD_COMPAT_TAG"
    fi
    if [ ! -d "$SRC_DIR/net/wireguard" ]; then
        "$WG_DIR/kernel-tree-scripts/create-patch.sh" | patch -d "$SRC_DIR" -p1 -N
    fi
fi

echo "=== 5. Nap defconfig z3q chuan GoRhanHee (BUILD_MODE=$BUILD_MODE, SUFFIX=$ARTIFACT_SUFFIX) ==="
: > "$SRC_DIR/.scmversion"
make -j"$(nproc)" -C "$SRC_DIR" O="$OUT_DIR" mrproper
make -j"$(nproc)" -C "$SRC_DIR" O="$OUT_DIR" $KERNEL_MAKE_ENV \
    ARCH=arm64 CROSS_COMPILE="$CROSS_COMPILE" REAL_CC="$CLANG" CLANG_TRIPLE="$CLANG_TRIPLE" \
    HOSTCFLAGS=-fcommon HOSTCXXFLAGS=-fcommon \
    vendor/z3q_kor_singlex_defconfig

if [ "$BUILD_MODE" = "docker" ]; then
    echo "=== 6. Gop co Docker/Container vao .config ==="
    "$SRC_DIR/scripts/kconfig/merge_config.sh" -m -O "$OUT_DIR" "$OUT_DIR/.config" "$ROOT_DIR/config/docker.config"
    if [ "$DISABLE_RT_GROUP_SCHED" = "1" ]; then
        echo "=== 6a. Tat CONFIG_RT_GROUP_SCHED (DISABLE_RT_GROUP_SCHED=1) ==="
        "$SRC_DIR/scripts/config" --file "$OUT_DIR/.config" --disable RT_GROUP_SCHED
    fi
    make -j"$(nproc)" -C "$SRC_DIR" O="$OUT_DIR" $KERNEL_MAKE_ENV \
        ARCH=arm64 CROSS_COMPILE="$CROSS_COMPILE" REAL_CC="$CLANG" CLANG_TRIPLE="$CLANG_TRIPLE" \
        HOSTCFLAGS=-fcommon HOSTCXXFLAGS=-fcommon \
        olddefconfig

    echo "=== 6b. Xac minh cac co Docker bat buoc trong .config ==="
    REQUIRED_Y=(
        CONFIG_NAMESPACES CONFIG_UTS_NS CONFIG_SYSVIPC CONFIG_IPC_NS CONFIG_USER_NS CONFIG_PID_NS CONFIG_NET_NS
        CONFIG_CGROUPS CONFIG_CGROUP_CPUACCT CONFIG_CGROUP_DEVICE CONFIG_CGROUP_FREEZER CONFIG_CGROUP_SCHED
        CONFIG_CGROUP_BPF CONFIG_CPUSETS CONFIG_MEMCG CONFIG_MEMCG_SWAP CONFIG_CGROUP_PIDS
        CONFIG_BLK_CGROUP CONFIG_BLK_DEV_THROTTLING CONFIG_BLK_CGROUP_IOLATENCY
        CONFIG_OVERLAY_FS CONFIG_BRIDGE CONFIG_BRIDGE_NETFILTER CONFIG_VETH CONFIG_VXLAN
        CONFIG_IP_NF_IPTABLES CONFIG_IP_NF_FILTER CONFIG_IP_NF_NAT CONFIG_IP_NF_TARGET_MASQUERADE
        CONFIG_IP6_NF_NAT CONFIG_IP6_NF_TARGET_MASQUERADE
        CONFIG_NETFILTER_XT_MATCH_ADDRTYPE CONFIG_NETFILTER_XT_MATCH_CONNTRACK
        CONFIG_USB_RTL8152 CONFIG_USB_NET_AX88179_178A CONFIG_POSIX_MQUEUE CONFIG_SECCOMP CONFIG_SECCOMP_FILTER
        CONFIG_WIREGUARD CONFIG_NET_UDP_TUNNEL CONFIG_DST_CACHE
        CONFIG_KSU CONFIG_KSU_SUSFS
    )
    MISSING=0
    for sym in "${REQUIRED_Y[@]}"; do
        if ! grep -qx "${sym}=y" "$OUT_DIR/.config"; then
            echo "ERROR: Thieu co bat buoc: ${sym}=y"
            MISSING=1
        fi
    done
    if [ "$DISABLE_RT_GROUP_SCHED" = "1" ]; then
        if ! grep -qx "# CONFIG_RT_GROUP_SCHED is not set" "$OUT_DIR/.config"; then
            echo "ERROR: CONFIG_RT_GROUP_SCHED van chua duoc tat!"
            MISSING=1
        fi
    else
        if ! grep -qx "CONFIG_RT_GROUP_SCHED=y" "$OUT_DIR/.config"; then
            echo "ERROR: Thieu co bat buoc: CONFIG_RT_GROUP_SCHED=y"
            MISSING=1
        fi
    fi
    if grep -qx "CONFIG_ANDROID_PARANOID_NETWORK=y" "$OUT_DIR/.config"; then
        echo "ERROR: CONFIG_ANDROID_PARANOID_NETWORK van dang bat!"
        MISSING=1
    fi
    if [ "$MISSING" -ne 0 ]; then
        exit 1
    fi
fi

cp "$OUT_DIR/.config" "$OUTPUT_DIR/effective.config"

pack_dtbo_img() {
    local dest_img="$1"
    (
        cd "$SRC_DIR"
        python3 mkdtboimg.py create "$dest_img" \
            --page_size=4096 \
            --version=0 \
            --id=0x0 --rev=0x0 --custom0=0x0 --custom1=0x0 --custom2=0x0 --custom3=0x0 \
            "${OUT_DIR}/arch/arm64/boot/dts/samsung/common/kona-sec-system-update-overlay.dtbo" --custom0=0x00 --custom1=0x00 --id=0x0 --rev=0x0 \
            "${OUT_DIR}/arch/arm64/boot/dts/samsung/z3q/kona-sec-z3q-kor-overlay-r14.dtbo" --custom0=0x00 --custom1=0x00 --id=0x0 --rev=0x0 \
            "${OUT_DIR}/arch/arm64/boot/dts/samsung/z3q/kona-sec-z3q-kor-overlay-r13.dtbo" --custom0=0x00 --custom1=0x00 --id=0x0 --rev=0x0 \
            "${OUT_DIR}/arch/arm64/boot/dts/samsung/z3q/kona-sec-z3q-kor-overlay-r16.dtbo" --custom0=0x00 --custom1=0x00 --id=0x0 --rev=0x0 \
            "${OUT_DIR}/arch/arm64/boot/dts/samsung/z3q/kona-sec-z3q-kor-overlay-r15.dtbo" --custom0=0x00 --custom1=0x00 --id=0x0 --rev=0x0
    )
}

if [ "$BUILD_MODE" = "docker" ]; then
    echo "=== 6c. Va fs/proc/meminfo.c: cong hugepage_pool_pages vao MemAvailable ==="
    python3 - "$SRC_DIR/fs/proc/meminfo.c" <<'PYEOF'
import sys

p = sys.argv[1]
with open(p, "r", encoding="utf-8") as f:
    txt = f.read()
old = '\tshow_val_kb(m, "MemAvailable:   ", available + rbinfree);'
new = '\tshow_val_kb(m, "MemAvailable:   ", available + rbinfree + hugepage_pool_pages);'
count = txt.count(old)
assert count == 1, f"Khong tim thay dong MemAvailable chuan trong {p} (matches={count})"
with open(p, "w", encoding="utf-8") as f:
    f.write(txt.replace(old, new, 1))
print("Patched fs/proc/meminfo.c: MemAvailable += hugepage_pool_pages")
PYEOF
fi

echo "=== 7. Bien dich Kernel + DTB + DTBO chuan (1024 MiB camera) ==="
make -j"$(nproc)" -C "$SRC_DIR" O="$OUT_DIR" $KERNEL_MAKE_ENV \
    ARCH=arm64 CROSS_COMPILE="$CROSS_COMPILE" REAL_CC="$CLANG" CLANG_TRIPLE="$CLANG_TRIPLE" \
    HOSTCFLAGS=-fcommon HOSTCXXFLAGS=-fcommon

IMAGE_DTB="$OUT_DIR/arch/arm64/boot/Image-dtb"
if [ ! -f "$IMAGE_DTB" ]; then
    echo "ERROR: Khong tim thay $IMAGE_DTB"
    exit 1
fi
cp "$IMAGE_DTB" "$OUTPUT_DIR/Image-dtb"

echo "=== 8. Dong goi boot.img bang AIK_z3q (giu nguyen ramdisk goc) ==="
if [ "$BUILD_MODE" = "docker" ] && [ -n "$EXTRA_CMDLINE" ]; then
    cp "$CMDLINE_FILE" "$CMDLINE_BACKUP"
    python3 - "$CMDLINE_FILE" "$EXTRA_CMDLINE" <<'PYEOF'
import sys

path, extra = sys.argv[1], sys.argv[2]
with open(path, "r", encoding="utf-8") as f:
    cur = f.read().replace("\r", "").replace("\n", " ").strip()
tokens = cur.split() if cur else []
for tok in extra.split():
    if tok not in tokens:
        tokens.append(tok)
final = " ".join(tokens)
assert len(final.encode("utf-8")) < 512, f"cmdline vuot qua 512 byte: {len(final.encode('utf-8'))}"
with open(path, "w", encoding="utf-8", newline="\n") as f:
    f.write(final + "\n")
print(f"Final boot.img-cmdline ({len(final.encode('utf-8'))}B): {final}")
PYEOF
else
    echo "Final boot.img-cmdline: $(tr -d '\r\n' < "$CMDLINE_FILE")"
fi

cp "$IMAGE_DTB" "$SRC_DIR/AIK_z3q/split_img/boot.img-kernel"
cd "$SRC_DIR/AIK_z3q"
./repackimg.sh --original
if [ ! -f "$SRC_DIR/AIK_z3q/image-new.img" ]; then
    echo "ERROR: AIK_z3q repackimg.sh khong tao duoc image-new.img"
    exit 1
fi

echo "=== 9. Dong goi dtbo.img chuan (1024 MiB) va goi Odin cho G988N (z3q) ==="
pack_dtbo_img "$OUTPUT_DIR/dtbo.img"

cp "$SRC_DIR/AIK_z3q/image-new.img" "$OUTPUT_DIR/boot.img"

cd "$OUTPUT_DIR"
if [ "$BUILD_MODE" = "baseline" ]; then
    TAR_NAME="boot_baseline${ARTIFACT_SUFFIX}.tar"
    TAR_BOOT_ONLY="boot_only_baseline${ARTIFACT_SUFFIX}.tar"
    TAR_DTBO_ONLY="dtbo_only_baseline${ARTIFACT_SUFFIX}.tar"
else
    TAR_NAME="boot_docker${ARTIFACT_SUFFIX}.tar"
    TAR_BOOT_ONLY="boot_only_docker${ARTIFACT_SUFFIX}.tar"
    TAR_DTBO_ONLY="dtbo_only_docker${ARTIFACT_SUFFIX}.tar"
fi

tar --format=gnu -cvf "$TAR_NAME" boot.img dtbo.img
tar --format=gnu -cvf "$TAR_BOOT_ONLY" boot.img
tar --format=gnu -cvf "$TAR_DTBO_ONLY" dtbo.img

if [ "$BUILD_MODE" = "docker" ] && [ "$CAMERA_MEM_MB" != "1024" ]; then
    echo "=== 9b. Build rieng DTBO Headless (camera_mem_region=${CAMERA_MEM_MB} MiB) ==="
    python3 - "$SRC_DIR" "$CAMERA_MEM_MB" <<'PYEOF'
import os, re, sys

src_dir, mb = sys.argv[1], int(sys.argv[2])
assert 32 <= mb <= 1024 and mb % 32 == 0, f"CAMERA_MEM_MB phai la boi so 32 trong 32..1024, nhan {mb}"
hex_sz = f"0x{mb * 1024 * 1024:08x}"
pat = re.compile(
    r"(camera_mem_region\s*\{[^}]*?size\s*=\s*<0x0\s+)0x40000000(>;[^}]*?rbin_size\s*=\s*<)0x32000000(>;)",
    re.S,
)
for rev in ("r13", "r14", "r15", "r16"):
    p = os.path.join(src_dir, f"arch/arm64/boot/dts/samsung/z3q/kona-sec-z3q-kor-overlay-{rev}.dts")
    with open(p, "r", encoding="utf-8") as f:
        txt = f.read()
    new_txt, n = pat.subn(rf"\g<1>{hex_sz}\g<2>{hex_sz}\g<3>", txt)
    assert n == 1, f"Khong tim thay block camera_mem_region chuan trong {p} (matches={n})"
    with open(p, "w", encoding="utf-8") as f:
        f.write(new_txt)
    print(f"Patched {os.path.basename(p)}: camera_mem_region size/rbin_size = {hex_sz} ({mb} MiB)")
PYEOF

    rm -f "${OUT_DIR}/arch/arm64/boot/dts/samsung/z3q"/kona-sec-z3q-kor-overlay-r{13,14,15,16}.dtbo
    make -j"$(nproc)" -C "$SRC_DIR" O="$OUT_DIR" $KERNEL_MAKE_ENV \
        ARCH=arm64 CROSS_COMPILE="$CROSS_COMPILE" REAL_CC="$CLANG" CLANG_TRIPLE="$CLANG_TRIPLE" \
        HOSTCFLAGS=-fcommon HOSTCXXFLAGS=-fcommon \
        dtbs

    HEADLESS_TAG="headless_${CAMERA_MEM_MB}m"
    HEADLESS_DTBO_IMG="$OUTPUT_DIR/dtbo_${HEADLESS_TAG}.img"
    pack_dtbo_img "$HEADLESS_DTBO_IMG"
    restore_z3q_overlay_dts

    STAGE_DIR="$OUT_DIR/odin_${HEADLESS_TAG}_stage"
    rm -rf "$STAGE_DIR"
    mkdir -p "$STAGE_DIR"
    cp "$OUTPUT_DIR/boot.img" "$STAGE_DIR/boot.img"
    cp "$HEADLESS_DTBO_IMG" "$STAGE_DIR/dtbo.img"
    tar --format=gnu -cvf "$OUTPUT_DIR/dtbo_only_docker_${HEADLESS_TAG}${ARTIFACT_SUFFIX}.tar" -C "$STAGE_DIR" dtbo.img
    tar --format=gnu -cvf "$OUTPUT_DIR/boot_docker_${HEADLESS_TAG}${ARTIFACT_SUFFIX}.tar" -C "$STAGE_DIR" boot.img dtbo.img
    rm -rf "$STAGE_DIR"
fi

echo "=== 10. Kiem tra nhanh nhi phan dau ra ==="
ls -lh "$OUTPUT_DIR"
echo "=================================================="
echo " BIEN DICH VA DONG GOI THANH CONG ($BUILD_MODE${ARTIFACT_SUFFIX})!"
echo " File Odin chuan (1024 MiB): $OUTPUT_DIR/$TAR_NAME"
echo " File Odin boot_only:        $OUTPUT_DIR/$TAR_BOOT_ONLY"
if [ "$BUILD_MODE" = "docker" ] && [ "$CAMERA_MEM_MB" != "1024" ]; then
    echo " File Odin Headless (${CAMERA_MEM_MB} MiB): $OUTPUT_DIR/dtbo_only_docker_headless_${CAMERA_MEM_MB}m${ARTIFACT_SUFFIX}.tar"
fi
echo "=================================================="
