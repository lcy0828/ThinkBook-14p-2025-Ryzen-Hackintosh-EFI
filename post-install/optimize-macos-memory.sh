#!/bin/bash
# ThinkBook 14+ 2025 (21VR) / macOS Tahoe & Sequoia — 黑苹果后台内存精简与恢复工具
#
# 功能说明:
#   针对黑苹果不支持 Apple Intelligence、无需苹果遥测上报的特点，按需停用高内存后台守护进程、
#   关闭非 macOS 数据分区 (Windows NTFS / ExFAT U盘) 的重复 Spotlight 索引，并支持一键将 macOS
#   动态航拍视频壁纸无损提取为 1:1 同款 4K 静态壁纸（释放后台常驻的 4K HEVC 解码进程与显存）。
#   * 零外部依赖: 仅使用 macOS 原生自带命令 (awk / qlmanage / osascript)，全新系统免装 Xcode CLT。
#   * 100% 保留: 通知中心、控制中心、iCloud、隔空投送 (AirDrop)、蓝牙音频、Safari 视频播放、本机聚焦搜索。
#   * 100% 可逆: 随时执行 --restore 一键恢复 macOS 原厂默认服务与动态航拍壁纸。
#
# 用法:
#   交互式菜单 (推荐普通用户，自由组合选择):
#     sudo bash post-install/optimize-macos-memory.sh
#
#   命令行非交互模式:
#     sudo bash post-install/optimize-macos-memory.sh --safe               # 标准安全精简 (保留 Siri/HomeKit 与原壁纸)
#     sudo bash post-install/optimize-macos-memory.sh --safe --static-wallpaper
#                                                                          # 标准安全精简 + 动态壁纸转同款 4K 静态图
#     sudo bash post-install/optimize-macos-memory.sh --with-siri-homekit  # 标准精简 + 关闭 Siri & HomeKit
#     sudo bash post-install/optimize-macos-memory.sh --all                # 全开极致精简 (标准 + 关 Siri/HomeKit + 同款 4K 静态壁纸)
#     sudo bash post-install/optimize-macos-memory.sh --static-wallpaper   # 仅将当前动态航拍壁纸转为同款 4K 静态壁纸
#     bash post-install/optimize-macos-memory.sh --status                  # 查看当前精简状态与内存概览 (无需 sudo)
#     sudo bash post-install/optimize-macos-memory.sh --restore            # 一键恢复 macOS 原厂默认服务与原版动态壁纸

set -euo pipefail

STATE_DIR="/Users/Shared/PhxMemoryOpt"
DISABLED_LOG="${STATE_DIR}/disabled-services.txt"
SPOTLIGHT_LOG="${STATE_DIR}/spotlight-off-volumes.txt"
SIRI_PREF_BAK="${STATE_DIR}/siri-prefs-backup.txt"
WALLPAPER_BAK="${STATE_DIR}/wallpaper-Index.plist.bak"
WALLPAPER_META="${STATE_DIR}/static-wallpaper-path.txt"
MODE_FILE="${STATE_DIR}/active-mode.txt"

# 硬性安全红线：绝不允许触碰的核心桌面/网络/音频/连续互通与按需崩溃堆栈落盘服务
# (ReportCrash / ReportCrash.Root / osanalyticshelper 均为 EnablePressuredExit=true 按需唤醒，平时 0 MB 常驻，禁掉会导致排障无 .ips 堆栈)
NEVER_DISABLE_REGEX='^(com\.apple\.(contactsd|donotdisturbd|usernoted|NotificationCenter|ControlCenter|AirPlayXPCHelper|cloudd|bird|sharingd|rapportd|bluetoothd|audio\.coreaudiod|WindowServer|biometrickitd|Spotlight|mds|ReportCrash|ReportCrash\.Root|osanalytics\.osanalyticshelper))$'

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
  # 后台诊断上报与反馈助手代理 (保留按需 0MB 常驻的 com.apple.ReportCrash 本地 .ips 崩溃记录)
  "com.apple.DiagnosticsReporter"
  "com.apple.diagnostics_agent"
  "com.apple.diagnosticspushd"
  "com.apple.diagnosticextensionsd"
  "com.apple.feedbackd"
)

