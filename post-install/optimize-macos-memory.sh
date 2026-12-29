#!/bin/bash
# ThinkBook 14+ 2025 (21VR) / macOS Tahoe & Sequoia — 黑苹果后台内存精简与恢复工具
#
# 功能说明:
#   针对黑苹果不支持 Apple Intelligence、无需苹果遥测上报的特点，按需停用高内存后台守护进程，
#   并关闭非 macOS 数据分区 (Windows NTFS / ExFAT U盘) 的重复 Spotlight 索引。
#   * 100% 保留: 通知中心、控制中心、iCloud、隔空投送 (AirDrop)、蓝牙音频、Safari 视频播放、本机聚焦搜索。
#   * 100% 可逆: 随时执行 --restore 一键恢复 macOS 原厂默认状态。
#
# 用法:
#   交互式菜单 (推荐普通用户):
#     sudo bash post-install/optimize-macos-memory.sh
#
#   命令行非交互模式:
#     sudo bash post-install/optimize-macos-memory.sh --safe               # 标准安全精简 (保留 Siri & HomeKit)
#     sudo bash post-install/optimize-macos-memory.sh --with-siri-homekit  # 极致精简 (额外关闭 Siri & HomeKit)
#     bash post-install/optimize-macos-memory.sh --status                  # 查看当前精简状态与内存概览 (无需 sudo)
#     sudo bash post-install/optimize-macos-memory.sh --restore            # 一键恢复 macOS 原厂默认服务

set -euo pipefail

STATE_DIR="/Users/Shared/PhxMemoryOpt"
DISABLED_LOG="${STATE_DIR}/disabled-services.txt"
SPOTLIGHT_LOG="${STATE_DIR}/spotlight-off-volumes.txt"
SIRI_PREF_BAK="${STATE_DIR}/siri-prefs-backup.txt"
MODE_FILE="${STATE_DIR}/active-mode.txt"

# 硬性安全红线：绝不允许触碰的核心桌面/网络/音频/连续互通服务
NEVER_DISABLE_REGEX='^(com\.apple\.(contactsd|donotdisturbd|usernoted|NotificationCenter|ControlCenter|AirPlayXPCHelper|cloudd|bird|sharingd|rapportd|bluetoothd|audio\.coreaudiod|WindowServer|biometrickitd|Spotlight|mds))$'

# ---------------------------------------------------------------------------
# 第一档 (--safe): 标准安全精简 —— 黑苹果零功能损失 (约省 450 ~ 650 MiB)
# ---------------------------------------------------------------------------
SAFE_USER_AGENTS=(
  # 相册与视频后台机器学习昼夜识别扫描 (实测常驻 190+ MiB)
  "com.apple.mediaanalysisd"
  "com.apple.photoanalysisd"
  # Apple Intelligence / Biome 行为画像流 / Trial A/B 实验框架 (黑苹果 deviceNotCapable)
  "com.apple.BiomeAgent"
  "com.apple.biomesyncd"
  "com.apple.triald"
  "com.apple.duetexpertd"
  # 遥测、使用习惯与位置/输入法统计分析上报
  "com.apple.analyticsagent"
  "com.apple.geoanalyticsd"
  "com.apple.inputanalyticsd"
  "com.apple.parsec-fbf"
  # 后台崩溃报告、诊断与反馈助手常驻代理
  "com.apple.ReportCrash"
  "com.apple.DiagnosticsReporter"
  "com.apple.diagnostics_agent"
  "com.apple.diagnosticspushd"
  "com.apple.diagnosticextensionsd"
  "com.apple.feedbackd"
)

