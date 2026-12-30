# 更新日志与里程碑（Changelog）

## `v1.6.2-exitbs54` (2026-12-30) — 修复双平面视频帧 (`NV12 / P010`) `IOSurface` 联动内存自锁泄漏 + `phxboot.sh` 90 秒开机观察窗正常关机防误杀

本版本吸收并加固了原上游 `luuumi-dev/nullarc` 社区披露的两项边界缺陷（`#91` 与 `#92`）：

- **Metal 3 用户态驱动 `NVMTLDriver` (`B4E48A0B-08AE-3414-9A88-08EFE2CFC141`, `ExitBS-54`)**
  1. **打断多平面视频帧与多描述符变体 `IOSurface` 在 `SURF_KEEP` 中的引用计数自锁环**：VideoToolbox / 浏览器硬解播放 `NV12` (`420v`/`420f`) 或 `P010` (`x420`) 双平面视频时，同一 `IOSurfaceRef` 会在 `keep` 表中建立 `plane 0`（Y）与 `plane 1`（UV）两个根节点（各调用一次 `CFRetain`）；视频播放结束外部释放后 `CFGetRetainCount(_surf)` 恒为 `2`，导致旧版 `CFGetRetainCount(_surf) > 1` 判定两个平面互为“外部持有者”而永不进入过期淘汰或压力回收，直至顶满配额。现通过零堆分配 `nvmtl_surface_keep_internal_refs()` / `nvmtl_surface_keep_is_external()`（单平面死帧 `rc <= 1` 保持 `O(1)` 零扫描快路径；`rc > 1` 时精确比对 `keep` 表内 `_surfOwned` 持有数），同步覆盖 `nvmtl_surface_keep`、`nvmtl_surface_keep_sweep_device`（XNU 内存压力与闲置收割器）及 `nvmtl_surface_keep_reclaim_dead_shared` 三条回收路径。
- **开机核显守护脚本加固 (`post-install/scripts/phxboot.sh`)**
  1. **90 秒开机观察窗内正常关机/重启防误触 `phxboot-off`**：在创建 `/var/db/phxboot.pending` 前安装 `TERM / INT / HUP` 信号处理器，并将观察窗内轮询睡眠改为可被 `SIGTERM` 毫秒级唤醒的 `boot_sleep`；用户在开机 90 秒内正常点击重启/关机时，`launchd` 发送的 `SIGTERM` 会自动清理当次 `phxboot.pending`，且若 `M2` 已健康出帧（`nvaccel_iop_ok > 0`、零 `WindowServer` 崩溃、零零拷贝缺页）则自动续签单次消费型 NVRAM `phxfb-boot=1`；真实 GPU/内核死机或强制长按电源断电不会投递 `SIGTERM`，`100%` 保留硬件级防黑屏安全开关；
  2. **支持 `pending-PhxGPU` 开机早阶原子切换**：允许在线热预装新版 `NVMTLDriver.bundle`，于下次开机 `AuxKC` 白名单生效后、`WindowServer` 打开显卡前自动完成双路 `renamex_np(RENAME_SWAP)` 原子切换。

## `v1.6.1-exitbs53` (2026-12-30) — 根治 Dock 跨屏切换 `WindowServer` `SIGSEGV` 黑屏退回锁屏 Bug + 保留按需 `0 MB` 本地崩溃堆栈服务

本版本彻底修复了双屏（内置屏 ↔ 外接屏）来回切换 Dock 栏时，在过渡动画结束瞬间（`TerminateWindow`）偶发触发 `WindowServer` `SIGSEGV` 黑屏踢回登录界面的底层并发竞态：

