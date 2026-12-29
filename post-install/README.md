# Post-Install 核显与系统服务说明

安装完 macOS Tahoe `26.7.4` 并用本仓库的 `EFI` 成功进入桌面后，只需在终端执行一行命令即可自动完成 **Radeon 780M Metal 3 硬件加速 + 4.5 GB 显存堆解锁 + 异步硬件零拷贝 + 原生双屏热插拔护栏 + VCN 4.0.2 硬编解 + 登录界面亮度记忆**：

```bash
sudo bash post-install/install-macos-gpu-stack.sh
```

脚本会自动从上游 [AgnoyZ/nullarc](https://github.com/AgnoyZ/nullarc/releases) 与本仓库 Releases 下载并校验 SHA-256。如果处于离线环境，可先把 3 个包放到同一目录后执行：

```bash
sudo bash post-install/install-macos-gpu-stack.sh --dir /path/to/packages
```

## 常用开关与自定义

- **黑苹果后台内存精简与恢复工具（可自由组合选择：后台遥测精简 / Siri & HomeKit / 动态航拍壁纸转 1:1 同款 4K 静态壁纸）**：
  提供交互式菜单与命令行两种方式，零外部依赖（免装 Xcode CLT），100% 保留通知中心、iCloud、隔空投送、蓝牙音频与本机聚焦搜索，随时可一键还原：
  ```bash
  # 交互式菜单（自由选择标准精简 / 同款 4K 静态壁纸 / 关闭 Siri & HomeKit / 恢复原厂默认）
  sudo bash post-install/optimize-macos-memory.sh

  # 非交互命令行模式（各开关可单独使用或自由组合）
  sudo bash post-install/optimize-macos-memory.sh --safe               # 标准安全精简（保留 Siri/HomeKit 与原壁纸）
  sudo bash post-install/optimize-macos-memory.sh --safe --static-wallpaper
                                                                       # 标准安全精简 + 动态壁纸转 1:1 同款 4K 静态图（省 ~250 MiB 解码内存）
  sudo bash post-install/optimize-macos-memory.sh --with-siri-homekit  # 标准精简 + 关闭 Siri & HomeKit
  sudo bash post-install/optimize-macos-memory.sh --all                # 全开极致精简（标准 + 关 Siri/HomeKit + 同款 4K 静态壁纸）
  sudo bash post-install/optimize-macos-memory.sh --static-wallpaper   # 仅将当前动态航拍壁纸转为同款 4K 静态壁纸
  bash post-install/optimize-macos-memory.sh --status                  # 查看当前状态与实时内存（免 sudo）
  sudo bash post-install/optimize-macos-memory.sh --restore            # 一键完整恢复 macOS 原厂默认服务与原版动态壁纸
  ```
- **应急关闭核显加速（回退 UEFI 固件帧缓冲）**：
  ```bash
  sudo touch /Users/Shared/gpu/phxboot-off
  ```
- **分屏独立 VSync 开关（`ExitBS-46` 默认开启）**：
  部署脚本默认创建 `/Users/Shared/gpu/phxvsync-on`，持久化开启 `debug.nvaccel_iop_vsync=1`（内屏 60 Hz / 外接屏 120 Hz 按各屏独立 VBL 同步，消除内屏零拷贝撞锁）。如需关闭：
  ```bash
  sudo rm -f /Users/Shared/gpu/phxvsync-on
  ```
- **为指定外接显示器锁定刷新率（如 120 Hz）**：
  默认所有未配置的外接屏/投影仪均自动采用原生 EDID 首选时序。如需为某台高刷屏指定模式，参考 [scripts/modes.map.example](scripts/modes.map.example) 编辑 `/Users/Shared/gpu/hdmi/modes.map`。
- **自定义登录/开机固定亮度**：
  默认自动记忆上次桌面亮度（`local.phx.brightness`）。如需每次开机都固定在例如 60% 亮度：
  ```bash
  echo "0.6000" | sudo tee /Users/Shared/PhxBrightness/fixed_brightness
  ```
- **自行重新编译 `phx-brightnessd`**：
  源码位于 [src/phx-brightnessd.c](src/phx-brightnessd.c)，编译命令：
  ```bash
  clang -O2 -Wall -framework CoreFoundation -framework IOKit -framework CoreGraphics \
    -F/System/Library/PrivateFrameworks -framework DisplayServices \
    post-install/src/phx-brightnessd.c -o phx-brightnessd
  ```
