# Samsung Galaxy S20 Ultra (`SM-G988N` / `z3q`) — Headless Homelab, Docker & Local AI Kernel

Biến chiếc Samsung Galaxy S20 Ultra 5G (`SM-G988N` / `z3q`, Snapdragon 865, 12 GiB RAM, Android 13 / One UI 5.1 — đặc biệt là máy hỏng màn hình hoặc chỉ còn mainboard) thành **node Linux/Docker & Local AI chạy ngầm 24/7 siêu tiết kiệm điện**, dùng Android headless (tắt `zygote` / `surfaceflinger`) kết hợp **[Droidspaces `v7.6.0`](https://github.com/ravindu644/Droidspaces-OSS)** chạy trực tiếp Debian 13+ LXC, Docker (`overlay2`) và Kernel WireGuard (NetBird) trên nhân **`4.19.113-diepkhoa`**.

<p align="center">
  <img src="assets/s20u-kernel-info.jpg" width="320" alt="Samsung Galaxy S20 Ultra SM-G988N Kernel 4.19.113-diepkhoa" />
</p>

> [!NOTE]
> Ảnh trên là ảnh chụp thông tin kernel trên Android UI trước khi chuyển sang headless. Nếu bạn muốn bổ sung thêm ảnh chụp Android UI mới hoặc ảnh terminal bên trong Debian 13 LXC, có thể đặt thêm file ảnh vào thư mục [`assets/`](assets/).

---

## Đọc trước khi làm theo — Tại sao có dự án này, Ưu & Nhược điểm thẳng thắn

Mục tiêu của dự án **không phải** là khoe điểm benchmark hay biến điện thoại thành máy chủ enterprise. Nó tồn tại để trả lời một câu hỏi thực tế: *liệu có thể tận dụng một chiếc S20 Ultra hỏng màn/mainboard rời thành node Homelab/Docker/AI nhỏ gọn, yên tĩnh, ăn ít điện, mà vẫn dùng chuẩn **cgroup v2** hiện đại trên kernel Samsung `4.19` hay không?*

Trước khi mất thời gian unlock bootloader và flash máy, hãy đọc kỹ cả ưu lẫn nhược điểm đã kiểm chứng thực tế trên máy `SM-G988N`:

### Điểm mạnh thực tế (đã kiểm chứng)
- **RAM khủng & siêu tiết kiệm điện:** 12 GiB LPDDR5 — sau khi dùng bản DTBO headless `32 MiB` (thu hồi `+992 MiB` từ `camera_mem_region`), hệ thống nhận **`11.32 GiB`** RAM khả dụng (`11Gi total`, `1.8Gi used`, **`9.5Gi available`** khi idle).
- **Full cgroup v2 thực dụng ngay trên kernel `4.19` (`docker-v2max`):** Đạt đủ **`cpu`, `io`, `memory`, `pids`** + eBPF `devices` bên trong Debian 13 LXC và Docker (`--memory`, `--memory-swap`, `--cpus`, `--pids-limit`, `io.max`, `io.latency`, `io.weight`), **không phải khóa chết Debian/systemd vào cgroup v1** (sẵn sàng lên Debian 14 / `systemd 258+`).
- **Kernel WireGuard native (`CONFIG_WIREGUARD=y`):** Tích hợp `wireguard-linux-compat v1.0.20220627`; NetBird tự chuyển sang **`Interface type: Kernel`** (`wt0` kiểu `wireguard` thay vì `tun` userspace).
- **USB-C to Ethernet (RJ45) sẵn sàng:** Đã bật sẵn driver `CONFIG_USB_RTL8152`, `CONFIG_USB_NET_AX88179_178A`, `CONFIG_USB_NET_CDCETHER`.
- **Root sạch & tự động hóa CI (`KernelSU-Next`):** Không phải patch ramdisk thủ công bằng app Magisk mỗi lần build kernel mới; flash qua Odin là tự boot vào cấu hình headless.
- **Hiệu suất gần như bare-metal:** Chạy qua namespace nên gần như 0% hao hụt CPU/RAM ảo hóa, đồng thời giữ nguyên firmware Wi-Fi/USB/pin/thermal của Samsung. (Số đo thực tế micro I/O: `rootfs.img` qua loop đạt `~147 MB/s` avg `conv=fsync`, còn ghi trực tiếp lên thư mục `/data` `f2fs` đạt `~246–272 MB/s`.)

### Nhược điểm & Giới hạn thật (cần cân nhắc kỹ)
- **Gắn chặt với kernel BSP cũ (`4.19.113`, pre-GKI):** Không thể nâng lên GKI 5.x/6.x mà không làm mất phần cứng (GPU, modem, USB, Wi-Fi blobs của Samsung).
- **Giới hạn cố hữu của Linux `4.19` trên cgroup v2:**
  - Không có `cpuset` v2 (chỉ có từ Linux 5.0 → `docker info` vẫn còn cảnh báo `No cpuset support`).
  - Không có `freezer` v2 (chỉ có từ Linux 5.2 → `docker pause` không hoạt động trên v2).
  - Thiếu `New mount API` (Linux 5.2+) và `idmapped mounts` (Linux 5.12+).
- **Chỉ dành cho đúng model `SM-G988N` (`z3q` Hàn Quốc, Snapdragon 865):** Không flash trực tiếp cho bản Exynos (`z3s`) hay biến thể khác nếu không tự chỉnh defconfig/DTS.
- **Rủi ro phần cứng, pin, tản nhiệt & bootloader:** Bắt buộc unlock bootloader (**mất Knox vĩnh viễn**). Nếu cắm nguồn 24/7 phải tự xử lý tản nhiệt và giới hạn sạc pin `50–60%` (hoặc mod tháo pin). Dùng bản DTBO headless `32 MiB` sẽ **không dùng được camera** (có sẵn file `dtbo_only_docker.tar` để rollback).
- **Bắt buộc dùng Droidspaces `>= v7.6.0` + host delegation sớm:** Bản `v7.3.0` trở xuống bị lỗi `I/O error` khi delegate cgroup v2 do `[ds-monitor]` nằm chung cgroup với container.
- **Mục đích sử dụng & an toàn dữ liệu:** Rất phù hợp làm homelab, AI cục bộ nhẹ, monitor phụ hoặc môi trường học tập. **Không nên** coi đây là máy chủ production chịu tải ghi cực nặng liên tục lên flash UFS mà không có sao lưu định kỳ.

---

## Bằng chứng thực đo — Android Host & Bên trong Debian 13 LXC

Các số liệu dưới đây được ghi nhận trực tiếp trên máy `SM-G988N` chạy bản **`docker-v2max`**:

- **Kernel:** `4.19.113-diepkhoa #1 SMP PREEMPT Wed Dec 23 07:30:30 UTC 2026`
- **Droidspaces:** `v7.6.0` (đã tách `[ds-monitor]` sang cgroup `droidspaces.monitor` riêng)

### 1. Cgroup v2 delegation (Host & Debian 13 LXC)
- Cả `cgroup.controllers` lẫn `cgroup.subtree_control` trên Android host và bên trong container Debian 13 đều bật đủ:
```text
cpu io memory pids
```
- Tiến trình giám sát của Droidspaces đã tách riêng vào `droidspaces.monitor`, tránh lỗi `I/O error` khi bật `subtree_control` cho container.

### 2. `docker info` (tóm tắt kiểm chứng thực tế)
```text
Cgroup Driver: systemd
Cgroup Version: 2
Storage Driver: overlay2
Total Memory: 11.32GiB

WARNING: No cpuset support
WARNING: bridge-nf-call-iptables is disabled
WARNING: bridge-nf-call-ip6tables is disabled
```
*(Chỉ còn đúng 3 cảnh báo trên: `No cpuset support` là giới hạn cố hữu của Linux `4.19` khi chạy cgroup v2; hai cảnh báo `bridge-nf-call-iptables/ip6tables` phụ thuộc namespace/sysctl của bridge container.)*

### 3. Giới hạn tài nguyên cgroup v2 thực tế trên Docker container
Chạy kiểm thử với:
```sh
docker run --rm --memory=64m --memory-swap=64m --cpus=0.5 --pids-limit=64 alpine ...
```
Kết quả đọc trực tiếp từ cgroup v2 bên trong container:
```text
memory.max      = 67108864
memory.swap.max = 0
cpu.max         = 50000 100000
pids.max        = 64
io.*            = io.latency  io.max  io.pressure  io.stat  io.weight
```

### 4. Kernel WireGuard native (NetBird)
```text
# netbird status (đã ẩn địa chỉ IP riêng)
Interface type: Kernel
NetBird IP: 100.x.y.z/16
Peers count: 8/10 Connected

# ip -d link show wt0
... link/none ... wireguard ...
```
*(Giao diện `wt0` chạy trực tiếp ở kernel-space kiểu `wireguard`, không còn fallback về `tun` userspace.)*

### 5. RAM idle (`free -h`) & Micro I/O
```text
total   used    free    shared  buff/cache  available
11Gi    1.8Gi   ...     ...     ...         9.5Gi
```
*(Đã cộng phần `HugepagePool` Samsung vào `MemAvailable` trong `fs/proc/meminfo.c` để số liệu phản ánh đúng RAM khả dụng thực tế.)*

| Đường dẫn lưu trữ (Micro I/O `conv=fsync`) | Tốc độ ghi trung bình thực đo | Ghi chú |
| :--- | :--- | :--- |
| `rootfs.img` (qua loop device) | `~147 MB/s` | Tiện đóng gói/di chuyển container nhưng có overhead lớp loop |
| Thư mục trực tiếp trên `/data` (`f2fs`) | `~246–272 MB/s` | Nhanh hơn rõ rệt cho workload Docker/DB/AI cần I/O |

---

## Các profile build Kernel (Dual-Profile CI)

Workflow [`.github/workflows/build.yml`](.github/workflows/build.yml) mặc định build song song cả **`docker-safe`** và **`docker-v2max`** (có thể chọn từng profile hoặc `baseline` qua `workflow_dispatch`):

| Profile | `BUILD_MODE` | `EXTRA_CMDLINE` | `CONFIG_RT_GROUP_SCHED` | `CONFIG_WIREGUARD` | Mục đích |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **`docker-v2max`** *(Khuyến nghị — đã kiểm chứng boot sạch trên SM-G988N Android 13)* | `docker` | `cgroup_no_v1=memory,blkio,cpu` | **Tắt** (`is not set`) | `=y` | Full cgroup v2 (`cpu`, `io`, `memory`, `pids`) + Kernel WireGuard |
| **`docker-safe`** *(Dự phòng an toàn)* | `docker` | `cgroup_no_v1=memory` | Giữ `=y` | `=y` | Fallback nếu cần giữ `RT_GROUP_SCHED` hoặc `cpu`/`blkio` ở v1 |
| **`baseline`** | `baseline` | *(trống)* | Theo defconfig gốc | Theo defconfig gốc | Gần gốc `GoRhanHee/kernel_samsung_sm8250` nhất để đối chiếu |

### Gói file Odin xuất ra từ CI / GitHub Releases
- **Bản `docker-v2max` (Khuyến nghị):**
  - `boot_only_docker_v2max.tar` — chỉ ghi `boot.img` (giữ nguyên `dtbo` camera `1024 MiB`).
  - `boot_docker_v2max.tar` — gồm `boot.img` + `dtbo.img` chuẩn (`1024 MiB` camera).
  - `boot_docker_headless_32m_v2max.tar` — gồm `boot.img` + `dtbo.img` headless `32 MiB` (**thu hồi `+992 MiB` RAM**, tắt camera).
  - `dtbo_only_docker_headless_32m_v2max.tar` — chỉ ghi `dtbo.img` headless `32 MiB`.
- **Bản `docker-safe` (Fallback):** `boot_docker.tar`, `boot_only_docker.tar`, `dtbo_only_docker.tar`, `boot_docker_headless_32m.tar`, `dtbo_only_docker_headless_32m.tar`.
- **Rollback camera về `1024 MiB`:** luôn dùng `dtbo_only_docker.tar` (giữ nguyên `boot.img` và `/data`).

*(CI tự động kiểm tra nhị phân `effective.config`, header/cmdline `boot.img`, SHA-256 trong từng file `.tar`, và xác minh FDT cho đủ 4 board `Z3Q KOR` `r13`–`r16`.)*

---

## Tính năng tích hợp thêm

### 1. Kernel `4.19.113-diepkhoa`
- Nền tảng `GoRhanHee/kernel_samsung_sm8250` (nhánh `x1q`, `z3q_kor_singlex_defconfig`) + `KernelSU-Next` (commit `effdc4fc`) + `SuSFS`, đóng gói chuẩn firmware `G988NKSS8IYC2` bằng `AIK_z3q` + `dtbo.img`.
- **DTBO Headless (`CAMERA_MEM_MB=32`):** Rút `camera_mem_region` từ `1024 MiB` xuống `32 MiB` trên cả 4 board `Z3Q KOR` (`r13`–`r16`), nâng `MemTotal` từ `10,857,520 kB` (`10.35 GiB`) lên `11,873,320 kB` (`11.32 GiB`). `workflow_dispatch` hỗ trợ chọn `32`, `64`, hoặc `1024`.
- **Chuẩn hóa `MemAvailable` (`fs/proc/meminfo.c`):** Cộng phần `HugepagePool` (`~1.75 GiB` của `kzerod` Samsung) vào `MemAvailable` khi `BUILD_MODE=docker`, giúp `free`, `prometheus-node-exporter` và Grafana báo đúng RAM khả dụng.
- **Kconfig Docker/LXC/VPN** ([`config/docker.config`](config/docker.config)): Namespaces (`UTS`, `IPC`, `USER`, `PID`, `NET`, `MOUNT`), cgroups (`CPU`, `CPUACCT`, `DEVICES`, `FREEZER`, `CPUSETS`, `MEMCG` + swap, `PIDS`, `BLK_CGROUP`, `BLK_CGROUP_IOLATENCY`), `OverlayFS`, `Bridge` + `Bridge Netfilter`, `VETH`, `VXLAN`, `IPVS`, `IP6_NF_NAT` / `MASQUERADE`, `SYSVIPC`, `SECCOMP`, USB-to-LAN (`RTL8152`, `AX88179_178A`, `CDC_ETHER`), và `CONFIG_WIREGUARD=y`.

### 2. Tự động hóa Headless 24/7 trên Android Host
Cài qua [`scripts/setup_autostart.sh`](scripts/setup_autostart.sh):
- **Delegate cgroup v2 sớm (`delegate_cgroupv2_root`):** Tự ghi `+{memory,pids,io,cpu,cpuset}` (những controller khả dụng) vào `/sys/fs/cgroup/cgroup.subtree_control` ngay đầu script boot và trước khi khởi động Droidspaces.
- **Giới hạn sạc pin hysteresis `50%–60%`** ([`scripts/s20u_charge_limit.sh`](scripts/s20u_charge_limit.sh)): Dùng `batt_full_capacity=60` kết hợp `batt_slate_mode` chỉ sạc lại khi pin xuống ≤ `50%`, đồng thời tắt sạc nhanh để giảm nhiệt khi cắm nguồn 24/7.
- **Safe Headless UI & chống bão `crash_dump32`** (`HEADLESS_STOP=1`, `HEADLESS_STOP_MEDIA=1`): Tắt `surfaceflinger`, `zygote`, `zygote_secondary`, audio/camera/media HALs khi không dùng, nhưng giữ nguyên `netd` và `adbd`.
- **Network Watchdog & gia hạn DHCP không cần UI** ([`scripts/s20u_net_watchdog.sh`](scripts/s20u_net_watchdog.sh) + [`scripts/s20u_udhcpc_noop.sh`](scripts/s20u_udhcpc_noop.sh)): Gia hạn DHCP mỗi 4 giờ bằng `busybox udhcpc`, tự phục hồi `ip rule` của host & rule DNAT UDP NetBird, và hồi phục Wi-Fi 2 tầng (TIER-1 qua `wpa_cli`, TIER-2 bật tạm UI nếu cần).
- **Quản lý trần xung CPU** ([`scripts/s20u_cpu_cap.sh`](scripts/s20u_cpu_cap.sh)): Đổi nhanh profile `1.8` / `1.9` / `2.0` / `2.1` / `2.2` / `2.25` / `max` trên host hoặc gọi từ bên trong LXC qua [`scripts/lxc/s20u-cpu-cap`](scripts/lxc/s20u-cpu-cap).
- **Tùy chọn Local AI (Ollama):** Kèm [`scripts/lxc/ollama-override.conf`](scripts/lxc/ollama-override.conf) ghim 4 nhân lớn Cortex-A77 (`CPU 4–7`), `OLLAMA_KV_CACHE_TYPE=f16`, `OLLAMA_CONTEXT_LENGTH=8192`, `LLAMA_ARG_CACHE_RAM=256`.

---

## Cấu trúc repository

| Đường dẫn | Vai trò |
| :--- | :--- |
| [`build_local.sh`](build_local.sh) | Script build kernel, tích hợp `wireguard-linux-compat`, vá DTBO headless và đóng gói `.tar` chuẩn Odin |
| [`config/docker.config`](config/docker.config) | Fragment Kconfig cho Docker/LXC/WireGuard + `CONFIG_LOCALVERSION="-diepkhoa"` |
| [`.github/workflows/build.yml`](.github/workflows/build.yml) | Workflow CI build dual-profile (`docker-safe` + `docker-v2max`), kiểm chứng nhị phân & xuất Release |
| [`scripts/setup_autostart.sh`](scripts/setup_autostart.sh) | Cài `/data/adb/service.d/`, `/data/adb/bin/`, `delegate_cgroupv2_root` & file cấu hình |
| [`scripts/s20u_charge_limit.sh`](scripts/s20u_charge_limit.sh) | Giới hạn sạc pin hysteresis `50–60%` & kiểm tra trạng thái pin |
| [`scripts/s20u_net_watchdog.sh`](scripts/s20u_net_watchdog.sh) | Watchdog mạng headless, gia hạn DHCP 4h, sửa `ip rule` & giữ DNAT UDP NetBird |
| [`scripts/s20u_udhcpc_noop.sh`](scripts/s20u_udhcpc_noop.sh) | Hook no-op cho `busybox udhcpc` để giữ nguyên policy routing của `netd` |
| [`scripts/s20u_cpu_cap.sh`](scripts/s20u_cpu_cap.sh) | Quản lý trần xung CPU (`1.8`..`max`) trên Android host |
| [`scripts/lxc/ollama-override.conf`](scripts/lxc/ollama-override.conf) | Drop-in systemd tối ưu Ollama (`f16` KV, `ctx=8192`, `cache_ram=256`, `CPU 4–7`) |
| [`scripts/lxc/android-sh`](scripts/lxc/android-sh) | Cầu nối ADB TCP (`172.28.0.1:5555`) chạy lệnh root Android host từ bên trong LXC |
| [`scripts/lxc/s20u-cpu-cap`](scripts/lxc/s20u-cpu-cap) | Wrapper gọi `s20u_cpu_cap.sh` ngay từ bên trong container LXC |

---

## Cài đặt & Nâng cấp nhanh

### 1. Flash Kernel qua Odin (slot `AP`)
- **Khuyến nghị (`docker-v2max`, máy headless không cần camera):** Tải **`boot_docker_headless_32m_v2max.tar`** nạp vào slot **AP** (kèm `vbmeta_disabled.tar` nếu mới unlock bootloader lần đầu).
- **Nếu vẫn cần dùng camera:** Nạp **`boot_docker_v2max.tar`** (hoặc `boot_only_docker_v2max.tar` nếu đã đang chạy cùng `dtbo` chuẩn `1024 MiB`).
- **Rollback camera về `1024 MiB`:** Chỉ cần flash **`dtbo_only_docker.tar`** vào slot **AP** (không đụng `boot.img` hay `/data`).
- **Nếu muốn fallback an toàn về `docker-safe`:** Flash `boot_only_docker.tar` (hoặc `boot_docker.tar`).

### 2. Nâng cấp Droidspaces lên `>= v7.6.0`
Bắt buộc nâng cấp **Droidspaces lên `v7.6.0` trở lên** trước khi khai thác full cgroup v2 (`v7.3.0` trở xuống sẽ gặp lỗi `I/O error` khi delegate cgroup v2 do `[ds-monitor]` nằm chung cgroup với container).

### 3. Cài tự động hóa & delegate cgroup v2 trên Android host
Mở Termux hoặc ADB root shell và chạy:
```sh
su -c "curl -fsSL https://raw.githubusercontent.com/diepkhoa/s20u-z3q-kernel/main/scripts/setup_autostart.sh | sh"
```
Script sẽ cài `delegate_cgroupv2_root` chạy sớm trong `/data/adb/service.d/s20u_server_boot.sh` để mở đủ controller cgroup v2 trước khi Droidspaces khởi động container.

### 4. Thiết lập container Debian 13 & chuyển sang Headless 24/7
- Tạo/khởi động container Debian 13 trên Droidspaces `v7.6.0`, cài Docker (`systemd` driver) và NetBird (tự nhận `Interface type: Kernel` trên `wt0`).
- Nếu dùng Local AI (Ollama), chép [`scripts/lxc/ollama-override.conf`](scripts/lxc/ollama-override.conf) vào `/etc/systemd/system/ollama.service.d/override.conf`, và chép [`scripts/lxc/android-sh`](scripts/lxc/android-sh) cùng [`scripts/lxc/s20u-cpu-cap`](scripts/lxc/s20u-cpu-cap) vào `/usr/local/bin/`.
- Chỉnh `/data/adb/s20u_server.conf`: đặt `HEADLESS_STOP=1`, `HEADLESS_STOP_MEDIA=1` (nếu không dùng audio/camera Android), `CONTAINER_UDP_FORWARD` (nếu cần forward UDP NetBird vào container NAT), và tên `DROIDSPACES_CONTAINER`.

---

## Ghi nhận nguồn (Credits & Upstream)
- **[GoRhanHee/kernel_samsung_sm8250](https://github.com/GoRhanHee/kernel_samsung_sm8250)** & toolchain LLVM 10.0 / GCC 4.9 — cây nhân SM8250 và bộ đóng gói `AIK_z3q`.
- **[KernelSU-Next/KernelSU-Next](https://github.com/KernelSU-Next/KernelSU-Next)** — giải pháp root tích hợp trực tiếp ở kernel.
- **[WireGuard/wireguard-linux-compat](https://github.com/WireGuard/wireguard-linux-compat)** (`v1.0.20220627`) — backport WireGuard kernel-space cho Linux `4.19`.
- **[ravindu644/Droidspaces-OSS](https://github.com/ravindu644/Droidspaces-OSS)** (`v7.6.0+`) — runtime LXC/namespace gọn nhẹ cho Android.

## Giấy phép (License)
Mã nguồn Linux kernel upstream tuân theo giấy phép **GPLv2**; các thành phần upstream (`KernelSU-Next`, `wireguard-linux-compat`, `Droidspaces-OSS`) tuân theo giấy phép tương ứng tại kho gốc của từng dự án. Các script cấu hình và tài liệu trong repo này được cung cấp nguyên trạng (*as-is*) không kèm bảo hành — hãy tự kiểm tra và sao lưu dữ liệu trước khi flash máy.