- **Metal 3 用户态驱动 `NVMTLDriver` (`859A7063-BDCA-3064-A451-CC1CD75FEE45`, `ExitBS-53`)**
  1. **私有零内存开销 Mach VM 页表别名保活（`mach_vm_remap(..., copy=FALSE)`）**：Dock 跨屏过渡图层携带约 `15.87 MB` 的跨进程只读 `CA::Render::Shmem` 共享内存；当 `TerminateWindow` 在 `CA::Render::Server` 线程调用 `CA::Render::Shmem::~Shmem() -> mach_vm_deallocate` 解除原虚拟地址映射时，后台 `nvmtl.execution` 线程若正在执行 `nvmtl_buffer_sync_in` 读取原客户端指针即会触发 `EXC_BAD_ACCESS (SIGSEGV)`。`ExitBS-53` 在 `newBufferWithBytesNoCopy:` 中为客户端页建立 `NVMTLBuffer` 独占虚拟地址别名（`_hostSyncPtr`，共享同一底层 `vm_object` 物理页，**0 字节额外物理内存开销**、实时可见共享写更新），直至所有在途 GPU `MTLCommandBuffer` 执行完毕、`NVMTLBuffer -dealloc` 时才安全解除映射，同时继承 `vm_prot_t` 严禁向只读 `Shmem` 写回，并以内核态 `mach_vm_read_overwrite` 作为跨区安全兜底；
  2. **修正 `nvmtlAdvancePart` `Scheduled` 状态发布时序**：确保 `nvmtl_buffer_sync_in` 严格在 `[self nvmtlMarkScheduled]` 之前完成（与 `nvmtlSubmitAhead` 对齐），杜绝在主机拷贝完成前过早触发 `addScheduledHandler:`；
- **后台内存精简脚本升级 (`post-install/optimize-macos-memory.sh`)**：将按需唤醒、平时 `0 MB` 常驻的本地 `.ips` 崩溃堆栈记录服务（`com.apple.ReportCrash` / `ReportCrash.Root` / `osanalyticshelper`）移入保留白名单，兼顾极致省内存与完整本地排障能力。

## `v1.6.0-exitbs52` (2026-12-30) — 内屏 120 Hz 顶部黑线 (`OPTC0_UNDERFLOW`) 硬件根治 + NullArc Metal 3 内存弹性架构升级

本版本同时解决了双屏 120 Hz 高带宽零拷贝下的**内屏顶部偶发黑线（`OPTC0_UNDERFLOW`）**与核显驱动长期缺乏 **macOS XNU 系统内存压力联动 & 后台进程闲置锁页自动释放** 两大底层架构痛点：

- **内屏原生 `3072×1920 @ 120 Hz` 顶部黑线硬件级根治（`edp0-120hz` `df28507f`，源码已同步至 `post-install/src/edp0_120hz.c` / `edp120_dml_regs.h`）**
  1. **对齐 `PhxAMDFB` 零拷贝真实 GPUVM (`VMID=3`) 预取模型**：启用 `gpuvm_enable = 1` 重跑 Linux `DML 3.1.4` 求解器，将 `HUBP0_PREFETCH_SETTINGS` 从 `2.75` 行升级为 `4.75` 行（`0x130aaaaa`），补齐 `VBLANK_PARAMETERS_0 = 0x405` 与 `FLIP_PARAMETERS_0/1/2 = 0x405 / 0x31 / 0x62`，彻底消除消隐区 GPUVM 页表走表挤占像素预取带宽；
  2. **扩容 DCN 3.1.4 CRB 缓冲并重设 LPDDR5X 四组水位线 (`WM_A..D`)**：将 Pipe 0 `DET0` 从 UEFI GOP 的 `192 KB`（3 段）翻倍至 **`384 KB`（6 段）**、`COMPBUF` 从 `128 KB` 扩容至 **`1024 KB`（16 段）**，写入 `COMPBUF_RESERVED_SPACE` 并按 LPDDR5X-7500 + 双屏 120 Hz 写入 `WM_A..D` 全套紧急/自刷新/Z8/P-State 水位线（`URG=0xcf, TRIP=0x60, SR=0x372/0x342`）；
  3. **SMU 13 时钟护栏与 DMUB `CLK_MGR_NOTIFY_CLOCKS` 闭环**：严格对齐 Linux `dcn314_clk_mgr.c`，切换 120 Hz 前向 SMU 下发 `AllowZstatesEntry(0)`、`SetHardMinDcfclkByFreq(400 MHz)`、`SetMinDeepSleepDcfclk(200 MHz)` 并通过 DMUB Inbox1 同步时钟表，防止双屏 120 Hz 扫描期间 `FCLK` 跌落至 `400 MHz` 引发 `OPTC0` 瞬时饥饿（60 Hz 回退路径实现 100% 对称还原）；开机与持续负载实测 `HUBP0_UFL = 0`、`OPTC0_UFL = 0`。
