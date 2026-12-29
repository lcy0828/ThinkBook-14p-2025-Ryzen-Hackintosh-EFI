# 更新日志与里程碑（Changelog）

## `v1.2.0-exitbs47` (2026-12-29) — 780M 驱动栈瘦身、VCN 零碎片回收与可选档位后台内存精简

本版本在不牺牲任何浏览器（Chrome / Safari / Edge / Arc）或用户 App 满血 780M 硬件加速的前提下，大幅压低联动内存（Wired Memory）与后台常驻占用：

- **方案 A：780M 用户态与 VCN 编解码内存深度瘦身（`ThinkBook-14p-2025-ExitBS47-Overlay-v1.2.0.tar.gz`）**
  1. **根治 VCN 硬件编解码 `99%` 堆碎片囤积 (`libphxvcnvt.dylib` `825DBD09`)**：`phxvcnvt_encoder.mm` 每帧复用 `Annex-B` 与 `AVCC/HVCC` 转换缓冲（消除每秒百余次 `MALLOC_MEDIUM` 分配抖动），并在编解码会话关闭、释放 `>= 1 MiB` 暂存阴影缓冲及每 512 帧时自动触发 `malloc_zone_pressure_relief(NULL, 0)` 归还空闲物理页；实机 `VTEncoderXPCService` 占用从 **`628.5 MiB` 直降至 `31.0 MiB`**。
  2. **调优 `nvrm610.conf` 表面联动缓存甜点**：`WindowServer` 表面驻留配额从 `640 MB / 160 项 / 15s` 收紧至 **`288 MB / 80 项 / 3s`**（普通进程收紧至 `64 MB / 16 项 / 250ms`），双屏可见窗口 100% 覆盖零掉帧，已关闭/切走窗口 3 秒自动解除 Wired 页锁定，开机 `debug.phx_mem_bytes` 从 **`2.27 GB` 降至 `0.73 GB`**，`WindowServer` 从 `1.41 GB` 降至 `1.05 GB`。
  3. **精准隔离零渲染纯系统后台守护**：仅将 `systemmigrationd`、`SafeEjectGPUService`、`MTLAssetUpgraderD` 等零 3D 需求的系统辅助守护加入 `nvmtl-deny-extra.txt` 避免初始化 Vulkan+NIR 着色器编译器堆（`loginwindow` 从 `301 MB` 降至 `25 MB`）；所有浏览器、聊天办公软件与 `iconservicesagent` 100% 保持硬加速。
- **方案 B：新增可交互 / 可一键还原的黑苹果后台精简脚本 (`post-install/optimize-macos-memory.sh`)**
  - 支持交互菜单与命令行参数，用户可自由选择是否关闭 Siri 与 HomeKit：
    - `--safe`（标准安全模式）：停用后台照片/视频 AI 扫描 (`mediaanalysisd`/`photoanalysisd`)、黑苹果无效的 Apple Intelligence / Biome / Trial 实验框架、遥测分析与常驻崩溃上报，并关闭非 macOS 分区（Windows NTFS / ExFAT）重复 Spotlight 索引，**保留 Siri、HomeKit、通知中心、iCloud、隔空投送与蓝牙音频**；
    - `--with-siri-homekit`（极致省内存模式）：额外停用 Siri 语音助手全家桶与 HomeKit (`homed`)；
    - `--restore` / `--status`：免 sudo 查看实时状态，或随时一键完整恢复 macOS 原厂默认服务。
  - **实机开机验收**：总联动内存（含 BIOS 4G 专用显存）从 `9.64 GiB` 降至 **`7.43 GiB`**（扣除 4G 显存后真实内核联动仅 **`3.43 GiB`**），10 个无效苹果后台大户全部降至 `0 MiB`。

## `v1.1.0-exitbs46` (2026-12-29) — 内核级低延迟核显帧率优化

本版本聚焦消除长时间高负载使用下的间歇性掉帧与 `WindowServer` 抢锁卡顿，**100% 兼容 `v1.0.0-exitbs45` 的用户态覆盖包与 `config.plist`**（老用户仅需替换 `EFI/OC/Kexts/PhxBringup.kext` 并执行 `sudo touch /Users/Shared/gpu/phxvsync-on` 后重启即可原地升级）：

