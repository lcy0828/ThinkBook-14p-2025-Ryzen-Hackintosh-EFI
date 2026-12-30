# ThinkBook 14+ 2025 锐龙版 (21VR) · macOS Tahoe 26.7.4 OpenCore EFI

[English README](README_EN.md) | [BIOS 与安装指南](docs/BIOS_AND_INSTALL.md) | [更新日志](docs/CHANGELOG.md) | [第三方组件致谢](THIRD_PARTY_NOTICES.md)

适用于 **联想 ThinkBook 14 G8+ AHP (2025 锐龙版 · 机型代码 `21VR`)** 的 **macOS Tahoe `26.7.4 (25G429)`** 完整满血黑苹果引导与核显加速方案（OpenCore `1.0.8` · **ExitBS-54 双屏 120 Hz + 跨屏零崩溃 + 双平面视频零泄漏 + 内存弹性基线**）。

经过长时间实机日常主力验证（持续稳定运行 0 崩溃、0 GPU 挂死、0 UMA 显存降级、0 Swap 极致省内存），已完整实现 **内屏原生 `3072×1920 @ 120.00 Hz`（4×HBR3 8.10 Gbps 单管道 GPUVM 零欠载/零黑线 + 120/60 Hz 原生 DRR 刷新率切换 + `CVDisplayLink` 晶振硬锁）+ 外接屏 120 Hz 原生双屏热插拔防卡死、Radeon 780M Metal 3 满血硬件加速、4.5 GB 显存堆完整解锁、XNU 内存压力瞬时联动 + 后台进程闲置锁页自休眠自动归零 + 核显零反向换页、低延迟内核 UMA/GPUVM/合成器 VMID 锁定、PhxAccel 64MB 共享物理池（立省 ~960MB 联动内存）、DCN 3.1.4 硬件扫描线 PLL 锁相异步零拷贝、全系浏览器与 Electron/Dawn 应用防死锁通用异步加速、VCN 编解码零碎片自动回收、可选档位后台内存精简与同款 4K 静态壁纸提取、VCN 4.0.2 硬编解、Wi-Fi + AirDrop 秒搜、蓝牙 + AirPods 音频、内置扬声器、原生 AMD-V 虚拟化 / Docker**。