- **Metal 3 用户态驱动 `NVMTLDriver` (`4FE957CF-64F0-35BB-8C7D-C91BF073E900`, `ExitBS-52`) 内存弹性架构**
  1. **接入 macOS 原生 `DISPATCH_SOURCE_TYPE_MEMORYPRESSURE` (`WARN / CRITICAL`)**：每个 Metal 进程启动时在 `com.nvmtl.mem-elasticity` 队列注册 XNU 内存压力监听；当系统内存吃紧时瞬时释放闲置 `IOSurface` `Host` 锁页、清空停放的死 `MTLBuffer` (`g_bpark`)、释放全部空置 `GTT` 子分配块 (`g_pool` `nlive == 0`) 与 `WindowServer` 临时纹理池，同时内置 **`WindowServer` 120 Hz 帧间隙热表面保护盾**（防止帧间瞬态 `CFGetRetainCount == 1` 误逐屏幕活跃图层导致掉帧）；
  2. **自休眠 `SURF_KEEP` 僵尸 `IOSurface` 与 `GTT` 闲置收割定时器**：修复原驱动仅在下一次新建 `IOSurface` 时才检查过期、导致切入后台进程永久锁死数百 MB `Host` Wired 物理页的漏洞；进程闲置后自动释放无外部引用的死 `IOSurface` 与 `HOST_VISIBLE` `GTT` 停放缓冲（保留免费 BIOS UMA 中的 `Private` 缓冲复用），清零后定时器自动进入 `DISPATCH_TIME_FOREVER`（**`0%` 空闲 CPU 唤醒**）；
  3. **核显 (`gfx1103` UMA) 自动关闭 `res2 / res3` 反向系统内存换页 (`NVMTL_NO_RES2=1`) + C11 `_Atomic` 并发加固**：自动识别 `VK_PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU`，严禁把冷纹理从空余 `~2.8 GiB` 的 4 GB BIOS UMA 反向搬入新锁死的 macOS `GTT` 系统内存（消除双倍占内存与无谓 LPDDR5X 带宽拷贝），并将跨线程分配统计全部升级为硬件原子 `_Atomic`。

## `v1.5.0-exitbs51` (2026-12-29) — 突破 UEFI GOP 限制！内屏原生 3072×1920 @ 120.00 Hz + 120/60 Hz 原生 DRR + 双屏 120 Hz 晶振锁相

本版本彻底打破联想 UEFI GOP 仅以 `60 Hz` 点亮 eDP 的历史瓶颈，通过从原厂 E-DDC DisplayID 2.0 解析时序、引入 Linux 主线 `DML 3.1.4` 单管道求解器、DMUB `DIG1_TRANSMITTER_CONTROL v1.7` 训练 `4×HBR3 (8.10 Gbps)` eDP 1.4 ILR 链路，并升级 `PhxAMDFB` 启动前热重探与 `CVDisplayLink` 晶振锁定，首次在 ThinkBook 14+ 2025 (`21VR`) 上实现**开机第一帧即原生双屏 120 Hz 满血运行**：