- **内核驱动 `PhxBringup.kext` (`1C7BBE30-0E20-33C2-A5CA-7F6C3364C31B`, build 36) 4 项底层优化**：
  1. **UMA 显存分配器扩容与算法重构 (`PhxUmaPool`)**：上限槽位从 `2,048` 扩容至 **`8,192`**，将全局 `umaLock_` 下的 `O(N²)` 无序扫描改为 `O(1)` 空闲栈 + 有序区间 `O(N)` 首适配 + `O(log N)` 二分释放 + `O(1)` 增量 `stats()`，彻底消除活跃槽位突破 2,048 后大量回退慢速系统内存（GTT）的问题；
  2. **64 字节展开清零 + Zen 4 `CLFLUSHOPT` 流水线刷缓存**：消除 `-fno-builtin -Os` 编译下 `UmaPool::zeroRange()` 的逐字节循环与串行 `clflush` 停顿，改为 8×`uint64_t` 宽清零并通过 CPUID Leaf 7 动态启用 `clflushopt`；
  3. **2 MiB 叶子页表批量 GPUVM 映射/解除 + `mapUma()` 单锁解析**：消除每 4 KiB 页重复 4 级页表遍历、单次纹理上千次 `umaLock_` 争抢以及同缓存行 8× 冗余 `clflush + mfence`，大幅缩短全局 `gpuLock_` 持有时长；
  4. **合成器专属硬件 VMID 锁定 (`VmidLender::pinCtx`)**：为 `WindowServer` (`PHX_CTX_ROLE_COMPOSITOR`) 永久锁定 1 个硬件 VMID，杜绝 60+ 后台 Metal 客户端通过 LRU 抢占踢出合成器页表导致 TLB 抖动。
- **分屏独立 VSync 默认持久化**：`post-install/install-macos-gpu-stack.sh` 默认创建 `/Users/Shared/gpu/phxvsync-on`，重启自动保持 `debug.nvaccel_iop_vsync=1`（配合双屏独立 VBL，内屏 60 Hz 消除零拷贝撞锁、外屏依然满血 120 Hz）。
- **连续 14h49m 实机验收对比（ExitBS-45 → ExitBS-46）**：
  - UMA 显存降级 (`debug.phx_uma_vram_fallbacks`)：`23,583` 次 → **`0` 次**（111,148 次分配、2,146 活跃槽位）；
  - GPU 等待超时 (`debug.phx_wait_timeouts`)：`24,776` 次 → **`347` 次（-98.6%）**；
  - `256×256` Private 纹理分配：`0.63 ms` → **`0.28 ms`（2.25× 提速）**；`1024×1024` (4 MiB)：`2.30 ms` → **`1.53 ms`（峰值 -36%）**；
  - `1920×1080` RenderPass Clear (N=60)：峰值 `19.12 ms` → **`avg 0.54 ms / max 5.10 ms`，`> 8.3 ms` 尖刺 = `0` 次**；
  - VSync 节拍：`86,966` 次等待中 **`0` 次迟到**，全部硬件故障计数为 `0`。

## `v1.0.0-exitbs45` (2026-12-28) — 首个社区正式发行版

### 核心特性与深度修复一览

- **Radeon 780M (`gfx1103`) 图形与显存栈 (`ExitBS-45`, 基于 NullArc `v0.14.0` + `main PR #277/#278/#283`)**
  - **4 GB UMA 显存堆完整解锁 (`ITEM268`)**：修复 `libvulkan_radeon.dylib` `_acd_info_memory` 中遗留 Navi48 `reserved[3]&1` 预算位误裁，实机释放 **`4565.34 MiB` `DEVICE_LOCAL` VRAM + `2282.66 MiB` GTT（提升 3.34×）**。
  - **内核驱动 `PhxBringup.kext` (`F82F3F46`, build 36)**：
    - 合入上游 `v0.14.0` 单客户端 `1 GiB vis / 3 GiB hi` 显存池扩容、12 KiB 静态内核环形日志、9 项 SMU13 STT 温控/功耗遥测、33 项挂死诊断与页表优雅拒绝计数；
    - 集成 **MES11 / MMIO 单队列硬件复位**（故障上下文秒级隔离，100% 保活 `WindowServer` 桌面）；
    - 集成 **GCVM L2 保护页错误零页重定向**（`0x3ffffffc`，对齐 Linux `amdgpu` 生产策略，杜绝单个异常应用冻死 GPU）；
    - 保留外接屏 DMUB 3 参数 `writeReg(..., noReadback)` 与 SMU 最低频硬护栏。
  - **Metal 3 用户态 `NVMTLDriver` (`23B70063`) + Wave 18A `libnullarc_air_nir.dylib`**：
    - 根治 Google Maps 3D / WebGL2 触发 `VMID` 零地址缺页：Sub-pass A 精准还原 ANGLE Metal 局部结构体包装的 `0ULL` 采样器数组至真实 `MTLSamplerState`，Sub-pass B 为直接 `OpConvertUToPtr(PSB) -> OpLoad` 注入 `>= 0x10000ULL` 零页护栏；
    - **全系浏览器（Chrome / Edge / Arc / Brave / Safari）默认 100% 满血 780M 硬加速，零用户手动参数**；
    - 集成 WindowServer 有界表面缓存（`640 MiB / 160 条 / 15s`）+ 私有 2D 纹理复用池（稳态 93.8% 命中）+ 消除热路径 `getenv()` 锁风暴。
  - **VCN 4.0.2 硬件编解码 (`PR #277/#278/#283`)**：修复非对齐分辨率（如 `1728×1080`）行跨距/Padding、HEVC 变换深度、关键帧刷新，静态注册 H.264/HEVC 硬件编码插件并固化 `IOGVACodec="PhxVCN"`（Skydive / LLRC 低延迟硬编实测 5/5 PASS）。
