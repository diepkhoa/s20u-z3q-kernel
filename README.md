# Samsung Galaxy S20 Ultra (`SM-G988N` / `z3q`) — Headless Homelab, Docker & Local AI Kernel

Biến Samsung Galaxy S20 Ultra 5G (`SM-G988N` / `z3q`, Snapdragon 865, 12 GiB RAM, Android 13 / One UI 5.1 — đặc biệt là máy hỏng màn hình hoặc chỉ còn mainboard) thành **node Linux/Docker & Local AI chạy 24/7**, dùng Android headless kết hợp **[Droidspaces `v7.6.0`](https://github.com/ravindu644/Droidspaces-OSS)** chạy Debian 13 LXC, Docker (`overlay2`) và Kernel WireGuard (NetBird) trên nhân **`4.19.113-diepkhoa`**.

---

## Đọc trước khi làm theo

Dự án này **không nhằm** khoe benchmark hay thay thế máy chủ enterprise. Nó tồn tại để trả lời một câu hỏi thực tế: *liệu có thể tận dụng một chiếc S20 Ultra hỏng màn/mainboard rời làm node Homelab/Docker/AI nhỏ gọn, ăn ít điện, mà vẫn dùng chuẩn **cgroup v2** hiện đại trên kernel Samsung `4.19` hay không?*

Trước khi unlock bootloader và flash máy, hãy cân nhắc thẳng thắn cả ưu lẫn nhược điểm đã kiểm chứng trên `SM-G988N`:

### Điểm mạnh thực tế
- **Full cgroup v2 thực dụng trên kernel `4.19` (`docker-v2max`):** Đạt đủ **`cpu`, `io`, `memory`, `pids`** + eBPF `devices` bên trong Debian 13 LXC và Docker, **không bị khóa ở cgroup v1** (sẵn sàng cho Debian 14 / `systemd 258+`).
- **RAM trống rộng & siêu tiết kiệm điện:** Sau khi dùng DTBO headless `32 MiB` (thu hồi `+992 MiB` từ `camera_mem_region`), máy nhận `11.32 GiB` RAM khả dụng; ở trạng thái sạch chưa cài dịch vụ phụ chỉ chiếm **`~1.5–1.6 GiB`**, còn trống **`~9.7–9.8 GiB`**. Tiêu thụ điện toàn máy khi idle chỉ khoảng **`~1–2W`** (dòng qua pin gần như **`~0W`** khi giữ sạc ở mức `60%`), còn full-load 8 nhân không màn hình chỉ khoảng **`~7–8W`**.
- **Sức mạnh CPU tiệm cận Mini PC x86 giá rẻ:** Snapdragon 865 (8 nhân 7nm: 1×A77 `2.84 GHz` + 3×A77 `2.42 GHz` + 4×A55 `1.8 GHz`) khi tản nhiệt tốt cho hiệu năng tính toán tương đương khoảng **Intel Celeron N5105 / J4125 đến tiệm cận Intel N95 / N100** (đơn nhân gần N100 / Core i3-U đời 7–8), nhưng ăn điện thấp hơn hẳn Mini PC x86 (thường `6–10W` idle, `15–25W` full-load).
- **Kernel WireGuard native (`CONFIG_WIREGUARD=y`):** Tích hợp `wireguard-linux-compat v1.0.20220627`, các công cụ VPN/mesh dựa trên WireGuard nhận trực tiếp interface kernel-space (`type wireguard`) thay vì fallback sang userspace `tun`.
- **USB-C to Ethernet (RJ45) & root sạch:** Bật sẵn driver `RTL8152`, `AX88179_178A`, `CDC_ETHER`; tích hợp `KernelSU-Next` + `SuSFS` tự động từ CI (flash Odin là dùng, không cần patch Magisk thủ công).
- **Hiệu suất gần bare-metal:** Namespace overhead gần như bằng 0, giữ nguyên firmware Wi-Fi/USB/pin/thermal Samsung. Micro I/O `conv=fsync`: ghi qua `rootfs.img` loop đạt `~147 MB/s`, ghi trực tiếp lên `/data` (`f2fs`) đạt `~246–272 MB/s`.

### Nhược điểm & Giới hạn thật
- **Gắn chặt với BSP cũ (`4.19.113`, pre-GKI):** Không thể lên GKI 5.x/6.x mà không mất driver GPU/modem/USB/Wi-Fi của Samsung.
- **Giới hạn cố hữu của Linux `4.19` trên cgroup v2:** Không có `cpuset` v2 (Linux 5.0+), không có `freezer` v2 (`docker pause` không hoạt động trên v2, Linux 5.2+), thiếu New mount API (5.2+) và `idmapped mounts` (5.12+).
- **Chỉ dành cho `SM-G988N` (`z3q` Hàn Quốc, Snapdragon 865):** Không flash cho bản Exynos (`z3s`) hay biến thể khác nếu không tự chỉnh defconfig/DTS.
- **Mất Knox, mất camera ở bản headless & cần chăm sóc phần cứng:** Unlock bootloader làm mất Knox vĩnh viễn. Bản DTBO headless `32 MiB` tắt camera (có sẵn `dtbo_only_docker.tar` để rollback). Chạy 24/7 bắt buộc tự xử lý tản nhiệt và giới hạn sạc `50–60%`.
- **Yêu cầu Droidspaces `>= v7.6.0`:** Bản `<= v7.3.0` lỗi `I/O error` khi delegate cgroup v2 do `[ds-monitor]` nằm chung cgroup với container.
- **Không thay thế server production:** Phù hợp cho homelab, monitor phụ, bot, Local AI nhẹ; không nên ghi dữ liệu cường độ cao liên tục lên flash UFS mà không có backup.

### So sánh khách quan với Raspberry Pi 5 (8GB / 16GB)

| Tiêu chí | S20 Ultra (`z3q`, máy cũ/hỏng màn) | Raspberry Pi 5 (8GB / 16GB) |
| :--- | :--- | :--- |
| **SoC & tiến trình** | Snapdragon 865 (1×A77 2.84GHz + 3×A77 2.42GHz + 4×A55 1.8GHz), 7nm | BCM2712 (4×A76 2.4GHz), 16nm |
| **RAM & lưu trữ có sẵn** | `12 GiB` LPDDR5 + `256 GiB` UFS 3.0 tích hợp (nhanh hơn nhiều so với microSD) | LPDDR4X, mặc định chạy microSD (cần thêm NVMe HAT nếu muốn nhanh) |
| **Chi phí & mini-UPS** | Rẻ nếu tận dụng máy vỡ màn; pin sẵn làm mini-UPS khi giới hạn sạc `50–60%` | Phải mua thêm nguồn chuẩn, vỏ tản nhiệt, NVMe HAT, UPS nếu cần |
| **Hiệu năng & điện năng** | Đa nhân nhỉnh hơn Pi 5 (tương đương **Celeron N5105 → gần Intel N95/N100**), ăn **`~1–2W` idle / `~7–8W` full-load** | 4 nhân A76 ổn định dễ đoán, ăn khoảng `~2.5–3W` idle / `~10–12W` full-load |
| **Hệ điều hành & Kernel** | Android BSP `4.19.113` + LXC (thiếu `cpuset`/`freezer` v2) | **Thắng tuyệt đối:** Linux `6.x` mainline bare-metal, full cgroup v2 |
| **I/O & mở rộng phần cứng** | Cần hub USB-C cho RJ45, không có PCIe/GPIO | **Thắng tuyệt đối:** Gigabit RJ45, PCIe NVMe, GPIO có sẵn |
| **Độ ổn định plug-and-play** | Cần tinh chỉnh ban đầu (tản nhiệt, giới hạn sạc, tắt UI, watchdog) | **Thắng tuyệt đối:** cắm điện là chạy, hỗ trợ cộng đồng lớn |

**Độ ổn định 24/7 thực tế:** Khi đã lắp tản nhiệt nhôm, giới hạn sạc `50–60%`, tắt UI Android (`zygote` stopped), bật `unattended-upgrades`, đưa toàn bộ log lên RAM (`journald` volatile + `/var/log` `tmpfs` + Docker `journald` driver) và dùng network watchdog / USB-LAN, S20 Ultra chạy homelab 24/7 ổn định và mát mẻ.

---

<p align="center">
  <img src="assets/s20u-kernel-info.jpg" width="260" alt="Samsung Galaxy S20 Ultra SM-G988N Kernel 4.19.113-diepkhoa" />
  <img src="assets/s20u-kernelsu-next.jpg" width="260" alt="KernelSU Next + SuSFS on S20 Ultra (4.19.113-diepkhoa)" />
  <img src="assets/s20u-droidspaces.jpg" width="260" alt="Droidspaces v7.6.0 running 2 containers on S20 Ultra" />
</p>

---

## Kết quả thực đo (`docker-v2max` trên `SM-G988N`)

- **Kernel:** `4.19.113-diepkhoa #1 SMP PREEMPT Wed Dec 23 07:30:30 UTC 2026`
- **Droidspaces:** `v7.6.0` (đã tách `[ds-monitor]` sang cgroup `droidspaces.monitor` riêng)

### 1. `docker info` bên trong Debian 13 LXC
```text
Server Version: 26.1.5+dfsg1
Storage Driver: overlay2
Cgroup Driver: systemd
Cgroup Version: 2
Kernel Version: 4.19.113-diepkhoa
CPUs: 8
Total Memory: 11.32GiB

WARNING: No cpuset support
WARNING: bridge-nf-call-iptables is disabled
WARNING: bridge-nf-call-ip6tables is disabled
```
*(Ghi chú: Snapdragon 865 có 8 nhân vật lý `0-7`, nhưng `docker info` có thể hiển thị `6` dưới cơ chế affinity/tiết kiệm điện mặc định của Samsung; `No cpuset support` là giới hạn của Linux `4.19` trên cgroup v2, còn `bridge-nf-call-iptables/ip6tables` là false-positive vô hại bên trong LXC `--net=nat` vì cả hai đều đã `= 1` trên Android host.)*

### 2. Cgroup v2 delegation & giới hạn Docker
Cả Android host và container Debian 13 đều bật đủ `cgroup.controllers` / `cgroup.subtree_control`:
```text
cpu io memory pids
```
Kiểm thử `docker run --rm --memory=64m --memory-swap=64m --cpus=0.5 --pids-limit=64 alpine ...`:
```text
memory.max      = 67108864
memory.swap.max = 0
cpu.max         = 50000 100000
pids.max        = 64
io.*            = io.latency  io.max  io.pressure  io.stat  io.weight
```

### 3. Kernel WireGuard native
```text
# zcat /proc/config.gz | grep CONFIG_WIREGUARD
CONFIG_WIREGUARD=y

# ip link add wg0 type wireguard && ip -d link show wg0
... link/none ... wireguard ...
# (Các VPN/mesh client hỗ trợ WireGuard như wg-quick, NetBird tự nhận chế độ Kernel)
```

### 4. Mức RAM nền sạch & điện năng (minh bạch)
Trên tổng **`11.32 GiB`** RAM khả dụng (sau khi DTBO headless `32 MiB` thu hồi `~992 MiB` từ `camera_mem_region` và bản vá `fs/proc/meminfo.c` cộng đúng `HugepagePool` vào `MemAvailable`), khi máy ở trạng thái **sạch chưa cài thêm dịch vụ cá nhân** (chỉ có Android headless đã tắt `zygote`/UI + Debian 13 LXC nền cơ bản):

| Thành phần nền (chưa cài dịch vụ phụ) | Mức chiếm dụng |
| :--- | :--- |
| **Tổng nền đã dùng (ước tính thực đo)** | **`~1.5–1.6 GiB`** |
| ↳ Kernel, driver Qualcomm & CMA cố định | `~1.0+ GiB` |
| ↳ Android native HALs (đã dừng `zygote`/UI) | `~205 MiB` |
| ↳ Hệ điều hành Debian 13 LXC cơ bản (`systemd`) | `~100–150 MiB` |
| **RAM trống khả dụng cho container/dịch vụ** | **`~9.7–9.8 GiB`** |

- **Điện năng toàn máy (headless, không màn hình):** Idle khoảng **`~1–2W`** từ nguồn sạc (khi giữ pin ở `60%`, dòng vào/ra pin dao động quanh `0 mA` / `~0W`); full-load toàn bộ 8 nhân khoảng **`~7–8W`**.

---

## Thành phần & Kết quả đóng gói sẵn

Thay vì phải tinh chỉnh tay từng lần flash, toàn bộ bản vá và script đã được gom gọn:

- **Kernel (`4.19.113-diepkhoa`):** Base `GoRhanHee/kernel_samsung_sm8250` (`z3q_kor_singlex_defconfig`), `KernelSU-Next` + `SuSFS`, `wireguard-linux-compat v1.0.20220627`, vá `MemAvailable` cho `HugepagePool`, DTBO headless `CAMERA_MEM_MB=32` (đủ 4 board `Z3Q KOR` `r13`–`r16`), và [`config/docker.config`](config/docker.config) (namespaces, cgroups, `OverlayFS`, bridge/netfilter, `IPVS`, `SECCOMP`, USB-LAN `RTL8152`/`AX88179_178A`/`CDC_ETHER`, `WIREGUARD=y`).
- **Tự động hóa Headless 24/7 (`scripts/`):** Delegate cgroup v2 sớm trước khi Droidspaces chạy (`delegate_cgroupv2_root`), giới hạn sạc pin hysteresis `50–60%`, dừng `zygote`/`surfaceflinger`/media HALs an toàn, watchdog mạng + gia hạn DHCP 4h không cần UI + giữ DNAT UDP NetBird, giới hạn trần xung CPU (`1.8`..`max`), và drop-in tối ưu Ollama (`CPU 4–7`).
- **Hệ điều hành bên trong LXC:** Chạy `systemd` trên cgroup v2, Docker `overlay2`, Kernel WireGuard `wt0`, cập nhật bảo mật tự động (`unattended-upgrades`), và `journald` lưu trên RAM (`Storage=volatile`).

---

## Profile CI & Gói file Odin

Workflow [`.github/workflows/build.yml`](.github/workflows/build.yml) mặc định build song song **dual-profile** (`docker-v2max` và `docker-safe`), tự kiểm tra `effective.config`, header/cmdline `boot.img`, SHA-256 trong từng `.tar` và FDT của cả 4 board `r13`–`r16`:

| Profile | `EXTRA_CMDLINE` | `CONFIG_RT_GROUP_SCHED` | `CONFIG_WIREGUARD` | Kết quả chính |
| :--- | :--- | :--- | :--- | :--- |
| **`docker-v2max`** *(Khuyến nghị)* | `cgroup_no_v1=memory,blkio,cpu` | Tắt | `=y` | Full cgroup v2 (`cpu io memory pids`) + eBPF + Kernel WireGuard |
| **`docker-safe`** *(Fallback)* | `cgroup_no_v1=memory` | `=y` | `=y` | Dự phòng nếu cần giữ `RT_GROUP_SCHED` hoặc `cpu`/`blkio` ở v1 |
| **`baseline`** | *(trống)* | Mặc định | Mặc định | Gần gốc upstream nhất để đối chiếu |

**Gói `.tar` xuất ra (slot `AP` trong Odin):**
- **`docker-v2max`:** `boot_docker_headless_32m_v2max.tar` (boot + dtbo `32 MiB`, khuyến nghị cho headless), `boot_docker_v2max.tar` (giữ camera `1024 MiB`), `boot_only_docker_v2max.tar`, `dtbo_only_docker_headless_32m_v2max.tar`.
- **`docker-safe`:** `boot_docker_headless_32m.tar`, `boot_docker.tar`, `boot_only_docker.tar`, `dtbo_only_docker.tar`, `dtbo_only_docker_headless_32m.tar`.
- **Rollback camera về `1024 MiB`:** Flash `dtbo_only_docker.tar` (giữ nguyên `boot.img` và `/data`).

---

## Cấu trúc repository

| Đường dẫn | Vai trò |
| :--- | :--- |
| [`build_local.sh`](build_local.sh) | Build kernel, tích hợp `wireguard-linux-compat`, vá DTBO headless và đóng gói `.tar` Odin |
| [`config/docker.config`](config/docker.config) | Fragment Kconfig Docker/LXC/WireGuard + `CONFIG_LOCALVERSION="-diepkhoa"` |
| [`.github/workflows/build.yml`](.github/workflows/build.yml) | CI dual-profile (`docker-safe` + `docker-v2max`), kiểm chứng nhị phân & xuất Release |
| [`scripts/setup_autostart.sh`](scripts/setup_autostart.sh) | Cài `/data/adb/service.d/`, `/data/adb/bin/`, `delegate_cgroupv2_root` & cấu hình |
| [`scripts/install_daemon.sh`](scripts/install_daemon.sh) | Cài đặt 1 dòng **`s20u-daemon`** (Go `arm64` binary từ Release + kiểm tra SHA-256 + tự tắt loop shell cũ) |
| [`scripts/s20u_daemon_ctl.sh`](scripts/s20u_daemon_ctl.sh) | Script điều khiển `s20u-daemon` (`start/stop/restart/status`, `oom_score_adj=-900`, khóa chống chạy trùng) |
| [`scripts/s20u-daemon.example.yaml`](scripts/s20u-daemon.example.yaml) | Cấu hình mẫu `s20u-daemon` (Tri-WAN failover, `MAX77705` True OCV voltage guard, hostguard NAT/RPS/USB) |
| [`scripts/s20u_charge_limit.sh`](scripts/s20u_charge_limit.sh) | Giới hạn sạc Buck-Only pass-through (`batt_full_capacity`, `batt_slate_mode=0`) & True OCV guard |
| [`scripts/s20u_net_watchdog.sh`](scripts/s20u_net_watchdog.sh) | Watchdog mạng headless, gia hạn DHCP 4h, sửa `ip rule` & giữ DNAT UDP NetBird |
| [`scripts/s20u_udhcpc_noop.sh`](scripts/s20u_udhcpc_noop.sh) | Hook no-op cho `busybox udhcpc` để giữ nguyên policy routing của `netd` |
| [`scripts/s20u_cpu_cap.sh`](scripts/s20u_cpu_cap.sh) | Quản lý trần xung CPU (`1.8`..`max`) trên Android host |
| [`scripts/lxc/ollama-override.conf`](scripts/lxc/ollama-override.conf) | Drop-in systemd tối ưu Ollama (`f16` KV, `ctx=8192`, `cache_ram=256`, `CPU 4–7`) |
| [`scripts/lxc/android-sh`](scripts/lxc/android-sh) | Cầu nối ADB TCP (`172.28.0.1:5555`) chạy lệnh root Android host từ bên trong LXC |
| [`scripts/lxc/s20u-cpu-cap`](scripts/lxc/s20u-cpu-cap) | Wrapper gọi `s20u_cpu_cap.sh` ngay từ bên trong container LXC |

---

## Cài đặt & Nâng cấp nhanh

1. **Flash Kernel qua Odin (slot `AP`):**
   - Headless (`docker-v2max`, không cần camera): **`boot_docker_headless_32m_v2max.tar`** (kèm `vbmeta_disabled.tar` nếu mới unlock bootloader lần đầu).
   - Giữ camera `1024 MiB`: **`boot_docker_v2max.tar`** (hoặc `boot_only_docker_v2max.tar`).
   - Rollback camera: **`dtbo_only_docker.tar`**. Fallback `docker-safe`: **`boot_only_docker.tar`**.
2. **Nâng cấp Droidspaces lên `>= v7.6.0`** (bắt buộc để tách `[ds-monitor]` và delegate full cgroup v2 sạch).
3. **Cài tự động hóa & delegate cgroup v2 trên Android host:**
   ```sh
   su -c "curl -fsSL https://raw.githubusercontent.com/diepkhoa/s20u-z3q-kernel/main/scripts/setup_autostart.sh | sh"
   ```
4. **(Khuyến nghị) Cài `s20u-daemon` (Go) bằng 1 dòng lệnh** *(thay thế `s20u_net_watchdog.sh` + `s20u_charge_limit.sh loop` — tự quản lý Tri-WAN USB-LAN/Wi-Fi/4G failover, `MAX77705` True OCV `batt_inbat_voltage_ocv` voltage guard, giữ `batt_slate_mode=0`, NAT UDP P2P, Doze, RPS/IRQ big-core và USB-C Hub recovery)*:
   ```sh
   su -c "curl -fsSL https://raw.githubusercontent.com/diepkhoa/s20u-z3q-kernel/main/scripts/install_daemon.sh | sh"
   ```
   > **Mẹo phần cứng 24/7 với USB-C Hub Gigabit (`VL815` + `RTL8153`):** Nên cấp nguồn qua củ sạc **5V non-PD (5W–10W)** + dây ngắn lõi tốt thay vì củ PD nhanh để tránh lỗi PD `DR_Swap` làm Hub rớt từ `5000M` (USB 3.0) về `480M` sau khi warm-reboot.
5. **Thiết lập Debian 13 LXC & Headless 24/7:**
   - Khởi động container trên Droidspaces `v7.6.0`, cài Docker (`systemd` driver), NetBird (tự nhận `Kernel` / `wt0`), bật `unattended-upgrades` và đặt `Storage=volatile` trong `journald.conf`.
   - Tùy chọn AI/tiện ích: chép [`scripts/lxc/ollama-override.conf`](scripts/lxc/ollama-override.conf) vào `/etc/systemd/system/ollama.service.d/override.conf`, chép [`scripts/lxc/android-sh`](scripts/lxc/android-sh) và [`scripts/lxc/s20u-cpu-cap`](scripts/lxc/s20u-cpu-cap) vào `/usr/local/bin/`.
   - Chỉnh `/data/adb/s20u_server.conf`: đặt `HEADLESS_STOP=1`, `HEADLESS_STOP_MEDIA=1`, `CONTAINER_UDP_FORWARD` (nếu forward UDP NetBird vào NAT), và `DROIDSPACES_CONTAINER`.

---

## Ghi nhận nguồn (Credits & Upstream)
- **[GoRhanHee/kernel_samsung_sm8250](https://github.com/GoRhanHee/kernel_samsung_sm8250)** & toolchain LLVM 10.0 / GCC 4.9 — cây nhân SM8250 và bộ đóng gói `AIK_z3q`.
- **[KernelSU-Next/KernelSU-Next](https://github.com/KernelSU-Next/KernelSU-Next)** — giải pháp root tích hợp trực tiếp ở kernel.
- **[WireGuard/wireguard-linux-compat](https://github.com/WireGuard/wireguard-linux-compat)** (`v1.0.20220627`) — backport WireGuard kernel-space cho Linux `4.19`.
- **[ravindu644/Droidspaces-OSS](https://github.com/ravindu644/Droidspaces-OSS)** (`v7.6.0+`) — runtime LXC/namespace gọn nhẹ cho Android.

## Giấy phép (License)
Mã nguồn Linux kernel upstream tuân theo giấy phép **GPLv2**; các thành phần upstream (`KernelSU-Next`, `wireguard-linux-compat`, `Droidspaces-OSS`) tuân theo giấy phép tương ứng tại kho gốc của từng dự án. Các script cấu hình và tài liệu trong repo này được cung cấp nguyên trạng (*as-is*) không kèm bảo hành — hãy tự kiểm tra và sao lưu dữ liệu trước khi flash máy.