- **开机级 eDP0 120 Hz 硬件切换工具 (`edp0-120hz`，源码公开于 `post-install/src/edp0_120hz.c` / `edp120_dml_regs.h`)**
  1. **原厂 DisplayID 2.0 精确时序 + Linux `DML 3.1.4` 单管道 38 寄存器求解**：严格匹配 CSOT `MNE507ZA2-4` 原厂 Block #2 Type VII 120 Hz 时序（`3072×1920 @ 119.9999 Hz`, `pclk=783.824 MHz`, `HT=3232, VT=2021`, `10 bpc RGB`），SMU 升频 `DISPCLK = 800 MHz / DPPCLK = 800 MHz`，单管道（`ODM=0, DPP=1`）无需双管道拆分即可同时带动内屏 `3K@120Hz` + 外接 `120Hz` 全程零欠载；
  2. **DMUB `UNIPHY_A` `4 lanes × HBR3 (8.10 Gbps)` eDP 1.4 `ILR[7]` 链路训练**：完整实现 CR + TPS3 EQ 协商（`VS=2, PE=0`, `DPCD 0x0202..0x0204 = 77 77 01`）与 eDP ASSR 扰码使能（`DP0_DP_DPHY_INTERNAL_CTRL = 0x1`）；
  3. **多层级安全护栏与零黑屏自动兜底**：切换前强制校验 `3072×1920 (HT=3232, VT=2021)` 几何、DPCD `4×HBR3 + TPS3` 与 EDID `MaxV ≥ 120 Hz`（非 120 Hz 屏幕直接跳过、零改动）；切换后自动清除 UEFI GOP 遗留欠载粘滞位、以硬件 `OTG0_FRAME_COUNT` 帧沿对齐精确测频并验证 550 ms 零欠载 + 链路锁定，任意异常自动无缝回滚 `60 Hz (ILR[5])`。
- **内核显示驱动 `PhxAccel.kext` (`EB76A99E-70C3-3A8B-92FA-777FDC129465`, `ExitBS-51`)**
  1. **新增 `debug.phxfb_reprobe` 启动前重探与原生 `120/60 Hz` DRR**：`phxboot.sh` 在释放 `debug.phxfb_hold=0`（`WindowServer` 打开面板）之前完成 DMUB 预启、`edp0-120hz boot` 与 `debug.phxfb_reprobe=1`，同步重建 `120000 mHz` 模式表、`NVRMFlipWaitUs = 10416 µs` 并开启 `debug.phxfb_drr=1`，系统设置 → 显示器原生提供 **`120 赫兹 / 60 赫兹` 无黑屏瞬切**（`OTG0 V_TOTAL 2021 ↔ 4042`）；
  2. **升级 `vblResyncThunk` 硬件 OTG 锁相 + Head 0 `CVDisplayLink` 晶振硬锁**：补齐内屏 `getTimingInfoForDisplayMode` 的 `minPixelClock = maxPixelClock = pixelClock` 与 `numLinks = 1`（与外屏 Head 1 / `PhxAGDC` 对齐），彻底消除 `CoreVideo` 经验拟合导致的 `maxFPS` 浮动（`119~121`）与 `CVDisplayLink outTime` 时间戳跳变。
- **双屏 120 Hz 实机重启验收数据**：
  - **内屏 (`Screen 0`)**：`1536×960 HiDPI` (`3072×1920`, `scale=2.0x`)，`maxFPS=120`，`nominal=120.000 Hz`，`CVDisplayLink` 126 帧耗时 `wall=1043.8 ms / out=1043.6 ms`（`119.75 fps`，0 时间戳跳变）；`DISPCLK=800 MHz`，`HUBP0_UFL=0`，`OPTC0_UFL=0`，硬件 OTG 扫描线 PLL 锁定率 `19497 / 19496`（**`100.00%`**），`zc_faults=0`，`zc_async_demotes=0`；
  - **外接屏 (`Screen 1`)**：`1920×1080 HiDPI` (`3840×2160`, `scale=2.0x`)，`maxFPS=120`，`nominal=119.999 Hz`，`CVDisplayLink` 实测 `119.97 fps`（`wall=1041.9 ms / out=1041.9 ms`）；全程 `0` 次 `WindowServer` 崩溃。