- **显示、热插拔与背光 (`ExitBS-35` / `ExitBS-36` / `Brightness-Sync`)**
  - 内屏 `3072×1920` 2x HiDPI 异步硬件零拷贝（含 `HUBP_UNDERFLOW_CLEAR` 清理与 fail-closed 自愈）、125 Hz Quad Ease-Out 丝滑背光渐变 + 登录界面/桌面亮度自动记忆；
  - 原生双屏驱动（`phxfb2=1`）+ 外接屏 Head 1 独立硬件光标 + **热插拔零拷贝防卡死护栏 (`zc_pause / zc_resume`)** + 按 EDID 自适应分辨率/刷新率（会议室/投影仪即插即用）；
  - 根治 3 处开机启动竞态（`NMXAccel` `MetalPluginName` 300ms 竞态、`PhxAMDFB` M2 二次复核、`hdmid` `phxfb_hold` 等待）与关机 `SIGTERM` 秒退。
- **网络、无线、蓝牙与 AirDrop (`ExitBS-29` / `ExitBS-32` / `ExitBS-42`)**
  - **有线网卡防死机补丁 (`ExitBS-29`)**：针对 `_fq_codel_dq` 注入 24 字节补丁，在 AMD Zen 4 跨核纳秒级 TSC 微差时将 `qdelay` 安全钳位为 `0`，彻底根治 `classq_fq_codel.c:1127` 发包 Panic；
  - **Wi-Fi & AirDrop (`ExitBS-42`)**：`AirPort_RTW89 v0.8.5` + `OwlyAirLinkBridge` + `BroadTek`，CN 环境 5 GHz Ch 149 防漂移秒搜 + AWDL 单播升级 802.11n 2×2 HT MCS 15 (144.4 Mbps)；
  - **蓝牙与 AirPods 音频 (`ExitBS-32`)**：`RealtekBluetoothFirmware` (`0BDA:B853`) + `BTClockFix` 26.7.4 单页精准版，彻底修复 AirPods Pro 等蓝牙耳机“已连接无声音”。
- **音频、电源、ACPI 与虚拟化 (`ExitBS-18` ~ `ExitBS-31`)**
  - `SimpleHDA v1.0.3` (`shdaid=13`) 驱动 Realtek ALC287 内置扬声器；
  - `SSDT-TB-CPUR-FIX.aml` 解决 Zen 4 早期内核 `IOPlatformInterruptController` 死锁；
  - `SSDT-ALIB-DARWIN.aml` + `OemTableId=AmdTable` 精确补丁修复电池充电闪电图标与 ACPI 报错，且双系统 Windows 安全；
  - `SMCPhxSensor v1.2.1` 21VR 安全专版（默认关闭触发本机 `AE_AML_BUFFER_LIMIT` 的风扇 WMI 轮询，0 报错）；
  - `AMDHV v0.7.3` 激活 16/16 核原生 AMD-V / SVM `Hypervisor.framework`，支持原生 Kiri / Docker / Linux VM 秒起。

## 已知硬件/平台边界

- **内置阵列数字麦**：挂在 AMD ACP 6.3 (`1022:15e2 rev 0x63`) 上，目前开源 `AMDMicrophone` 暂未支持 `rev 0x63`，语音通话建议使用蓝牙耳机或 USB 麦克风；
- **内屏物理刷新率**：联想 UEFI GOP 开机以 `60 Hz` 点亮 eDP，macOS 沿用 GOP 时序故内屏固定 `60 Hz`；外接 HDMI / USB-C DP 显示器可独立运行 `120 Hz` 或 `4K@60Hz`；
- **睡眠**：不支持 S3/S0ix 深度休眠，已配置合盖/闲置仅息屏不睡死。