SAFE_SYS_DAEMONS=(
  # 系统级遥测与音频/Wi-Fi 分析上报 (保留按需 0MB 常驻的 ReportCrash.Root 与 osanalyticshelper 本地崩溃写盘)
  "com.apple.analyticsd"
  "com.apple.audioanalyticsd"
  "com.apple.wifianalyticsd"
  "com.apple.ecosystemanalyticsd"
  # 系统级 Biome / Trial 实验守护 (注意: 绝不触碰 biometrickitd)
  "com.apple.biomed"
  "com.apple.triald.system"
  # 系统级遥测诊断服务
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
  TARGET_HOME=""
  if [ -n "$TARGET_USER" ]; then
    TARGET_UID="$(id -u "$TARGET_USER" 2>/dev/null || true)"
    TARGET_HOME="$(dscl . -read "/Users/${TARGET_USER}" NFSHomeDirectory 2>/dev/null | awk '{print $2}' || true)"
    [ -n "$TARGET_HOME" ] || TARGET_HOME="/Users/${TARGET_USER}"
  fi
}

print_mem_snapshot() {
  local tag="$1"
  vm_stat | awk -v tag="$tag" '
    /page size of/ {
      for (i = 1; i <= NF; i++) if ($i ~ /^[0-9]+$/) { ps = $i + 0; break }
    }
    /^Pages wired down:/             { gsub(/\./, "", $NF); wired = $NF + 0 }
    /^Pages active:/                 { gsub(/\./, "", $NF); active = $NF + 0 }
    /^Pages occupied by compressor:/ { gsub(/\./, "", $NF); compr = $NF + 0 }
    /^Pages free:/                   { gsub(/\./, "", $NF); free_p = $NF + 0 }
    /^Pages inactive:/               { gsub(/\./, "", $NF); inact = $NF + 0 }
    /^Pages speculative:/            { gsub(/\./, "", $NF); spec = $NF + 0 }
    END {
      if (ps <= 0) ps = 4096
      mb = ps / (1024.0 * 1024.0)
      printf "  [%s] 联动(Wired): %.0f MiB | 活跃(Active): %.0f MiB | 压缩池: %.0f MiB | 可立即调度余量: %.0f MiB\n", \
             tag, wired * mb, active * mb, compr * mb, (free_p + inact + spec) * mb
    }
  '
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

# ---------------------------------------------------------------------------
# 第三项可选优化 (--static-wallpaper):
#   自动检测当前用户的动态航拍视频壁纸 (含 macOS Tahoe 默认太浩湖 4K 航拍)，
#   无损提取 1:1 同款 4K (3840x2160) 静态高清帧并应用到桌面 + 所有空间 + 外接屏 + 锁屏，
#   彻底退出后台常驻的 WallpaperAerialsExtension 与 4K HEVC VTDecoderXPCService (~250+ MiB)。
# ---------------------------------------------------------------------------
optimize_aerial_wallpaper() {
  resolve_target_user
  if [ -z "$TARGET_USER" ] || [ ! -d "$TARGET_HOME" ]; then
    echo "  ! 未能定位当前桌面用户目录，跳过壁纸转换。" >&2
    return 0
  fi

  local wp_dir="${TARGET_HOME}/Library/Application Support/com.apple.wallpaper"
  local wp_plist="${wp_dir}/Store/Index.plist"
  local videos_dir="${wp_dir}/aerials/videos"
  mkdir -p "$STATE_DIR"

  # 兼容迁移早期手动备份的 Index.plist.bak-aerial，确保 --restore 可完整恢复原动态壁纸
  if [ ! -f "$WALLPAPER_BAK" ] && [ -f "${wp_plist}.bak-aerial" ]; then
    cp -p "${wp_plist}.bak-aerial" "$WALLPAPER_BAK"
  fi

  if [ ! -f "$wp_plist" ]; then
    echo "  -> 未检测到自定义壁纸配置文件 ($wp_plist)，跳过壁纸转换。"
    return 0
  fi

  # 使用 macOS 自带 JXA (Foundation) 解析当前 Index.plist 是否含有动态航拍视频壁纸 (桌面或锁屏)
  local probe_info had_aerial asset_id
  probe_info="$(/usr/bin/osascript -l JavaScript -e '
ObjC.import("Foundation");
function run(argv) {
    var data = $.NSData.dataWithContentsOfFile($(argv[0]));
    if (!data || data.isNil()) return "0|";
    var fmt = Ref(), err = Ref();
    var root = $.NSPropertyListSerialization.propertyListWithDataOptionsFormatError(data, 0, fmt, err);
    if (!root || root.isNil()) return "0|";
    var js = ObjC.deepUnwrap(root);
    function hasAerial(v) {
        if (!v || typeof v !== "object") return false;
        if (Array.isArray(v)) return v.some(hasAerial);
        if (v.Provider === "default" || v.Provider === "com.apple.wallpaper.choice.aerials") return true;
        for (var k in v) if (hasAerial(v[k])) return true;
        return false;
    }
    function findAssetId(d) {
        if (!d || d.isNil() || !d.isKindOfClass($.NSDictionary.class)) return "";
        var choices = d.objectForKey($("Choices"));
        if (choices && !choices.isNil() && choices.count > 0) {
            var c0 = choices.objectAtIndex(0);
            var cfgData = c0.objectForKey($("Configuration"));
            if (cfgData && !cfgData.isNil() && cfgData.length > 0) {
                var f2 = Ref(), e2 = Ref();
                var inner = $.NSPropertyListSerialization.propertyListWithDataOptionsFormatError(cfgData, 0, f2, e2);
                if (inner && !inner.isNil() && inner.isKindOfClass($.NSDictionary.class)) {
                    var aid = inner.objectForKey($("assetID"));
                    if (aid && !aid.isNil()) return ObjC.unwrap(aid);
                }
            }
        }
        var keys = d.allKeys;
        for (var i = 0; i < keys.count; i++) {
            var res = findAssetId(d.objectForKey(keys.objectAtIndex(i)));
            if (res) return res;
        }
        return "";
    }
    return (hasAerial(js) ? "1" : "0") + "|" + findAssetId(root);
}
' "$wp_plist" 2>/dev/null || echo "0|")"

  had_aerial="${probe_info%%|*}"
  asset_id="${probe_info#*|}"

  if [ "$had_aerial" != "1" ] && ! pgrep -x "WallpaperAerialsExtension" >/dev/null 2>&1; then
    echo "  ✓ 当前桌面与锁屏均已是静态图片壁纸 (0 视频硬解进程常驻，无需重复转换)"
    return 0
  fi

  # 首次转换前备份用户原始动态壁纸配置
  if [ ! -f "$WALLPAPER_BAK" ]; then
    cp -p "$wp_plist" "$WALLPAPER_BAK"
  fi

  # 按优先级定位当前正在使用的原版 4K 航拍 .mov 母片:
  #   1) WallpaperAerialsExtension 当前打开的 .mov 文件句柄
  #   2) Index.plist 中记录的 assetID.mov
  #   3) macOS Tahoe 默认太浩湖航拍 (4C108785-A7BA-422E-9C79-B0129F1D5550.mov) 或最新缓存的 .mov
  local mov_path=""
  mov_path="$(lsof -c WallpaperAerials 2>/dev/null | awk '/\.mov$/{sub(/^[^\/]*/, ""); print; exit}' || true)"
  if [ -z "$mov_path" ] || [ ! -f "$mov_path" ]; then
    if [ -n "$asset_id" ] && [ -f "${videos_dir}/${asset_id}.mov" ]; then
      mov_path="${videos_dir}/${asset_id}.mov"
    elif [ -f "${videos_dir}/4C108785-A7BA-422E-9C79-B0129F1D5550.mov" ]; then
      mov_path="${videos_dir}/4C108785-A7BA-422E-9C79-B0129F1D5550.mov"
    elif [ -d "$videos_dir" ]; then
      mov_path="$(ls -t "${videos_dir}"/*.mov 2>/dev/null | head -n 1 || true)"
    fi
  fi

  local out_img=""
  local pic_dir="${TARGET_HOME}/Pictures"
  mkdir -p "$pic_dir"
  chown "${TARGET_USER}:staff" "$pic_dir" 2>/dev/null || true

  if [ -n "$mov_path" ] && [ -f "$mov_path" ]; then
    local mov_base
    mov_base="$(basename "$mov_path" .mov)"
    if [ "$mov_base" = "4C108785-A7BA-422E-9C79-B0129F1D5550" ]; then
      out_img="${pic_dir}/macOS-Tahoe-Day-4K-Static.png"
    else
      out_img="${pic_dir}/macOS-Aerial-${mov_base}-4K-Static.png"
    fi

    if [ ! -s "$out_img" ]; then
      echo "  -> 正在从原版 4K 航拍母片 (${mov_base}.mov) 无损提取 3840x2160 静态高清帧..."
      local tmp_ql
      tmp_ql="$(mktemp -d /tmp/phx-wp-ql.XXXXXX)"
      chmod 755 "$tmp_ql"
      sudo -u "$TARGET_USER" /usr/bin/qlmanage -t -s 3840 -o "$tmp_ql" "$mov_path" >/dev/null 2>&1 || \
        /usr/bin/qlmanage -t -s 3840 -o "$tmp_ql" "$mov_path" >/dev/null 2>&1 || true
      local gen_png="${tmp_ql}/$(basename "$mov_path").png"
      if [ -s "$gen_png" ]; then
        mv -f "$gen_png" "$out_img"
        chown "${TARGET_USER}:staff" "$out_img" 2>/dev/null || true
        chmod 644 "$out_img"
      fi
      rm -rf "$tmp_ql"
    else
      echo "  -> 复用已提取的原版 4K 无损静态壁纸: $out_img"
    fi
  fi

  # 若离线且本地尚未缓存任何 .mov，则兜底使用系统内置 6K 高清静态壁纸
  if [ -z "$out_img" ] || [ ! -s "$out_img" ]; then
    for fallback_heic in \
      "/System/Library/Desktop Pictures/Sonoma.heic" \
      "/System/Library/Desktop Pictures/Radial Sky Blue.heic" \
      "/System/Library/Desktop Pictures/Mac Blue.heic"; do
      if [ -f "$fallback_heic" ]; then
        out_img="$fallback_heic"
        echo "  -> 本地未找到已下载的航拍 .mov，使用系统内置高清静态壁纸: $out_img"
        break
      fi
    done
  fi

  if [ -z "$out_img" ] || [ ! -f "$out_img" ]; then
    echo "  ! 未找到可用的静态壁纸文件，保留原壁纸不变。" >&2
    return 0
  fi

  # 原子更新 Index.plist: 桌面 + 全部空间 + 外接屏 + 锁屏统一链接至静态壁纸 (杜绝锁屏继续驻留 4K 解码器)
  /usr/bin/osascript -l JavaScript -e '
ObjC.import("Foundation");
function run(argv) {
    var plistPath = argv[0];
    var imgPath = argv[1];
    var nullVal = "$null";
    var oldData = $.NSData.dataWithContentsOfFile($(plistPath));
    if (oldData && !oldData.isNil()) {
        var f0 = Ref(), e0 = Ref();
        var old = $.NSPropertyListSerialization.propertyListWithDataOptionsFormatError(oldData, 0, f0, e0);
        if (old && !old.isNil() && old.isKindOfClass($.NSDictionary.class)) {
            var sd = old.objectForKey($("SystemDefault"));
            if (sd && !sd.isNil()) {
                var lnk = sd.objectForKey($("Linked"));
                if (!lnk || lnk.isNil()) lnk = sd.objectForKey($("Desktop"));
                if (!lnk || lnk.isNil()) lnk = sd.objectForKey($("Idle"));
                if (lnk && !lnk.isNil()) {
                    var cnt = lnk.objectForKey($("Content"));
                    if (cnt && !cnt.isNil() && cnt.objectForKey($("Shuffle"))) {
                        nullVal = cnt.objectForKey($("Shuffle"));
                    }
                }
            }
        }
    }
    var fileUrlStr = $.NSURL.fileURLWithPath($(imgPath)).absoluteString;
    var cfgDict = $({ type: "imageFile", url: { relative: ObjC.unwrap(fileUrlStr) } });
    var err = Ref();
    var cfgData = $.NSPropertyListSerialization.dataWithPropertyListFormatOptionsError(
        cfgDict, $.NSPropertyListBinaryFormat_v1_0, 0, err);
    var now = $.NSDate.date;
    var choice = $({
        Configuration: cfgData,
        Files: $([]),
        Provider: $("com.apple.wallpaper.choice.image")
    });
    var content = $.NSMutableDictionary.dictionary;
    content.setObjectForKey($([choice]), $("Choices"));
    content.setObjectForKey(nullVal, $("EncodedOptionValues"));
    content.setObjectForKey(nullVal, $("Shuffle"));

    var entry = $({
        Linked: $({ Content: content, LastSet: now, LastUse: now }),
        Type: $("linked")
    });
    var root = $({
        AllSpacesAndDisplays: entry,
        Displays: $({}),
        Spaces: $({}),
        SystemDefault: entry
    });
    var outData = $.NSPropertyListSerialization.dataWithPropertyListFormatOptionsError(
        root, $.NSPropertyListBinaryFormat_v1_0, 0, err);
    if (!outData || outData.isNil()) throw new Error("Failed to serialize Index.plist");
    if (!outData.writeToFileAtomically($(plistPath), true)) throw new Error("Failed to write Index.plist");
}
' "$wp_plist" "$out_img"

  chown "${TARGET_USER}:staff" "$wp_plist" 2>/dev/null || true
  printf '%s\n' "$out_img" > "$WALLPAPER_META"

  # 重载 WallpaperAgent 让新静态壁纸立即生效并释放 WallpaperAerialsExtension + VTDecoderXPCService
  killall WallpaperAerialsExtension WallpaperAgent >/dev/null 2>&1 || true
  sleep 2
  # 首次生成静态缓存位图后重启一次 WallpaperImageExtension 以释放一次性缩放缓冲
  if pgrep -x "WallpaperImageExtension" >/dev/null 2>&1; then
    killall WallpaperImageExtension >/dev/null 2>&1 || true
  fi
  echo "  ✓ 已切换为 1:1 同款静态高清壁纸 ($out_img)，后台 4K 动态视频解码进程已彻底释放!"
}

restore_aerial_wallpaper() {
  resolve_target_user
  if [ -z "$TARGET_USER" ] || [ ! -d "$TARGET_HOME" ]; then
    return 0
  fi
  local wp_plist="${TARGET_HOME}/Library/Application Support/com.apple.wallpaper/Store/Index.plist"
  if [ ! -f "$WALLPAPER_BAK" ] && [ -f "${wp_plist}.bak-aerial" ]; then
    cp -p "${wp_plist}.bak-aerial" "$WALLPAPER_BAK"
  fi
  if [ -f "$WALLPAPER_BAK" ] && [ -d "$(dirname "$wp_plist")" ]; then
    cp -p "$WALLPAPER_BAK" "$wp_plist"
    chown "${TARGET_USER}:staff" "$wp_plist" 2>/dev/null || true
    rm -f "$WALLPAPER_BAK" "$WALLPAPER_META"
    killall WallpaperImageExtension WallpaperAgent >/dev/null 2>&1 || true
    echo "  ✓ 已恢复用户原版动态航拍视频壁纸配置!"
  fi
}

apply_wallpaper_only() {
  if [ "$(id -u)" -ne 0 ]; then
    echo "请使用 sudo 运行: sudo bash $0 --static-wallpaper" >&2
    exit 1
  fi
  echo "=================================================================="
  echo " macOS 动态航拍视频壁纸 -> 1:1 同款 4K 无损静态壁纸优化"
  echo "=================================================================="
  print_mem_snapshot "优化前"
  optimize_aerial_wallpaper
  sleep 1
  print_mem_snapshot "优化后"
  echo "=================================================================="
}

apply_optimization() {
  local include_siri_homekit="$1"
  local include_static_wp="$2"
  if [ "$(id -u)" -ne 0 ]; then
    echo "请使用 sudo 运行: sudo bash $0" >&2
    exit 1
  fi
  resolve_target_user
  mkdir -p "$STATE_DIR"

  local total_steps=3
  [ "$include_static_wp" = "1" ] && total_steps=4

  echo "=================================================================="
  if [ "$include_siri_homekit" = "1" ] && [ "$include_static_wp" = "1" ]; then
    echo " macOS 黑苹果内存精简 — 全开极致模式 (标准 + 关 Siri/HomeKit + 同款 4K 静态壁纸)"
  elif [ "$include_siri_homekit" = "1" ]; then
    echo " macOS 黑苹果内存精简 — 进阶模式 (标准安全精简 + 关闭 Siri & HomeKit)"
  elif [ "$include_static_wp" = "1" ]; then
    echo " macOS 黑苹果内存精简 — 标准安全精简 + 同款 4K 静态壁纸 (保留 Siri & HomeKit)"
  else
    echo " macOS 黑苹果内存精简 — 标准安全模式 (保留 Siri/HomeKit 与原壁纸)"
  fi
  echo "=================================================================="
  print_mem_snapshot "优化前"

  echo "[1/${total_steps}] 停用后台媒体 AI 扫描、无效实验框架与遥测崩溃上报服务..."
  local s
  for s in "${SAFE_SYS_DAEMONS[@]}"; do disable_sys_daemon "$s"; done
  for s in "${SAFE_USER_AGENTS[@]}"; do disable_user_agent "$s"; done
  echo "  ✓ 标准安全精简服务已停用并写入 launchd 持久化禁用表"

  local mode_desc=""
  if [ "$include_siri_homekit" = "1" ]; then
    echo "[2/${total_steps}] 停用 Siri 语音助手全家桶与苹果“家庭 (HomeKit)”常驻守护..."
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
    mode_desc="extreme (safe + siri/homekit disabled"
    echo "  ✓ Siri 全家桶与 HomeKit (homed) 已停用"
  else
    if [ -f "$MODE_FILE" ] && grep -q "siri/homekit disabled" "$MODE_FILE" 2>/dev/null; then
      echo "[2/${total_steps}] 检测到切换回保留 Siri 模式，正在重新启用 Siri 与 HomeKit..."
      for s in "${SIRI_HOMEKIT_USER_AGENTS[@]}"; do enable_user_agent "$s"; done
    else
      echo "[2/${total_steps}] 保持 Siri 与苹果“家庭 (HomeKit)”启用状态..."
    fi
    mode_desc="safe (siri/homekit kept"
  fi

  echo "[3/${total_steps}] 优化外置盘 / Windows 分区 Spotlight 重复索引策略 (保留本机聚焦秒搜)..."
  optimize_external_spotlight

  if [ "$include_static_wp" = "1" ]; then
    echo "[4/${total_steps}] 提取并切换 1:1 同款 4K 静态壁纸 (释放后台 4K 动态壁纸硬解进程)..."
    optimize_aerial_wallpaper
    mode_desc="${mode_desc} + static 4K wallpaper)"
  else
    if [ -f "$WALLPAPER_META" ]; then
      mode_desc="${mode_desc} + static 4K wallpaper)"
    else
      mode_desc="${mode_desc})"
    fi
  fi
  printf '%s\n' "$mode_desc" > "$MODE_FILE"

  sleep 1
  print_mem_snapshot "优化后"
  echo "=================================================================="
  echo "完成! 内存精简已即刻生效且重启持久保持。"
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
  echo " 正在恢复 macOS 原厂默认后台服务、Spotlight 与动态壁纸设置..."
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
      sudo -u "$TARGET_USER" defaults delete com.apple.Siri StatusMenuVisible -bool true 2>/dev/null || true
    fi
  fi

  if [ -f "$SPOTLIGHT_LOG" ]; then
    while IFS= read -r vol; do
      [ -d "${vol:-}" ] && mdutil -i on "$vol" >/dev/null 2>&1 || true
    done < "$SPOTLIGHT_LOG"
  fi

  restore_aerial_wallpaper

  rm -f "$DISABLED_LOG" "$SPOTLIGHT_LOG" "$SIRI_PREF_BAK" "$MODE_FILE"
  echo "  ✓ 所有由本脚本修改的系统服务、Siri/HomeKit、分区索引与壁纸设置均已恢复原厂默认!"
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
  if pgrep -x "WallpaperAerialsExtension" >/dev/null 2>&1; then
    local wp_pid wp_rss
    wp_pid="$(pgrep -x "WallpaperAerialsExtension" | head -n 1)"
    wp_rss="$(ps -o rss= -p "$wp_pid" 2>/dev/null | awk '{printf "%.1f MiB", $1/1024}')"
    echo "  动态航拍壁纸: 运行中 (WallpaperAerialsExtension PID ${wp_pid}, RSS ${wp_rss} + 4K 硬解进程)"
  else
    echo "  动态航拍壁纸: 已切换静态壁纸 / 未驻留 4K 视频解码器 (0 MiB)"
  fi
  print_mem_snapshot "当前实时"
  echo ""
  echo "  代表性后台大户运行状态:"
  local p pid rss
  for p in mediaanalysisd photoanalysisd duetexpertd BiomeAgent triald analyticsd assistantd suggestd siriactionsd homed WallpaperAerialsExtension; do
    pid="$(pgrep -x "$p" | head -n 1 || true)"
    if [ -n "$pid" ]; then
      rss="$(ps -o rss= -p "$pid" 2>/dev/null | awk '{printf "%.1f MiB", $1/1024}')"
      printf "    - %-25s : 运行中 (PID %-6s, RSS %s)\n" "$p" "$pid" "$rss"
    else
      printf "    - %-25s : 已停用 / 未驻留 (0 MiB)\n" "$p"
    fi
  done
  echo "=================================================================="
}

show_help() {
  sed -n '2,25p' "$0" | sed 's/^# \{0,1\}//'
}

if [ "$#" -eq 0 ]; then
  echo "=================================================================="
  echo " ThinkBook 21VR / macOS 黑苹果后台内存精简工具 (100% 可逆)"
  echo "=================================================================="
  show_status
  echo ""
  echo "请选择优化档位 (所有选项均可随时通过 --restore 一键还原):"
  echo "  [1] 标准安全精简 (关照片AI扫描/无效实验框架/遥测崩溃上报，保留 Siri、HomeKit 与动态壁纸)"
  echo "  [2] 标准安全精简 + 同款 4K 静态壁纸 (推荐保留 Siri 用户: 壁纸外观 1:1 一致，额外省 ~250 MiB 视频解码内存)"
  echo "  [3] 全开极致省内存模式 (标准精简 + 关闭 Siri & HomeKit + 动态壁纸转同款 4K 静态壁纸)"
  echo "  [4] 标准安全精简 + 关闭 Siri & HomeKit (保留动态航拍视频壁纸)"
  echo "  [5] 仅将当前动态航拍视频壁纸转为 1:1 同款 4K 静态壁纸 (不修改系统服务)"
  echo "  [6] 一键恢复 macOS 原厂默认状态 (含恢复原版动态壁纸, --restore)"
  echo "  [q] 退出不修改"
  printf "请输入选项 [1-6/q] (默认 2): "
  read -r choice
  case "${choice:-2}" in
    1) apply_optimization "0" "0" ;;
    2) apply_optimization "0" "1" ;;
    3) apply_optimization "1" "1" ;;
    4) apply_optimization "1" "0" ;;
    5) apply_wallpaper_only ;;
    6) restore_defaults ;;
    *) echo "已取消，未做任何修改。"; exit 0 ;;
  esac
  exit 0
fi

DO_SAFE=0
DO_SIRI=0
DO_STATIC_WP=0
DO_RESTORE=0
DO_STATUS=0

for arg in "$@"; do
  case "$arg" in
    --safe)
      DO_SAFE=1
      ;;
    --with-siri-homekit)
      DO_SAFE=1
      DO_SIRI=1
      ;;
    --all|--extreme)
      DO_SAFE=1
      DO_SIRI=1
      DO_STATIC_WP=1
      ;;
    --static-wallpaper)
      DO_STATIC_WP=1
      ;;
    --restore)
      DO_RESTORE=1
      ;;
    --status)
      DO_STATUS=1
      ;;
    -h|--help)
      show_help
      exit 0
      ;;
    *)
      echo "未知参数: $arg (运行 --help 查看帮助)" >&2
      exit 2
      ;;
  esac
done

if [ "$DO_STATUS" = "1" ]; then
  show_status
elif [ "$DO_RESTORE" = "1" ]; then
  restore_defaults
elif [ "$DO_SAFE" = "1" ]; then
  apply_optimization "$DO_SIRI" "$DO_STATIC_WP"
elif [ "$DO_STATIC_WP" = "1" ]; then
  apply_wallpaper_only
fi