## `v1.4.0-exitbs50` (2026-12-29) — DCN 3.1.4 硬件扫描线 PLL 锁相 (`OTG_STATUS_POSITION`) 与内屏 3K 零拖影满帧 60Hz 异步零拷贝

本版本在 `ExitBS-48 / 49` 基础上，从硬件扫描管线时序层面彻底根治了**内屏窗口拖动双帧拖影（`vsync=false` 同周期双提交）与软件自由振荡定时器相位漂移引发的 `31~35 fps` 锁存掉帧陷阱**：

- **内核显示加速驱动 `PhxAccel.kext` (`C6D6027F-5EAB-3A97-B54A-BCD91A8EF398`, `ExitBS-50`)**
  1. **DCN 3.1.4 硬件 OTG 垂直/水平扫描线锁相环 (`phx_otg_vbl_pll.h`)**：
     - 直接读取 DCN 3.1.4 实时硬件扫描寄存器 `OTG_CONTROL` (`0x5001`)、`OTG_H_TOTAL` (`0x4fea`)、`OTG_V_TOTAL` (`0x4fef`)、`OTG_V_BLANK_START_END` (`0x4ff6`) 与 `OTG_STATUS_POSITION` (`0x500a`，含 `+0x80` 多头步进)，将每一次内核 VBL 中断精确锁定在硬件消隐结束后的 `blankEnd + 12` 扫描线（`3072×1920@60Hz` 下距硬件 `VUPDATE` 地址锁存仅 `~99 µs`），彻底消除晶振频差导致的软件 VBL 漂移；
  2. **异步零拷贝单周期严格单帧退休 + `HUBP0 kFlipPending` 微秒级边界竞态护栏**：
     - 在 `nvAccelPhxAsyncCompletion` 恢复 `gIopVsync` VBL 序号同步（严格每硬件刷新周期只退休 1 帧，彻底杜绝单周期 `3~4 ms` 双帧抢跑引发的画面拖影）；
     - 新增 `phxFbZeroCopyFlipPending` 读取 `HUBP0` `0x3adb` (`kFlipPending` bit 8) 边界保护，精准拦截极少数落在 `VUPDATE` 与 `blankEnd + 12` 之间 `~99 µs` 窄窗内的异步提交；
  3. **实机重启验收数据**：
     - 硬件扫描线 PLL 锁定率：`51,412 / 51,412`（**`100.00%`**）；
     - 内屏零拷贝锁存阻塞 (`debug.phxfb_zc_pending_waits`)：从 **`82%` 直降至 `0` 次**（`29,597` 次异步翻页全程 `0` 等待）；
     - `WindowServer` 主线程最大等待 (`debug.phxfb_zc_async_wait_us_max`)：**`0 µs`**，丢帧 (`async_drop`) = **`0`**，内屏稳锁 `60.0 fps` 满帧无拖影，外接屏同时稳锁 `120.0 fps`。

## `v1.3.0-exitbs49` (2026-12-29) — PhxAccel 共享物理池与双屏 VSync 解耦、Electron/Dawn 防死锁、全应用通用异步与同款 4K 静态壁纸瘦身

本版本从内核显示驱动、Metal 用户态同步机制到后台壁纸解码链路进行了全栈根治性升级（无需单独适配某个第三方软件，对当前与未来所有 Metal / Electron / WebGPU 应用通用生效）：

