# Samsung Galaxy S20 Ultra (`SM-G988N` / `z3q`) — Headless AI Monitor & Docker Kernel

Biến chiếc Samsung Galaxy S20 Ultra 5G (Snapdragon 865, 12 GB RAM, Android 13 / One UI 5.1 — kể cả máy đã tháo màn hình/camera) thành một **node Linux/Docker & Local AI chạy ngầm 24/7 siêu tiết kiệm điện**:

- **Local AI Node (Ollama + `gemma4:e2b-it-qat`)**: Ghim 4 nhân lớn Cortex-A77 (`CPU 4–7`), Flash Attention, `OLLAMA_KV_CACHE_TYPE=f16`, `OLLAMA_CONTEXT_LENGTH=8192`, `LLAMA_ARG_CACHE_RAM=256`, `keep_alive=-1` để xử lý tác vụ AI cục bộ & giám sát homelab 24/7.
- **Native Container (không VM)**: Chạy trực tiếp LXC (Debian 13 via [Droidspaces](https://github.com/ravindu644/Droidspaces-OSS)) + Docker (`overlay2`) + NetBird Mesh VPN trên cùng nhân Linux `4.19.113-diepkhoa`.

<p align="center">
  <img src="assets/s20u-kernel-info.jpg" width="320" alt="Samsung Galaxy S20 Ultra SM-G988N Kernel 4.19.113-diepkhoa" />
</p>

---

## Tính năng chính

### 1. Kernel `4.19.113-diepkhoa` (Build qua GitHub Actions CI)
- Dựa trên cây nhân hợp nhất `GoRhanHee/kernel_samsung_sm8250` (`x1q` + `z3q_kor_singlex_defconfig`) kèm `KernelSU-Next` + `SuSFS` và đóng gói chuẩn firmware `G988NKSS8IYC2` bằng `AIK_z3q --original` + `dtbo.img`.
- **Xuất song song 2 biến thể DTBO trong 1 lần build CI:**
  - **Bản chuẩn (`1024 MiB` camera):** `boot_docker.tar`, `boot_only_docker.tar`, `dtbo_only_docker.tar` (giữ nguyên tương thích camera và dùng làm file rollback).
  - **Bản Headless (`CAMERA_MEM_MB=32`, thu hồi `+992 MiB` RAM thật):** `dtbo_only_docker_headless_32m.tar` & `boot_docker_headless_32m.tar` — rút `camera_mem_region` từ `1,024 MiB` xuống `32 MiB` trên cả 4 board `Z3Q KOR` (`r13`–`r16`), nâng `MemTotal` từ `10,857,520 kB` (`10.35 GiB`) lên **`11,873,320 kB` (`11.32 GiB`)** mà không đụng `boot.img` hay `/data` *(chỉ dùng cho máy headless/đã tháo camera)*.
- **Chuẩn hóa báo cáo RAM `MemAvailable` (`fs/proc/meminfo.c`):** Cộng phần `HugepagePool` (`~1.75 GiB` trang trống 2 MiB của `kzerod` Samsung) vào `MemAvailable` khi build `BUILD_MODE=docker`, giúp `free -m`, `prometheus-node-exporter` và Grafana hiển thị đúng dung lượng RAM khả dụng thực tế (không bị báo ảo tăng ~1.75 GiB).
- Kích hoạt đầy đủ các tính năng cho Docker/LXC trong [`config/docker.config`](config/docker.config):
  - Namespaces (`UTS`, `IPC`, `USER`, `PID`, `NET`, `MOUNT`) & Cgroups (`CPU`, `CPUACCT`, `DEVICES`, `FREEZER`, `CPUSETS`, `MEMCG` + swap).
  - `OverlayFS` (`overlay2`), `Bridge` + `Bridge Netfilter`, `VETH`, `VXLAN`, `IPVS`, `xt_comment`, `REDIRECT`, `SYSVIPC`.
  - Driver USB-to-LAN (`RTL8152/RTL8153`, `AX88179`).

### 2. Vận hành Headless 24/7, Bảo vệ pin & Tự hồi phục mạng
Tự động cài đặt qua [`scripts/setup_autostart.sh`](scripts/setup_autostart.sh):
- **Giới hạn sạc pin hysteresis `50% – 60%`** ([`scripts/s20u_charge_limit.sh`](scripts/s20u_charge_limit.sh)): Dùng `batt_full_capacity=60` (hardware bypass `Not charging`) kết hợp `batt_slate_mode` chỉ sạc lại khi pin giảm ≤ `50%`, đồng thời tắt sạc nhanh để giảm nhiệt khi cắm nguồn 24/7.
- **Safe Headless UI & chống bão `crash_dump32`** (`HEADLESS_STOP=1`, `HEADLESS_STOP_MEDIA=1`): Tắt `surfaceflinger`, `zygote`, `zygote_secondary`, `powersnd`, `vendor.audio-hal`, `vendor.adsprpcd_audiopd` và các HAL camera/media; dọn `crash_dump32/64` & `drop_caches` để giữ RAM nền chỉ `~1.4 GB` trong khi vẫn giữ nguyên `netd` và `adbd`.
- **Network Watchdog & Gia hạn DHCP không cần Android UI** ([`scripts/s20u_net_watchdog.sh`](scripts/s20u_net_watchdog.sh) + [`scripts/s20u_udhcpc_noop.sh`](scripts/s20u_udhcpc_noop.sh)):
  - Gia hạn lease DHCP định kỳ mỗi 4 giờ bằng `busybox udhcpc` (hỗ trợ cả `wlan0` lẫn USB-to-LAN `eth0/enx*`).
  - Tự khôi phục rule định tuyến host (`repair_host_ip_rule`, `pref 22000`) và rule DNAT UDP NetBird (`ensure_container_udp_forward`) nếu `netd` khởi động lại.
  - Phục hồi Wi-Fi 2 tầng: **TIER-1** (`wpa_cli reassociate` → `disconnect/reconnect`, không bật UI) và **TIER-2** (bật tạm Android UI chỉ khi TIER-1 thất bại hoàn toàn).
- **Quản lý trần xung CPU Snapdragon 865** ([`scripts/s20u_cpu_cap.sh`](scripts/s20u_cpu_cap.sh)): Chuyển nhanh giữa các profile `1.8` / `1.9` / `2.0` / `2.1` / `2.2` / `2.25` / `max` qua `msm_performance/parameters/cpu_max_freq` và `scaling_max_freq` (hỗ trợ gọi trực tiếp từ bên trong LXC qua [`scripts/lxc/s20u-cpu-cap`](scripts/lxc/s20u-cpu-cap)).

---

## Cấu trúc chính

| Đường dẫn | Vai trò |
| :--- | :--- |
| [`build_local.sh`](build_local.sh) | Script build kernel + đóng gói `boot_docker.tar` chuẩn Odin |
| [`config/docker.config`](config/docker.config) | Fragment Kconfig cho Docker/LXC + `CONFIG_LOCALVERSION="-diepkhoa"` |
| [`.github/workflows/build.yml`](.github/workflows/build.yml) | Workflow CI build tự động trên `ubuntu-22.04` & tạo GitHub Release |
| [`scripts/setup_autostart.sh`](scripts/setup_autostart.sh) | Cài đặt trọn bộ `/data/adb/service.d/`, `/data/adb/bin/` & file cấu hình |
| [`scripts/s20u_charge_limit.sh`](scripts/s20u_charge_limit.sh) | Giới hạn sạc pin hysteresis `50–60%` & kiểm tra trạng thái pin |
| [`scripts/s20u_net_watchdog.sh`](scripts/s20u_net_watchdog.sh) | Watchdog mạng Headless, gia hạn DHCP 4h, sửa `ip rule` & giữ DNAT NetBird |
| [`scripts/s20u_udhcpc_noop.sh`](scripts/s20u_udhcpc_noop.sh) | Hook no-op cho `busybox udhcpc` để giữ nguyên policy routing của `netd` |
| [`scripts/s20u_cpu_cap.sh`](scripts/s20u_cpu_cap.sh) | Quản lý trần xung CPU (`1.8`..`max`) trên Android host |
| [`scripts/lxc/ollama-override.conf`](scripts/lxc/ollama-override.conf) | Drop-in systemd tối ưu Ollama (`f16` KV, `ctx=8192`, `cache_ram=256`, `CPU 4–7`) |
| [`scripts/lxc/android-sh`](scripts/lxc/android-sh) | Cầu nối ADB TCP (`172.28.0.1:5555`) chạy lệnh root Android host từ LXC |
| [`scripts/lxc/s20u-cpu-cap`](scripts/lxc/s20u-cpu-cap) | Wrapper gọi `s20u_cpu_cap.sh` ngay trong container LXC |

---

## Cài đặt nhanh

1. **Nạp Kernel qua Odin**:
   - **Cài mới / máy vẫn còn camera:** Tải `boot_docker.tar` tại mục **Releases**, nạp vào slot **AP** cùng `vbmeta_disabled.tar` (nếu cần tắt AVB lần đầu) ở Download Mode.
   - **Thu hồi `+992 MiB` RAM cho máy Headless (đang chạy sẵn `4.19.113-diepkhoa`):** Tải **`dtbo_only_docker_headless_32m.tar`** nạp vào slot **AP** (chỉ ghi phân vùng `dtbo`, giữ nguyên `boot.img` và `/data`). Muốn hoàn tác về `1024 MiB` camera chỉ cần flash lại **`dtbo_only_docker.tar`**.
   - *(Lưu ý: `workflow_dispatch` hỗ trợ tùy chọn `camera_mem_mb` gồm `32`, `64`, `1024`; CI tự động kiểm chứng nhị phân FDT cho cả 4 board `r13`–`r16`).*
2. **Cấp quyền Root & cài tự động hóa Android host**: Mở Termux / ADB root shell và chạy:
   ```sh
   su -c "curl -fsSL https://raw.githubusercontent.com/diepkhoa/s20u-z3q-kernel/main/scripts/setup_autostart.sh | sh"
   ```
3. **Cài container Linux & stack AI/Docker**:
   - Dùng `Droidspaces` tạo container Debian (`AI-local-node`), cài Docker, NetBird và Ollama.
   - Chép [`scripts/lxc/ollama-override.conf`](scripts/lxc/ollama-override.conf) vào `/etc/systemd/system/ollama.service.d/override.conf`, [`scripts/lxc/android-sh`](scripts/lxc/android-sh) và [`scripts/lxc/s20u-cpu-cap`](scripts/lxc/s20u-cpu-cap) vào `/usr/local/bin/`.
4. **Chuyển sang Headless 24/7**: Chỉnh `HEADLESS_STOP=1`, `HEADLESS_STOP_MEDIA=1`, `CONTAINER_UDP_FORWARD` và tên container (`DROIDSPACES_CONTAINER`) trong `/data/adb/s20u_server.conf`.
