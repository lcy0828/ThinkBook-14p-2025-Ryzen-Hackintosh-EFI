# BIOS 设置、SMBIOS 生成与双系统安装指南

## 1. BIOS 设置（ThinkBook 14 G8+ AHP `21VR`, BIOS `TDCN24WW`）

开机按 `F2` 进入 BIOS，确认以下设置：

| 选项 | 推荐值 | 说明 |
| --- | --- | --- |
| **UMA Frame Buffer Size** | **32G 内存推荐 `4 GB`（或按需选 `2 GB`）**<br>*(16G 内存推荐 `2 GB`)* | `4 GB` 可完整解锁 `4565 MiB` Metal 3 显存上限；若平时不玩重度 3D 游戏、希望多留 `2 GB` 系统可用内存，双屏 120 Hz 办公选 `2 GB` 同样绰绰有余（实测重度双屏 120Hz 仅占 `~0.9–1.1 GiB` UMA），驱动自动识别 `2 GB / 4 GB`。<br>**注**：BIOS 划给核显的 UMA 显存会被 macOS 活动监视器直接计入“联动内存 (Wired Memory) → 已使用内存”，属正常硬件保留机制 |
| **Secure Boot** | **Disabled** | OpenCore 未签名启动必需 |
| **AMD SVM (Virtualization)** | **Enabled** | 启用 `AMDHV.kext` 原生 AMD-V 虚拟化 / Docker / Kiri |
| **Fast Boot** | **Disabled** | 便于选盘与避免 USB 枚举异常 |
| **Device Guard / Memory Integrity** | **Disabled** | 防止冲突 |

---

## 2. 必须修改：生成你自己的 SMBIOS 三码

为了保护隐私，本仓库 `EFI/OC/config.plist` 中的 `PlatformInfo -> Generic` 已清空为占位符：

- `SystemProductName`: `MacBookPro16,1`（保持不变）
- `SystemSerialNumber`: `C02XXXXXXXXX` → **请替换**
- `MLB`: `C02XXXXXXXXXXXXXX` → **请替换**
- `SystemUUID`: `00000000-0000-0000-0000-000000000000` → **请替换**
- `ROM`: `112233445566` → **请替换为随机 6 字节或本机网卡 MAC**

使用 [GenSMBIOS](https://github.com/corpnewt/GenSMBIOS) 选择 `MacBookPro16,1` 生成一套全新三码，并用 ProperTree / OpenCore Configurator 写入 `EFI/OC/config.plist`。

---

## 3. 安装 macOS Tahoe `26.7.4`

1. 制作 macOS Tahoe `26.7.4 (25G429)` 安装 U 盘，并将本仓库的 `EFI/` 复制到 U 盘的 ESP 分区（确保结构为 `EFI/BOOT/BOOTx64.efi` 与 `EFI/OC/OpenCore.efi`）。
2. 开机按 `F12` 从 U 盘启动 OpenCore，进入安装器完成 macOS 安装。
   > **提示**：首次安装与第一次进桌面阶段使用的是 UEFI 固件帧缓冲（暂未加载 780M 硬件加速），属于正常现象。
3. 进入 macOS 桌面后：
   - 将 `EFI/OC` 部署到内置硬盘的 ESP 分区（若与 Windows 11 双系统共存，**切勿覆盖 `\EFI\Microsoft\Boot\bootmgfw.efi`**）；
   - （推荐）安装 Xcode Command Line Tools（用于外接显示器 EDID 动态解析 `hdmimode.py`；核显安装与内存优化脚本本身已支持无 CLT 免依赖运行）：
     ```bash
     xcode-select --install
     ```
   - 运行一键核显与系统盘部署脚本：
     ```bash
     sudo bash post-install/install-macos-gpu-stack.sh
     ```
   - 重启一次 macOS，即可自动激活 Radeon 780M Metal 3 + 4.5 GB 显存堆 + 异步零拷贝 + 双屏 + VCN 4.0.2 + 登录界面亮度记忆。

---

## 4. Windows 11 双系统共存建议（rEFInd 直通架构）

- **千万不要用 OpenCore 去引导 Windows 11**，虽然本配置已将 `ALIB -> XLIB` 补丁严格绑定 `OemTableId = AmdTable` 防止 `0xA5` 蓝屏，但最干净的双系统架构仍是安装 **`rEFInd 0.14.2`** 作为一级引导菜单：
  - 选 **Windows** → 直通 `\EFI\Microsoft\Boot\bootmgfw.efi`（完全绕开 OpenCore ACPI/SMBIOS 注入）；
  - 选 **macOS** → 跳转 `\EFI\OC\OpenCore.efi`。
- 如果你使用 `rEFInd`，可将 `EFI/OC/config.plist` 中的 `Misc -> Boot -> ShowPicker` 改为 `false`（配合本配置已开启的 `ScanPolicy = 769` 与 `PollAppleHotKeys = true`），实现 `rEFInd → macOS` 单层一步直达（需要选单时按住 `Esc` 或 `Option/Alt` 即可呼出）。
- **双系统时间同步**：在 Windows 管理员 PowerShell 中执行以下命令，避免双系统切换时差 8 小时：
  ```powershell
  reg add "HKLM\SYSTEM\CurrentControlSet\Control\TimeZoneInformation" /v RealTimeIsUniversal /t REG_DWORD /d 1 /f
  ```

---

## 5. 重要避坑红线

1. **严禁启用 `CpuTscSync.kext`**：该驱动向 Intel 专属 `MSR_IA32_TSC_ADJUST` 写入会在 AMD Zen 4 上直接 `#GP` Panic。本机使用 `ForgedInvariant.kext` + `_fq_codel_dq` 跨核 TSC 防死机内核补丁。
2. **严禁强行抬高 `debug.phx_pm_gfx_min > 0`**：强锁核显最低频率会顶撞 53W `EDC_GFX` 电流墙触发命令环挂死；本 EFI 内置的 `PhxBringup.kext` 已默认开启内核级硬护栏。
3. **不要超过 XNU 255 字节 `boot-args` 上限**：当前 `boot-args` 为 `221 B`（严格 `< 255 B`），如需额外添加参数请注意总长度，避免末尾 `phxfb2=1 amdhv_enable_svm=1 amdhv_hv=1` 被截断。
4. **切勿在 macOS 中开启深度睡眠**：AMD 核显黑苹果不支持 S3/S0ix 深度休眠；`post-install` 脚本已自动固化 `pmset sleep 0 / disablesleep 1 / hibernatemode 0 / displaysleep 15`（合盖或闲置仅关闭屏幕背光，绝不睡死）。