SAFE_SYS_DAEMONS=(
  # 系统级遥测与音频/Wi-Fi 分析上报
  "com.apple.analyticsd"
  "com.apple.audioanalyticsd"
  "com.apple.wifianalyticsd"
  "com.apple.ecosystemanalyticsd"
  "com.apple.osanalytics.osanalyticshelper"
  # 系统级 Biome / Trial 实验守护 (注意: 绝不触碰 biometrickitd)
  "com.apple.biomed"
  "com.apple.triald.system"
  # 系统级常驻崩溃与诊断服务
  "com.apple.ReportCrash.Root"
  "com.apple.diagnosticservicesd"
  "com.apple.symptomsd-diag"
  "com.apple.InstallerDiagnostics.installerdiagd"
  "com.apple.InstallerDiagnostics.installerdiagwatcher"
)

# ---------------------------------------------------------------------------
# 第二档 (--with-siri-homekit): 可选进阶精简 —— 关闭 Siri 全家桶与苹果“家庭(HomeKit)” (额外省 200 ~ 350 MiB)
# ---------------------------------------------------------------------------
SIRI_HOMEKIT_USER_AGENTS=(
  # Siri 语音助手、语音合成训练与建议引擎
  "com.apple.assistantd"
  "com.apple.assistant_service"
  "com.apple.assistant_cdmd"
  "com.apple.Siri.agent"
  "com.apple.SiriTTSTrainingAgent"
  "com.apple.sirittsd"
  "com.apple.siriknowledged"
  "com.apple.siriinferenced"
  "com.apple.siriactionsd"
  "com.apple.suggestd"
  "com.apple.parsecd"
  # Apple HomeKit 智能家居常驻守护 (实测常驻 42+ MiB)
  "com.apple.homed"
)

resolve_target_user() {
  local u="${SUDO_USER:-}"
  if [ -z "$u" ] || [ "$u" = "root" ]; then
    u="$(stat -f '%Su' /dev/console 2>/dev/null || true)"
  fi
  if [ -z "$u" ] || [ "$u" = "root" ] || [ "$u" = "_mbsetupuser" ]; then
    u="$(id -un 501 2>/dev/null || true)"
  fi
  TARGET_USER="$u"
  TARGET_UID=""
  if [ -n "$TARGET_USER" ]; then
    TARGET_UID="$(id -u "$TARGET_USER" 2>/dev/null || true)"
  fi
}

print_mem_snapshot() {
  local tag="$1"
  python3 - "$tag" <<'PY' 2>/dev/null || vm_stat | head -n 12
import re, subprocess, sys
tag = sys.argv[1]
vm = subprocess.check_output(["vm_stat"]).decode()
ps = 4096
vals = {k.strip().strip('"'): int(v) for k, v in re.findall(r'^([^:]+):\s+(\d+)\.', vm, re.M)}
mb = lambda k: vals.get(k, 0) * ps / (1024 * 1024)
wired = mb("Pages wired down")
active = mb("Pages active")
compr = mb("Pages occupied by compressor")
reclaim = mb("Pages free") + mb("Pages inactive") + mb("Pages speculative")
print(f"  [{tag}] 联动(Wired): {wired:.0f} MiB | 活跃(Active): {active:.0f} MiB | 压缩池: {compr:.0f} MiB | 可立即调度余量: {reclaim:.0f} MiB")
PY
}

guard_safe_label() {
  local label="$1"
  if [[ "$label" =~ $NEVER_DISABLE_REGEX ]]; then
    echo "安全拦截: 拒绝操作核心系统服务 $label" >&2
    exit 1
  fi
}

record_disabled() {
  local entry="$1"
  mkdir -p "$STATE_DIR"
  touch "$DISABLED_LOG"
  grep -qxF "$entry" "$DISABLED_LOG" 2>/dev/null || printf '%s\n' "$entry" >> "$DISABLED_LOG"
}

disable_sys_daemon() {
  local label="$1"
  guard_safe_label "$label"
  local plist="/System/Library/LaunchDaemons/${label}.plist"
  [ -f "$plist" ] || return 0
  record_disabled "system|${label}"
  launchctl disable "system/${label}" >/dev/null 2>&1 || true
  launchctl bootout "system/${label}" >/dev/null 2>&1 || launchctl bootout system "$plist" >/dev/null 2>&1 || true
}

