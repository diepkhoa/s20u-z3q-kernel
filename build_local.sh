#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

BUILD_MODE="${BUILD_MODE:-docker}" # "docker" (default) or "baseline"
CAMERA_MEM_MB="${CAMERA_MEM_MB:-32}" # Headless DTBO camera_mem_region size in MiB (multiple of 32 in 32..1024; 1024 skips headless variant)
KERNEL_REPO="https://github.com/GoRhanHee/kernel_samsung_sm8250.git"
KERNEL_BRANCH="x1q"
KSU_REPO="https://github.com/KernelSU-Next/KernelSU-Next.git"
KSU_COMMIT="effdc4fc06820afde70dd1b5e94658304efdb2ab"
TOOLCHAIN_REPO="https://github.com/GoRhanHee/aarch64-android-4.9_llvm-10.0.git"
TOOLCHAIN_BRANCH="toolchain"

SRC_DIR="$ROOT_DIR/src"
OUT_DIR="$ROOT_DIR/out"
OUTPUT_DIR="$ROOT_DIR/output"
TOOLCHAIN_DIR="$SRC_DIR/toolchain"

export TERM="${TERM:-xterm}"

python3 - "$CAMERA_MEM_MB" <<'PYEOF'
import sys
mb = int(sys.argv[1])
assert 32 <= mb <= 1024 and mb % 32 == 0, f"CAMERA_MEM_MB phai la boi so 32 trong 32..1024, nhan {mb}"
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

echo "=== 5. Nap defconfig z3q chuan GoRhanHee (BUILD_MODE=$BUILD_MODE) ==="
: > "$SRC_DIR/.scmversion"
make -j"$(nproc)" -C "$SRC_DIR" O="$OUT_DIR" mrproper
make -j"$(nproc)" -C "$SRC_DIR" O="$OUT_DIR" $KERNEL_MAKE_ENV \
    ARCH=arm64 CROSS_COMPILE="$CROSS_COMPILE" REAL_CC="$CLANG" CLANG_TRIPLE="$CLANG_TRIPLE" \
    HOSTCFLAGS=-fcommon HOSTCXXFLAGS=-fcommon \
    vendor/z3q_kor_singlex_defconfig

if [ "$BUILD_MODE" = "docker" ]; then
    echo "=== 6. Gop co Docker/Container vao .config ==="
    "$SRC_DIR/scripts/kconfig/merge_config.sh" -m -O "$OUT_DIR" "$OUT_DIR/.config" "$ROOT_DIR/config/docker.config"
    make -j"$(nproc)" -C "$SRC_DIR" O="$OUT_DIR" $KERNEL_MAKE_ENV \
        ARCH=arm64 CROSS_COMPILE="$CROSS_COMPILE" REAL_CC="$CLANG" CLANG_TRIPLE="$CLANG_TRIPLE" \
        HOSTCFLAGS=-fcommon HOSTCXXFLAGS=-fcommon \
        olddefconfig

    echo "=== 6b. Xac minh cac co Docker bat buoc trong .config ==="
    REQUIRED_Y=(
        CONFIG_NAMESPACES CONFIG_UTS_NS CONFIG_SYSVIPC CONFIG_IPC_NS CONFIG_USER_NS CONFIG_PID_NS CONFIG_NET_NS
        CONFIG_CGROUPS CONFIG_CGROUP_CPUACCT CONFIG_CGROUP_DEVICE CONFIG_CGROUP_FREEZER CONFIG_CGROUP_SCHED
        CONFIG_CPUSETS CONFIG_MEMCG CONFIG_MEMCG_SWAP CONFIG_CGROUP_PIDS CONFIG_BLK_CGROUP CONFIG_BLK_DEV_THROTTLING
        CONFIG_OVERLAY_FS CONFIG_BRIDGE CONFIG_BRIDGE_NETFILTER CONFIG_VETH CONFIG_VXLAN
        CONFIG_IP_NF_IPTABLES CONFIG_IP_NF_FILTER CONFIG_IP_NF_NAT CONFIG_IP_NF_TARGET_MASQUERADE
        CONFIG_NETFILTER_XT_MATCH_ADDRTYPE CONFIG_NETFILTER_XT_MATCH_CONNTRACK
        CONFIG_USB_RTL8152 CONFIG_USB_NET_AX88179_178A CONFIG_POSIX_MQUEUE CONFIG_SECCOMP CONFIG_SECCOMP_FILTER
        CONFIG_KSU CONFIG_KSU_SUSFS
    )
    MISSING=0
    for sym in "${REQUIRED_Y[@]}"; do
        if ! grep -qx "${sym}=y" "$OUT_DIR/.config"; then
            echo "ERROR: Thieu co bat buoc: ${sym}=y"
            MISSING=1
        fi
    done
    if grep -qx "CONFIG_ANDROID_PARANOID_NETWORK=y" "$OUT_DIR/.config"; then
        echo "ERROR: CONFIG_ANDROID_PARANOID_NETWORK van dang bat!"
        MISSING=1
    fi
    if [ "$MISSING" -ne 0 ]; then
        exit 1
    fi
fi

cp "$OUT_DIR/.config" "$OUTPUT_DIR/effective.config"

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
    if [ -d "$SRC_DIR/.git" ]; then
        git -C "$SRC_DIR" checkout -- "${Z3Q_OVERLAY_DTS[@]}" fs/proc/meminfo.c
    fi
}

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

trap restore_patched_src EXIT
restore_patched_src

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
    TAR_NAME="boot_baseline.tar"
    TAR_BOOT_ONLY="boot_only_baseline.tar"
    TAR_DTBO_ONLY="dtbo_only_baseline.tar"
else
    TAR_NAME="boot_docker.tar"
    TAR_BOOT_ONLY="boot_only_docker.tar"
    TAR_DTBO_ONLY="dtbo_only_docker.tar"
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
    tar --format=gnu -cvf "$OUTPUT_DIR/dtbo_only_docker_${HEADLESS_TAG}.tar" -C "$STAGE_DIR" dtbo.img
    tar --format=gnu -cvf "$OUTPUT_DIR/boot_docker_${HEADLESS_TAG}.tar" -C "$STAGE_DIR" boot.img dtbo.img
    rm -rf "$STAGE_DIR"
fi

echo "=== 10. Kiem tra nhanh nhị phan dau ra ==="
ls -lh "$OUTPUT_DIR"
echo "=================================================="
echo " BIEN DICH VA DONG GOI THANH CONG ($BUILD_MODE)!"
echo " File Odin chuan (1024 MiB): $OUTPUT_DIR/$TAR_NAME"
if [ "$BUILD_MODE" = "docker" ] && [ "$CAMERA_MEM_MB" != "1024" ]; then
    echo " File Odin Headless (${CAMERA_MEM_MB} MiB): $OUTPUT_DIR/dtbo_only_docker_headless_${CAMERA_MEM_MB}m.tar"
fi
echo "=================================================="