> **安全提示**：本仓库 `EFI/OC/config.plist` 已彻底脱敏（清空所有三码与 MAC 地址）。安装前请务必使用 [GenSMBIOS](https://github.com/corpnewt/GenSMBIOS) 生成属于你自己的 `MacBookPro16,1` 序列号、MLB、SystemUUID 与 ROM！

---

## 一、实测硬件配置

| 组件 | 型号 / 规格 | 驱动状态 |
| --- | --- | --- |
| **机型 / BIOS** | Lenovo ThinkBook 14+ 2025 (`21VR`) / `TDCN24WW` | 32G 机型建议 **UMA = 4 GB**（若不玩重度 3D 游戏想多留 2G 系统内存可选 `2 GB`；16G 机型建议 `2 GB`） |
| **处理器** | AMD Ryzen 7 H 255 (`Zen 4`, 8C/16T, AVX-512) | 满血 54 W 功耗墙 + 全核 4.64 GHz |
| **核显** | AMD Radeon 780M (`1002:1900`, `gfx1103`, 12 CU) | **NullArc `v0.14.0` ExitBS-54** · Metal 3 + **4565 MiB 显存堆解锁** + 双平面视频 `IOSurface` 零泄漏 + 90s 观察窗正常关机防误杀 + Mach VM 跨屏 `Shmem` 零崩溃保活 + XNU 内存压力弹性 + 64MB 共享池 + DCN 硬件扫描线 PLL + 内屏 120Hz/DRR 零黑线 |
| **内存** | 32 GB Samsung LPDDR5X-7500 | 满速 `7500 MT/s` (`memclk=937 MHz`) |
| **固态硬盘** | UMIS 1 TB NVMe (PCIe 4.0 x4) | `NVMeFix` + TRIM · 实测无缓存读 `6.89 GB/s` / 写 `4.49 GB/s` |
| **内屏** | 14.5" `3072×1920` 120Hz eDP (`MNE507ZA2-4`) | **原生 `3072×1920 @ 120.00 Hz`（2x HiDPI `1536×960`，4×HBR3 单管道 + 120/60 Hz 原生 DRR 切换）** · DCN 硬件 PLL 零拖影异步零拷贝 + 125 Hz 丝滑背光 + 登录界面亮度记忆 |
| **外接显示** | HDMI / USB-C DP | **原生双屏 (`phxfb2=1`)** + Head 1 硬件光标 + 120 Hz + 热插拔护栏 + 按 EDID 自适应 |
| **有线网卡** | Realtek RTL8111/8168 (`10EC:8168`) | `RealtekRTL8111` + `_fq_codel_dq` 跨核 TSC 防死机补丁 |
| **无线网卡** | Realtek RTL8852BE-VD (`10EC:B852`) | `AirPort_RTW89 v0.8.5` + `OwlyAirLinkBridge` + `BroadTek`（**支持 Wi-Fi + AirDrop 双向秒搜**） |
| **蓝牙** | Realtek USB Bluetooth (`0BDA:B853`) | `RealtekBluetoothFirmware` + `BlueToolFixup` + **`BTClockFix` 26.7.4 版（AirPods/耳机正常出声）** |
| **音频** | Realtek ALC287 | `SimpleHDA v1.0.3` (`shdaid=13`)，内置扬声器正常 |
| **触控板 / 键盘** | Synaptics `SYNA2BA6` (I2C) + PS/2 键盘 | `VoodooI2C` + `VoodooPS2` + `BrightnessKeys`（支持多指手势与 Fn+F5/F6 亮度键） |
| **电池与传感器** | 电池电量 + 充电状态 + 功耗/温度 | `ECEnabler` + `SMCBatteryManager` + `SSDT-ALIB-DARWIN` + `SMCPhxSensor v1.2.1` 安全版 |
| **虚拟化 / 容器** | AMD-V / SVM (`Hypervisor.framework`) | `AMDHV v0.7.3`（16/16 核全通，支持 Kiri / Docker 原生 `linux/amd64` 秒起） |

---

## 二、功能支持矩阵

| 功能 | 状态 | 说明 |
| --- | :---: | --- |
| **Radeon 780M Metal 3 硬件加速** | ✅ | 4565 MiB `DEVICE_LOCAL` + 2282 MiB GTT，8192 UMA 槽位 / CLFLUSHOPT / 合成器 VMID 锁定，MES11 单队列自愈 + GCVM L2 零页保护 |
| **全系浏览器 & Electron/Dawn 硬加速** | ✅ | Chrome / Edge / Arc / Safari 及 Electron 44+ (`Antigravity` / VS Code / Motty 等) 默认 100% 满血无死锁异步加速，零手动参数 |
| **内屏 3K 120 Hz + DRR & 丝滑背光** | ✅ | **突破 UEFI GOP 60 Hz 限制！开机直出原生 `3072×1920 @ 120.00 Hz`（`4×HBR3`, `1536×960 HiDPI`）+ 系统设置 `120/60 Hz` 原生 DRR 切换**，DCN 3.1.4 硬件扫描线 PLL 锁相（0 拖影、0 欠载、`CVDisplayLink` 120.00 Hz 晶振硬锁），125 Hz 丝滑背光渐变 + 亮度记忆 |
| **外接显示器 120 Hz / 会议室热插拔** | ✅ | 热插拔零拷贝护栏防卡死，支持 4K 超采样 HiDPI + 120 Hz，按 EDID 自动匹配原生最佳分辨率/刷新率 |
| **VCN 4.0.2 硬件视频编解码** | ✅ | H.264 / HEVC / Main10 / Skydive LLRC 低延迟硬编（含 `PR #283` 静态插件与非对齐分辨率修复） |
| **Wi-Fi + AirDrop 隔空投送** | ✅ | CN 环境 5 GHz Ch 149 防漂移双向秒搜，AWDL 单播 144.4 Mbps |
| **蓝牙 + AirPods Pro 音频** | ✅ | `BTClockFix` 26.7.4 单页精准修复，蓝牙耳机连接即出声 |
| **AMD-V 原生虚拟化与 Docker** | ✅ | `kern.hv_support=1`，搭配 [Kiri](https://github.com/libracoder/kiri) 运行原生 Linux VM/容器 |
| **电池电量 / 充电图标 / 功耗温控** | ✅ | 0 ACPI 报错，SMU13 实时功耗与温度遥测 |
| **内置阵列数字麦克风** | ❌ | 挂在 AMD ACP 6.3 (`1022:15e2 rev 0x63`)，目前开源驱动暂不支持；请使用蓝牙/USB 麦 |
| **S3 / S0ix 深度休眠** | ❌ | AMD 核显黑苹果不支持深度睡眠；已固化防睡死电源策略（合盖/闲置仅息屏） |

---

## 三、实机性能基准（macOS Tahoe 26.7.4 实测）

与同机型原生 Windows 11 相比，**生产力底座（CPU / 内存 / SSD / 显存带宽）损耗仅 `0% ~ 5%`**：

| 测试项 | 实测成绩 | 备注 |
| --- | --- | --- |
| **CPU 真实加速频率** | 全物理核 `4.64 GHz` / 16T `4.15 GHz` | 封装稳拉 `54.3 W`（`81.5°C` 无降频） |
| **CPU AVX-512 浮点** | FP64 **`568.4 GFLOPS`** / FP32 **`1.13 TFLOPS`** | 16 线程，AVX-512 完整可用 |
| **OpenSSL 加解密 (16T)** | SHA-256 **`28.96 GB/s`** / AES-256-GCM **`36.94 GB/s`** | SHA-NI + VAES 满血 |
| **LPDDR5X-7500 内存带宽** | CPU 拷 **`62.57 GB/s`** / GPU 显存拷 **`78.13 GB/s`** | 约 Windows 原生带宽的 95% |
| **NVMe 硬盘（`F_NOCACHE=1` 真实无缓存）** | 顺序读 **`6,885 MB/s`** / 写 **`4,488 MB/s`** / 4K QD1 读 **`80.2 MB/s`** | 几乎跑满 PCIe 4.0 x4 物理上限 |
| **780M Metal 3 FP32 算力** | **`2.81 TFLOPS`** | 压测全程 `0` 挂死、`0` 缺页 |
| **VCN 4.0.2 1080p 硬编** | H.264 `13.9 ms` / HEVC `16.1 ms` / LLRC `12.2 ms`（5 帧） | 单帧 ~2.4–3.2 ms |

---

## 四、快速开始（两步满血）

### 第一步：准备 BIOS 与 EFI
1. 按 [docs/BIOS_AND_INSTALL.md](docs/BIOS_AND_INSTALL.md) 调整 BIOS（**强烈建议将 `UMA Frame Buffer Size` 设为 `4 GB`，关闭 Secure Boot，开启 AMD SVM**）。
2. 从本仓库或 [Releases](https://github.com/lcy0828/ThinkBook-14p-2025-Ryzen-Hackintosh-EFI/releases) 下载 `EFI`。
3. 使用 [GenSMBIOS](https://github.com/corpnewt/GenSMBIOS) 生成一套新的 **`MacBookPro16,1`** 三码，填入 `EFI/OC/config.plist` 的 `PlatformInfo -> Generic`。
4. 引导安装并进入 macOS Tahoe `26.7.4` 桌面。

### 第二步：一键部署 780M 核显加速、双屏与系统服务
进入 macOS 桌面后，在终端运行：

```bash
git clone https://github.com/lcy0828/ThinkBook-14p-2025-Ryzen-Hackintosh-EFI.git
cd ThinkBook-14p-2025-Ryzen-Hackintosh-EFI
sudo bash post-install/install-macos-gpu-stack.sh
```

脚本会自动下载并校验官方 `NullArc v0.7.0 / v0.14.0` 与本仓库 Release 的 `ExitBS-54` 定制覆盖包，完成 AuxKC 重建、`NMTrustList` 全量 CDHash 签名白名单合并、内屏原生 `3072×1920 @ 120.00 Hz`（`4×HBR3` 单管道 GPUVM 零黑线 + `120/60 Hz` DRR + `CVDisplayLink` 晶振硬锁）、`PhxAccel` 64MB 共享物理池与 DCN 硬件扫描线 PLL 锁相（双屏 120 Hz 零拖影零拷贝）、`NVMTLDriver` 双平面视频 `IOSurface` 自锁环回收 + 跨屏 Dock `Shmem` 私有 Mach VM 页表别名保活 + XNU 内存压力联动 + 后台进程闲置锁页自休眠归零 + 核显零反向换页、`phxboot.sh` 90s 开机观察窗正常关机/重启防误杀、Electron/Dawn 防死锁与全应用通用异步 (`app * relaxed`)、VCN 编解码零碎片自动回收、双屏守护与亮度记忆部署，并在末尾提供**可选的后台内存精简与同款 4K 静态壁纸转换档位**（可自由选择是否保留 Siri/HomeKit 与动态航拍壁纸，也可后续随时运行 `sudo bash post-install/optimize-macos-memory.sh` 切换或 `--restore` 一键还原）。**完成后重启一次 macOS 即可享受完整双屏 120 Hz 满血环境！**

*(更多离线部署参数、应急开关 `phxboot-off`、外接屏自定义刷新率 `modes.map` 说明，见 [post-install/README.md](post-install/README.md)。)*

---

## 五、致谢

本项目站在开源黑苹果社区众多优秀项目的肩膀上，特别是 **[AgnoyZ/nullarc](https://github.com/AgnoyZ/nullarc)**、**[Acidanthera / OpenCorePkg](https://github.com/acidanthera/OpenCorePkg)**、**[AMD_Vanilla](https://github.com/AMD-OSX/AMD_Vanilla)**、**[AirPort_RTW89](https://github.com/FranciumOS-org/AirPort_RTW89)**、**[SimpleHDA](https://github.com/laobamac/SimpleHDA)**、**[AMDHV](https://github.com/nofendian17/amdhv)**、**[BTClockFix](https://github.com/hainanSheep/BTClockFix)** 等。完整列表与许可证归属请查看 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