disable_user_agent() {
  local label="$1"
  guard_safe_label "$label"
  local plist="/System/Library/LaunchAgents/${label}.plist"
  [ -f "$plist" ] || return 0
  record_disabled "user|${label}"
  if [ -n "$TARGET_UID" ]; then
    launchctl disable "gui/${TARGET_UID}/${label}" >/dev/null 2>&1 || true
    launchctl disable "user/${TARGET_UID}/${label}" >/dev/null 2>&1 || true
    launchctl bootout "gui/${TARGET_UID}/${label}" >/dev/null 2>&1 || launchctl bootout "gui/${TARGET_UID}" "$plist" >/dev/null 2>&1 || true
  fi
}

enable_sys_daemon() {
  local label="$1"
  local plist="/System/Library/LaunchDaemons/${label}.plist"
  launchctl enable "system/${label}" >/dev/null 2>&1 || true
  if [ -f "$plist" ]; then
    launchctl bootstrap system "$plist" >/dev/null 2>&1 || true
  fi
}

enable_user_agent() {
  local label="$1"
  local plist="/System/Library/LaunchAgents/${label}.plist"
  if [ -n "$TARGET_UID" ]; then
    launchctl enable "gui/${TARGET_UID}/${label}" >/dev/null 2>&1 || true
    launchctl enable "user/${TARGET_UID}/${label}" >/dev/null 2>&1 || true
    if [ -f "$plist" ]; then
      launchctl bootstrap "gui/${TARGET_UID}" "$plist" >/dev/null 2>&1 || true
    fi
  fi
}

