# ThinkBook 14+ 2025 Ryzen Edition (21VR) · macOS Tahoe 26.7.4 OpenCore EFI

[中文说明](README.md) | [BIOS & Install Guide (ZH)](docs/BIOS_AND_INSTALL.md) | [Changelog (ZH)](docs/CHANGELOG.md) | [Third-Party Notices](THIRD_PARTY_NOTICES.md)

Complete OpenCore `1.0.8` EFI and post-install graphics stack (**ExitBS-54 Dual-120Hz, Biplanar Video Leak Fix, Clean-Shutdown Guard, Cross-Display Shmem Stability & Memory-Elasticity Baseline**) for the **Lenovo ThinkBook 14 G8+ AHP (2025 Ryzen Edition, Model `21VR`)** running **macOS Tahoe `26.7.4 (25G429)`**.

Battle-tested as a daily driver (zero GPU hangs, zero crashes, zero UMA VRAM fallbacks, zero swap), featuring **native built-in `3072×1920 @ 120.00 Hz` (4×HBR3 8.10 Gbps single-pipe GPUVM DML 3.1.4 zero-underflow + native `120/60 Hz` DRR switching + crystal-locked `CVDisplayLink`) + external `120 Hz` dual-display hotplug guard, AMD Radeon 780M Metal 3 full hardware acceleration, 4.5 GB UMA VRAM heap unlock, XNU memory-pressure elasticity + self-quiescing idle wired-page reaper + APU zero-reverse-paging (`NVMTL_NO_RES2=1`), low-latency kernel UMA/GPUVM/compositor-VMID pinning, PhxAccel 64 MB shared physical pool (~960 MB wired RAM saved), DCN 3.1.4 hardware OTG scanline PLL async zero-copy, Dawn/Electron 44+ deadlock-free universal async Metal sync, VCN zero-fragmentation heap relief, user-selectable macOS background memory & 1:1 4K static Tahoe wallpaper optimizer, VCN 4.0.2 hardware video encode/decode, Wi-Fi + AirDrop, Bluetooth + AirPods audio, built-in speakers, and native AMD-V virtualization (Docker / Linux VMs)**.