- **内核显示加速驱动 `PhxAccel.kext` (`B6F8B427`, `ExitBS-48`)**
  1. **消除双屏冗余内核联动池（立省 `~960+ MiB` Wired Memory）**：裁撤外接屏 Head 1 未使用的 `512 MiB` 物理连续池，并将内屏 Head 0 的 `8 GiB` 逻辑帧缓冲孔径复用至单一 `64 MiB` 物理暂存池（`NMX_ACCEL` 模式下按需映射）；实机双屏全套办公与开发软件常驻下，纯内核联动内存稳态仅 **`~3.45 GiB`**（全程 `0 Swap`、`0` 内存压缩）。
  2. **内屏 3K 异步零拷贝完成回调与外接屏 120 Hz VSync 彻底解耦**：`nvAccelPhxAsyncCompletion` 对内屏 Head 0 关闭冗余的软件二次 VBL 等待（DCN0 硬件 `zcFlip` 本身已等待 VBL 寄存器锁存），同时完整保留外接屏 Head 1 (`120 Hz` BAR0 拷贝) 的 `debug.nvaccel_iop_vsync=1`，彻底根治双屏下在内屏拖动窗口或终端（如 `Motty`）高频打字掉入 `30 fps` 双重 VBL 延迟的问题。
- **Metal 3 用户态驱动 `NVMTLDriver` (`BD5558FB`, `ExitBS-49`) 与通用运行策略**
  1. **根治 Electron 44+ / Chromium `SkiaGraphite` (`Dawn`) 死锁卡死（如 `Antigravity` / 新版 Electron 应用无响应）**：
     - 将 `scheduled` 与 `completed` 回调拆分为独立串行队列（`com.nvmtl.scheduled-callbacks` 与 `com.nvmtl.command-callbacks`），注入 `dispatch_queue_set_specific` 队列重入检测，并为 `waitUntilScheduled` (`50 ms`) / `waitUntilCompleted` (`250 ms`) 增加有界回调组等待，彻底打破 `Dawn` `DeviceBase::mMutex` 与 Metal 回调队列之间的 `AB-BA` 死锁；
     - 在 `nvmtlFinishExecution:` 兜底排空多段命令缓冲提前中止时未退休的 `MTLSharedEvent` 信号（`p->signalEvent` / `p->signals` / `_g79Sig`），杜绝孤儿序号导致 Chromium `SwapBuffers` 静默永久挂起；
     - 为进程内 `nvmtl_event_wait(..., UINT64_MAX)` 增加 `25 ms` 切片轮询与 `1500 ms` 全空队列（`0 pending / 0 pumping / 0 inflight / 0 marking`）死锁自愈保护。
  2. **全应用通用无锁异步配置 (`app-profiles.conf`)**：在保留视频会议/录屏/远程桌面 `strict_sync` 与 `WindowServer` `compositor` 护栏的同时，新增 `app * relaxed` 通配规则（共 23 条规则，`<= 32` 硬上限），所有当前与未来的第三方 Metal 应用默认自动启用无锁异步提交，零着色器重编译开销。
  3. **3K HiDPI 表面零抖动按需驻留 (`nvrm610.conf`) 与 256B 行跨距对齐**：将 `WindowServer` 表面按需驻留配额调优至 `512 MB / 128 项 / 10s`、普通应用调优至 `256 MB / 64 项 / 2s`（空闲到期自动释放不占常驻内存），并对齐 `copyIOSurfaceSharedTextureProperties:` 行跨距至 `>= 256 B`，彻底消除 `2560×1600` / `3072×1920` 3K 窗口拖动与缩放时的数千次 `IOSurface` 反复重映射抖动。
- **动态航拍视频壁纸一键转 1:1 同款 4K 静态壁纸 (`post-install/optimize-macos-memory.sh`)**
  - 新增零外部依赖（免安装 Xcode CLT）的 `--static-wallpaper` 与 `--all` 档位（并已集成至 `install-macos-gpu-stack.sh` 交互菜单默认推荐项），自动识别当前 macOS Tahoe 动态航拍视频壁纸并提取同款 `3840×2160` 原生 4K 静态 PNG 应用到全部桌面空间，直接省去后台常驻的 2 个 4K HEVC `VTDecoderXPCService` + `WallpaperAerialsExtension`（约 **`~250 MiB`** 内存），且随时可通过 `--restore` 一键切回原版动态壁纸。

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
- **睡眠**：不支持 S3/S0ix 深度休眠，已配置合盖/闲置仅息屏不睡死。