optimize_external_spotlight() {
  echo "  -> 检查非 macOS 数据分区 (ExFAT / FAT32 / Windows NTFS) 避免后台重复聚焦索引..."
  mkdir -p "$STATE_DIR"
  touch "$SPOTLIGHT_LOG"
  local vol fstype
  for vol in /Volumes/*; do
    [ -d "$vol" ] || continue
    # 跳过主系统盘符号链接与恢复/Preboot 卷
    [ "$vol" -ef "/" ] && continue
    fstype="$(diskutil info "$vol" 2>/dev/null | awk -F: '/File System Personality|Type \(Bundle\)/{gsub(/^[ \t]+/, "", $2); print tolower($2)}' | tr '\n' ' ')"
    if [[ "$fstype" == *exfat* || "$fstype" == *msdos* || "$fstype" == *fat* || "$fstype" == *ntfs* ]]; then
      if mdutil -s "$vol" 2>/dev/null | grep -qi "Indexing enabled"; then
        mdutil -i off "$vol" >/dev/null 2>&1 || true
        grep -qxF "$vol" "$SPOTLIGHT_LOG" 2>/dev/null || printf '%s\n' "$vol" >> "$SPOTLIGHT_LOG"
        echo "     ✓ 已关闭非 macOS 分区重复索引: $vol"
      fi
    fi
  done
}

apply_optimization() {
  local include_siri_homekit="$1"
  if [ "$(id -u)" -ne 0 ]; then
    echo "请使用 sudo 运行: sudo bash $0 ${include_siri_homekit:+--with-siri-homekit}" >&2
    exit 1
  fi
  resolve_target_user
  mkdir -p "$STATE_DIR"

  echo "=================================================================="
  if [ "$include_siri_homekit" = "1" ]; then
    echo " macOS 黑苹果内存精简 — 极致模式 (标准安全精简 + 关闭 Siri & HomeKit)"
  else
    echo " macOS 黑苹果内存精简 — 标准安全模式 (保留 Siri & HomeKit)"
  fi
  echo "=================================================================="
  print_mem_snapshot "优化前"

  echo "[1/3] 停用后台媒体 AI 扫描、无效实验框架与遥测崩溃上报服务..."
  local s
  for s in "${SAFE_SYS_DAEMONS[@]}"; do disable_sys_daemon "$s"; done
  for s in "${SAFE_USER_AGENTS[@]}"; do disable_user_agent "$s"; done
  echo "  ✓ 标准安全精简服务已停用并写入 launchd 持久化禁用表"

  if [ "$include_siri_homekit" = "1" ]; then
    echo "[2/3] 停用 Siri 语音助手全家桶与苹果“家庭 (HomeKit)”常驻守护..."
    if [ -n "$TARGET_USER" ] && [ ! -f "$SIRI_PREF_BAK" ]; then
      local cur_ast cur_menu
      cur_ast="$(sudo -u "$TARGET_USER" defaults read com.apple.assistant.support "Assistant Enabled" 2>/dev/null || echo "UNSET")"
      cur_menu="$(sudo -u "$TARGET_USER" defaults read com.apple.Siri StatusMenuVisible 2>/dev/null || echo "UNSET")"
      printf 'AssistantEnabled=%s\nStatusMenuVisible=%s\n' "$cur_ast" "$cur_menu" > "$SIRI_PREF_BAK"
    fi
    if [ -n "$TARGET_USER" ]; then
      sudo -u "$TARGET_USER" defaults write com.apple.assistant.support "Assistant Enabled" -bool false 2>/dev/null || true
      sudo -u "$TARGET_USER" defaults write com.apple.Siri StatusMenuVisible -bool false 2>/dev/null || true
    fi
    for s in "${SIRI_HOMEKIT_USER_AGENTS[@]}"; do disable_user_agent "$s"; done
    printf 'extreme (safe + siri/homekit disabled)\n' > "$MODE_FILE"
    echo "  ✓ Siri 全家桶与 HomeKit (homed) 已停用"
  else
    # 如果之前开过极致模式、现在切回标准安全模式，自动恢复 Siri & HomeKit
    if [ -f "$MODE_FILE" ] && grep -q "extreme" "$MODE_FILE" 2>/dev/null; then
      echo "[2/3] 检测到切换回标准模式，正在重新启用 Siri 与 HomeKit..."
      for s in "${SIRI_HOMEKIT_USER_AGENTS[@]}"; do enable_user_agent "$s"; done
    else
      echo "[2/3] 保持 Siri 与苹果“家庭 (HomeKit)”启用状态..."
    fi
    printf 'safe (siri/homekit kept)\n' > "$MODE_FILE"
  fi

  echo "[3/3] 优化外置盘 / Windows 分区 Spotlight 重复索引策略 (保留本机聚焦秒搜)..."
  optimize_external_spotlight

  sleep 1
  print_mem_snapshot "优化后"
  echo "=================================================================="
  echo "完成! 后台精简已即刻生效且重启持久保持。"
  echo "  - 查看状态: bash $0 --status"
  echo "  - 一键恢复原厂默认: sudo bash $0 --restore"
  echo "=================================================================="
}

restore_defaults() {
  if [ "$(id -u)" -ne 0 ]; then
    echo "请使用 sudo 运行: sudo bash $0 --restore" >&2
    exit 1
  fi
  resolve_target_user
  echo "=================================================================="
  echo " 正在恢复 macOS 原厂默认后台服务与 Spotlight 设置..."
  echo "=================================================================="
  local s
  for s in "${SAFE_SYS_DAEMONS[@]}"; do enable_sys_daemon "$s"; done
  for s in "${SAFE_USER_AGENTS[@]}" "${SIRI_HOMEKIT_USER_AGENTS[@]}"; do enable_user_agent "$s"; done

  if [ -f "$DISABLED_LOG" ]; then
    while IFS='|' read -r dom lbl; do
      [ -n "${lbl:-}" ] || continue
      if [ "$dom" = "system" ]; then enable_sys_daemon "$lbl"; else enable_user_agent "$lbl"; fi
    done < "$DISABLED_LOG"
  fi

  if [ -n "$TARGET_USER" ] && [ -f "$SIRI_PREF_BAK" ]; then
    local ast menu
    ast="$(awk -F= '/^AssistantEnabled=/{print $2}' "$SIRI_PREF_BAK")"
    menu="$(awk -F= '/^StatusMenuVisible=/{print $2}' "$SIRI_PREF_BAK")"
    if [ "$ast" = "1" ]; then
      sudo -u "$TARGET_USER" defaults write com.apple.assistant.support "Assistant Enabled" -bool true 2>/dev/null || true
    elif [ "$ast" = "UNSET" ]; then
      sudo -u "$TARGET_USER" defaults delete com.apple.assistant.support "Assistant Enabled" 2>/dev/null || true
    fi
    if [ "$menu" = "1" ]; then
      sudo -u "$TARGET_USER" defaults write com.apple.Siri StatusMenuVisible -bool true 2>/dev/null || true
    elif [ "$menu" = "UNSET" ]; then
      sudo -u "$TARGET_USER" defaults delete com.apple.Siri StatusMenuVisible 2>/dev/null || true
    fi
  fi

  if [ -f "$SPOTLIGHT_LOG" ]; then
    while IFS= read -r vol; do
      [ -d "${vol:-}" ] && mdutil -i on "$vol" >/dev/null 2>&1 || true
    done < "$SPOTLIGHT_LOG"
  fi

  rm -f "$DISABLED_LOG" "$SPOTLIGHT_LOG" "$SIRI_PREF_BAK" "$MODE_FILE"
  echo "  ✓ 所有由本脚本禁用的系统服务、Siri/HomeKit 设置与分区索引均已恢复默认!"
}

show_status() {
  resolve_target_user
  echo "=================================================================="
  echo " macOS 黑苹果后台精简状态与内存概览"
  echo "=================================================================="
  if [ -f "$MODE_FILE" ]; then
    echo "  当前生效档位: $(cat "$MODE_FILE")"
  else
    echo "  当前生效档位: 未启用精简 (原厂默认)"
  fi
  print_mem_snapshot "当前实时"
  echo ""
  echo "  代表性后台大户运行状态:"
  local p pid rss
  for p in mediaanalysisd photoanalysisd duetexpertd BiomeAgent triald ReportCrash assistantd suggestd siriactionsd homed; do
    pid="$(pgrep -x "$p" | head -n 1 || true)"
    if [ -n "$pid" ]; then
      rss="$(ps -o rss= -p "$pid" 2>/dev/null | awk '{printf "%.1f MiB", $1/1024}')"
      printf "    - %-18s : 运行中 (PID %-6s, RSS %s)\n" "$p" "$pid" "$rss"
    else
      printf "    - %-18s : 已停用 / 未驻留 (0 MiB)\n" "$p"
    fi
  done
  echo "=================================================================="
}

show_help() {
  sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'
}

case "${1:-}" in
  --safe)
    apply_optimization "0"
    ;;
  --with-siri-homekit|--extreme)
    apply_optimization "1"
    ;;
  --restore)
    restore_defaults
    ;;
  --status)
    show_status
    ;;
  -h|--help)
    show_help
    ;;
  "")
    echo "=================================================================="
    echo " ThinkBook 21VR / macOS 黑苹果后台内存精简工具 (100% 可逆)"
    echo "=================================================================="
    show_status
    echo ""
    echo "请选择优化档位:"
    echo "  [1] 标准安全精简 (推荐默认: 关照片AI扫描/无效实验框架/遥测崩溃上报，保留 Siri 与 家庭HomeKit)"
    echo "  [2] 极致省内存模式 (在 [1] 基础上，额外关闭 Siri 语音助手全家桶 与 家庭HomeKit)"
    echo "  [3] 一键恢复 macOS 原厂默认状态 (--restore)"
    echo "  [q] 退出不修改"
    printf "请输入选项 [1/2/3/q] (默认 1): "
    read -r choice
    case "${choice:-1}" in
      1) apply_optimization "0" ;;
      2) apply_optimization "1" ;;
      3) restore_defaults ;;
      *) echo "已取消，未做任何修改。"; exit 0 ;;
    esac
    ;;
  *)
    echo "未知参数: $1 (运行 --help 查看帮助)" >&2
    exit 2
    ;;
esac