> **Important Security Notice**: All SMBIOS identifiers (`SystemSerialNumber`, `MLB`, `SystemUUID`, `ROM`) in `EFI/OC/config.plist` have been replaced with placeholders. You **must** generate your own `MacBookPro16,1` SMBIOS using [GenSMBIOS](https://github.com/corpnewt/GenSMBIOS) before booting or signing in to iCloud/Apple services.

---

## Hardware Configuration

| Component | Hardware | Status |
| --- | --- | --- |
| **Model / BIOS** | Lenovo ThinkBook 14+ 2025 (`21VR`) / `TDCN24WW` | **UMA = `4 GB`** recommended for 32 GB RAM (`2 GB` optional for +2 GB extra macOS RAM; `2 GB` for 16 GB RAM) |
| **CPU** | AMD Ryzen 7 H 255 (Zen 4, 8C/16T, AVX-512) | Full 54 W sustained TDP, 4.64 GHz all-core boost |
| **iGPU** | AMD Radeon 780M (`1002:1900`, `gfx1103`, 12 CU) | **NullArc `v0.14.0` + ExitBS-54** · Metal 3 + **4565 MiB VRAM heap** + biplanar video `IOSurface` keep leak fix + `phxboot` 90s clean-shutdown `SIGTERM` guard + Mach VM `Shmem` alias crash guard + XNU memory-pressure elasticity + 64 MB shared pool + DCN OTG scanline PLL + built-in 120 Hz/DRR |
| **RAM** | 32 GB Samsung LPDDR5X-7500 | Full `7500 MT/s` (`memclk=937 MHz`) |
| **NVMe SSD** | UMIS 1 TB PCIe 4.0 x4 | `NVMeFix` + TRIM · `6.89 GB/s` uncached read, `4.49 GB/s` write |
| **Internal Panel** | 14.5" `3072×1920` 120Hz eDP (`MNE507ZA2-4`) | **Native `3072×1920 @ 120.00 Hz` (2x HiDPI `1536×960`, 4×HBR3 single-pipe + native `120/60 Hz` DRR)**, DCN hardware OTG PLL zero-ghosting async zero-copy, crystal-locked `CVDisplayLink`, 125 Hz smooth PWM backlight, LoginWindow brightness persistence |
| **External Display** | HDMI / USB-C DP | Native dual display (`phxfb2=1`), Head 1 HW cursor, 120 Hz, hotplug ZC guard, EDID auto-mode |
| **Ethernet** | Realtek RTL8111/8168 (`10EC:8168`) | `RealtekRTL8111` + `_fq_codel_dq` cross-core TSC clamp patch (fixes Zen 4 network panic) |
| **Wi-Fi & AirDrop** | Realtek RTL8852BE-VD (`10EC:B852`) | `AirPort_RTW89 v0.8.5` + `OwlyAirLinkBridge` + `BroadTek` (fast bidirectional AirDrop + HT MCS 15 AWDL) |
| **Bluetooth** | Realtek USB BT (`0BDA:B853`) | `RealtekBluetoothFirmware` + `BlueToolFixup` + `BTClockFix` (26.7.4 single-page fix for AirPods/A2DP) |
| **Audio** | Realtek ALC287 | `SimpleHDA v1.0.3` (`shdaid=13`) — built-in speakers work; internal AMD ACP 6.3 digital mic (`rev 0x63`) unsupported |
| **Input** | Synaptics `SYNA2BA6` I2C Touchpad + PS/2 KB | `VoodooI2C` + `VoodooPS2` + `BrightnessKeys` |
| **Virtualization** | AMD-V / SVM (`Hypervisor.framework`) | `AMDHV v0.7.3` (16/16 cores, works with Kiri / Docker `linux/amd64`) |

---

## Real-World Benchmarks (macOS Tahoe 26.7.4)

Productivity subsystems run within **0%–5%** of native Windows 11 on the exact same machine:

- **CPU Boost & Compute**: `4.64 GHz` (8T) / `4.15 GHz` (16T) @ `54.3 W` sustained (`81.5°C`), **`568.4 GFLOPS` FP64 AVX-512**, **`1.13 TFLOPS` FP32 AVX-512**, OpenSSL `28.96 GB/s` SHA-256 & `36.94 GB/s` AES-256-GCM (16T).
- **Memory Bandwidth**: `62.57 GB/s` CPU STREAM Copy / **`78.13 GB/s` 780M Device-Local VRAM Blit Copy** (~95% of native Windows LPDDR5X-7500 bandwidth).
- **Uncached NVMe (`F_NOCACHE=1`, 2 GiB incompressible)**: **`6,885 MB/s` Seq Read (QD8)**, **`4,488 MB/s` Seq Write (QD8)**, **`80.2 MB/s` (`19.6K IOPS`) Rand 4K Read (QD1)**, **`1,148 MB/s` (`280K IOPS`) Rand 4K Read (QD16)**.
- **Radeon 780M Metal 3 & VCN 4.0.2**: **`2.81 TFLOPS` FP32 Metal compute**, 1080p H.264 / HEVC / Low-Latency RC hardware encode `5/5 PASS` (~2.4–3.2 ms/frame), **0 GPU hangs / 0 GCVM faults**.

---

## Quick Start

1. **BIOS Settings**: Disable `Secure Boot`, enable `AMD SVM`, and set `UMA Frame Buffer Size` to **`4 GB`**.
2. **Generate SMBIOS**: Download `EFI/` (or from [Releases](https://github.com/lcy0828/ThinkBook-14p-2025-Ryzen-Hackintosh-EFI/releases)) and fill in fresh `MacBookPro16,1` `SystemSerialNumber`, `MLB`, `SystemUUID`, and `ROM` in `EFI/OC/config.plist`.
3. **Install macOS Tahoe `26.7.4`**, boot to desktop, then run the one-command GPU & post-install stack:
   ```bash
   git clone https://github.com/lcy0828/ThinkBook-14p-2025-Ryzen-Hackintosh-EFI.git
   cd ThinkBook-14p-2025-Ryzen-Hackintosh-EFI
   sudo bash post-install/install-macos-gpu-stack.sh
   ```
   *(Optional: Run `sudo bash post-install/optimize-macos-memory.sh` anytime to choose between Safe background debloat, 1:1 4K Static Aerial Wallpaper conversion saving ~250 MiB decoder RAM, Extreme `--all` mode without Siri/HomeKit, or `--restore` stock macOS services & dynamic wallpaper.)*
4. **Reboot once** to activate full Radeon 780M Metal 3 acceleration, 4.5 GB VRAM heap, dual-display hotplug guard, VCN 4.0.2, and brightness persistence.

---

## Known Limitations

- **Internal Digital Microphone**: Connected via AMD ACP 6.3 (`1022:15e2 rev 0x63`), currently unsupported on macOS. Use Bluetooth or USB headsets/mics.
- **Deep Sleep (S3/S0ix)**: Unsupported on AMD iGPU Hackintosh; display-sleep-only (`pmset disablesleep 1`) is preconfigured to prevent sleep hangs.

---

## Credits

Huge thanks to **[AgnoyZ/nullarc](https://github.com/AgnoyZ/nullarc)**, **[Acidanthera](https://github.com/acidanthera)**, **[AMD_Vanilla](https://github.com/AMD-OSX/AMD_Vanilla)**, **[AirPort_RTW89](https://github.com/FranciumOS-org/AirPort_RTW89)**, **[SimpleHDA](https://github.com/laobamac/SimpleHDA)**, **[AMDHV](https://github.com/nofendian17/amdhv)**, and **[BTClockFix](https://github.com/hainanSheep/BTClockFix)**. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for details.
