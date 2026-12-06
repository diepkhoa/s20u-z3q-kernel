# Samsung Galaxy S20 Ultra (`SM-G988N` / `z3q`) — Headless AI Monitor & Docker Kernel

Biến chiếc Samsung Galaxy S20 Ultra 5G (Snapdragon 865, 12 GB RAM, Android 13 / One UI 5.1 — ví dụ máy hỏng màn hình) thành một **node Linux/Docker chạy ngầm 24/7 siêu tiết kiệm điện**:

- **System-1 Local AI & Always-On Monitor**: Chạy công cụ monitor nội bộ luôn bật và các tác nhân lọc log / phân loại sự kiện cục bộ (như JEV hoặc LLM nhỏ) ngay trên máy ở tầng **System 1**, chỉ đẩy các ca cần suy luận sâu sang mô hình AI đám mây (**System 2**) giúp **giảm mạnh lượng token tiêu thụ** mà vẫn giám sát hệ thống liên tục 24/7.
- **Native Container (không VM)**: Chạy trực tiếp LXC (Debian 13 via [Droidspaces](https://github.com/ravindu644/Droidspaces-OSS)) + Docker (`overlay2`) + NetBird Mesh VPN trên cùng nhân Linux `4.19.113-diepkhoa`.

<p align="center">
  <img src="assets/s20u-kernel-info.jpg" width="320" alt="Samsung Galaxy S20 Ultra SM-G988N Kernel 4.19.113-diepkhoa" />
</p>

---

## Tính năng chính

### 1. Kernel `4.19.113-diepkhoa` (Build qua GitHub Actions CI)
- Dựa trên cây nhân hợp nhất `GoRhanHee/kernel_samsung_sm8250` (`x1q` + `z3q_kor_singlex_defconfig`) kèm `KernelSU-Next` + `SuSFS` và đóng gói chuẩn firmware `G988NKSS8IYC2` bằng `AIK_z3q --original` + `dtbo.img`.
- Kích hoạt đầy đủ các tính năng cho Docker/LXC trong [`config/docker.config`](config/docker.config):
  - Namespaces (`UTS`, `IPC`, `USER`, `PID`, `NET`, `MOUNT`) & Cgroups (`CPU`, `CPUACCT`, `DEVICES`, `FREEZER`, `CPUSETS`, `MEMCG` + swap).
  - `OverlayFS` (`overlay2`), `Bridge` + `Bridge Netfilter`, `VETH`, `VXLAN`, `IPVS`, `xt_comment`, `REDIRECT`, `SYSVIPC`.
  - Driver USB-to-LAN (`RTL8152/RTL8153`, `AX88179`).

### 2. Vận hành Headless 24/7 & Bảo vệ pin
Tự động cấu hình qua [`scripts/setup_autostart.sh`](scripts/setup_autostart.sh) và [`scripts/s20u_charge_limit.sh`](scripts/s20u_charge_limit.sh):
- **Giới hạn mức sạc (`CHARGE_LIMIT=80`)**: Giữ pin ở ngưỡng an toàn (mặc định 80%) khi cắm nguồn 24/7 bằng `batt_full_capacity` / `batt_slate_mode` và tắt sạc nhanh.
- **Safe Headless UI (`HEADLESS_STOP=1`)**: Tắt tầng Android UI (`surfaceflinger`, `zygote`, `zygote_secondary`) để thu hồi RAM & giảm nhiệt nền cho Docker/AI, nhưng **giữ nguyên `netd` và `adbd`** để mạng & ADB hoạt động ổn định.
- **Tự hồi phục mạng & điều khiển từ xa**: Tích hợp watchdog tự bật tạm `zygote` nếu mất kết nối mạng, hỗ trợ ADB qua TCP/IP (cổng `5555`) để dùng `scrcpy` không dây hoặc điều khiển Android host bằng CLI ngay từ bên trong container.

---

## Cấu trúc chính

| Đường dẫn | Vai trò |
| :--- | :--- |
| [`build_local.sh`](build_local.sh) | Script build kernel + đóng gói `boot_docker.tar` chuẩn Odin |
| [`config/docker.config`](config/docker.config) | Fragment Kconfig cho Docker/LXC + `CONFIG_LOCALVERSION="-diepkhoa"` |
| [`.github/workflows/build.yml`](.github/workflows/build.yml) | Workflow CI build tự động trên `ubuntu-22.04` & tạo GitHub Release |
| [`scripts/setup_autostart.sh`](scripts/setup_autostart.sh) | Cài đặt `/data/adb/service.d/s20u_server_boot.sh` & `/data/adb/s20u_server.conf` |
| [`scripts/s20u_charge_limit.sh`](scripts/s20u_charge_limit.sh) | Script giới hạn sạc pin & kiểm tra trạng thái nguồn |

---

## Cài đặt nhanh

1. **Nạp Kernel qua Odin**: Tải `boot_docker.tar` tại mục **Releases**, nạp vào slot **AP** cùng `vbmeta_disabled.tar` (nếu cần tắt AVB lần đầu) ở Download Mode.
2. **Cấp quyền Root & cài tự động hóa**: Mở Termux / ADB root shell và chạy:
   ```sh
   su -c "curl -fsSL https://raw.githubusercontent.com/diepkhoa/s20u-z3q-kernel/main/scripts/setup_autostart.sh | sh"
   ```
3. **Cài container Linux & stack monitor**: Dùng `Droidspaces` tạo container (Debian/Ubuntu), cài Docker, NetBird và chạy node AI System 1 / monitor (JEV, Ollama, dịch vụ lọc log).
4. **Chuyển sang Headless 24/7**: Chỉnh `HEADLESS_STOP=1` và đúng tên container (`DROIDSPACES_CONTAINER`) trong `/data/adb/s20u_server.conf`.
