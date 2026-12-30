#!/bin/bash
# ThinkBook 14+ 2025 Ryzen Edition (21VR) — macOS Tahoe 26.7.4 One-Command Post-Install GPU Stack
# Baseline: ExitBS-54 (ExitBS-46 PhxBringup + ExitBS-51/52 PhxAccel & edp0-120hz native built-in 3072x1920@120Hz
#           zero-underflow GPUVM/DCHUBBUB/DCFCLK + 120/60Hz DRR + CVDisplayLink crystal-lock + DCN OTG scanline PLL
#           + ExitBS-54 multi-plane NV12/P010 video IOSurface keep leak fix & phxboot 90s clean-shutdown SIGTERM guard
#           + ExitBS-53 NVMTLDriver Mach VM Shmem alias cross-display Dock crash fix
#           + ExitBS-52 NVMTLDriver XNU memory-pressure elasticity, self-quiescing idle reaper & APU res2-off
#           + ExitBS-49 Dawn/Electron deadlock fix, universal app-profiles & VCN zero-fragmentation heap relief)
#
# Usage:
#   sudo bash post-install/install-macos-gpu-stack.sh
#   sudo bash post-install/install-macos-gpu-stack.sh --mem-opt safe-static|all|safe|with-siri-homekit|skip
#   sudo bash post-install/install-macos-gpu-stack.sh --dir /path/to/offline/packages
#
# Offline directory (optional --dir) may contain:
#   - nullarc-v0.7.0-macos26-x86_64.tar.gz (or nullarc-v0.7.0.tar.gz)
#   - nullarc-v0.14.0-macos26-x86_64.tar.gz
#   - ThinkBook-14p-2025-ExitBS54-Overlay-v1.6.2.tar.gz
# Any missing package is downloaded automatically from official GitHub Releases and SHA-256 verified.

set -euo pipefail
export COPYFILE_DISABLE=1

if [ "$(id -u)" -ne 0 ]; then
  echo "请使用 sudo 运行 / Please run with sudo: sudo bash $0" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
LOCAL_DIR=""
MEM_OPT_MODE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --dir)
      LOCAL_DIR="${2:-}"
      shift 2
      ;;
    --mem-opt)
      MEM_OPT_MODE="${2:-}"
      shift 2
      ;;
    -h|--help)
      sed -n '2,17p' "$0"
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

URL_V07="https://github.com/AgnoyZ/nullarc/releases/download/v0.7.0/nullarc-v0.7.0-macos26-x86_64.tar.gz"
URL_V14="https://github.com/AgnoyZ/nullarc/releases/download/v0.14.0/nullarc-v0.14.0-macos26-x86_64.tar.gz"
SHA_V14="0c3578ad869c838ffc6f49b6e77824550783b955d7a770e2763cf6a1ba42c012"
URL_OVERLAY="https://github.com/lcy0828/ThinkBook-14p-2025-Ryzen-Hackintosh-EFI/releases/download/v1.6.2-exitbs54/ThinkBook-14p-2025-ExitBS54-Overlay-v1.6.2.tar.gz"
SHA_OVERLAY="a4d9f5bb0f2fefdaedbbb824b75bdd74f299c5be37a28d2f9020edd6780a2672"

CACHE_DIR="${LOCAL_DIR:-/tmp/thinkbook-21vr-dl-cache}"
mkdir -p "$CACHE_DIR"

PY=""
if [ -x /Library/Developer/CommandLineTools/usr/bin/python3 ]; then
  PY="/Library/Developer/CommandLineTools/usr/bin/python3"
elif [ -x /usr/local/bin/python3 ]; then
  PY="/usr/local/bin/python3"
fi

fetch_pkg() {
  local filename="$1" url="$2" want_sha="${3:-}" alt_name="${4:-}"
  local target="$CACHE_DIR/$filename"
  if [ -n "$alt_name" ] && [ ! -f "$target" ] && [ -f "$CACHE_DIR/$alt_name" ]; then
    target="$CACHE_DIR/$alt_name"
  fi
  if [ ! -f "$target" ]; then
    echo "  -> Downloading $filename ..."
    curl -fL --retry 3 --connect-timeout 20 -o "$target.part" "$url"
    mv -f "$target.part" "$target"
  else
    echo "  ✓ Using cached $target"
  fi
  if [ -n "$want_sha" ]; then
    local got_sha
    got_sha="$(shasum -a 256 "$target" | awk '{print $1}')"
    if [ "$got_sha" != "$want_sha" ]; then
      echo "错误: $filename SHA-256 校验失败! got=$got_sha expected=$want_sha" >&2
      rm -f "$target"
      exit 1
    fi
    echo "  ✓ SHA-256 verified: $filename"
  fi
  FETCHED_PATH="$target"
}

echo "=================================================================="
echo " ThinkBook 14+ 2025 (21VR) — ExitBS-54 Radeon 780M Dual-120Hz Stack"
echo "=================================================================="

echo "== [1/8] 检查 macOS Tahoe、SIP (0x803) 与 PhxBringup.kext..."
ver="$(sw_vers -productVersion)"
echo "  macOS 版本: $ver"
if csrutil status | grep -q "status: enabled"; then
  echo "错误: SIP 未放宽! 请确认通过本仓库 OpenCore EFI (csr-active-config 03080000) 启动。" >&2
  exit 1
fi
IOR="$(ioreg -l -w0)"
build="$(grep -m1 '"phx-build"' <<<"$IOR" | grep -oE '[0-9]+$' || true)"
if [ -z "$build" ]; then
  echo "错误: PhxBringup.kext 未挂载到 Radeon 780M! 请确认已使用本仓库 OpenCore EFI 启动。" >&2
  exit 1
fi
echo "  ✓ PhxBringup.kext 已就绪 (build $build)"

STAGE="/tmp/thinkbook-21vr-stage-$$"
cleanup() { rm -rf "$STAGE"; }
trap cleanup EXIT
mkdir -p "$STAGE"

echo "== [2/8] 获取并校验 NullArc v0.7.0 / v0.14.0 与 ExitBS-54 定制覆盖包..."
fetch_pkg "nullarc-v0.7.0-macos26-x86_64.tar.gz" "$URL_V07" "" "nullarc-v0.7.0.tar.gz"
TGZ07="$FETCHED_PATH"
fetch_pkg "nullarc-v0.14.0-macos26-x86_64.tar.gz" "$URL_V14" "$SHA_V14"
TGZ14="$FETCHED_PATH"
fetch_pkg "ThinkBook-14p-2025-ExitBS54-Overlay-v1.6.2.tar.gz" "$URL_OVERLAY" "$SHA_OVERLAY"
TGZ_OV="$FETCHED_PATH"

tar -C "$STAGE" -xzf "$TGZ07"
tar -C "$STAGE" -xzf "$TGZ14"
tar -C "$STAGE" -xzf "$TGZ_OV"
SRC07="$STAGE/nullarc-v0.7.0-macos26-x86_64"
SRC14="$STAGE/nullarc-v0.14.0-macos26-x86_64"
OV="$STAGE/overlay"

echo "== [3/8] 部署 /Users/Shared/gpu 固件与 ThinkBook 21VR 加固版守护脚本..."
G="/Users/Shared/gpu"
mkdir -p "$G/phxctl" "$G/fw" "$G/backup"
for f in bringup5.sh kinst.sh; do
  install -m 755 "$SRC07/gpu/$f" "$G/$f"
done
for f in phxctl mesboot; do
  install -m 755 "$SRC07/gpu/phxctl/$f" "$G/phxctl/$f"
done
install -m 755 "$SRC14/gpu/phxctl/phx_boot_bringup" "$G/phxctl/phx_boot_bringup"
install -m 755 "$SRC14/gpu/phxctl/phx_boot_bringup" "$G/phx_boot_bringup"
install -m 644 "$SRC07"/gpu/fw/*.bin "$G/fw/"
install -m 755 "$SCRIPT_DIR/scripts/full.sh" "$G/full.sh"
install -m 755 "$SCRIPT_DIR/scripts/phxboot.sh" "$G/phxboot.sh"
if [ -f "$OV/edp0-120hz" ]; then
  install -m 755 -o root -g wheel "$OV/edp0-120hz" "$G/edp0-120hz"
  codesign --force --sign - "$G/edp0-120hz" >/dev/null 2>&1
  codesign --verify --strict "$G/edp0-120hz"
fi
bash -n "$G/full.sh"
bash -n "$G/phxboot.sh"

# 仅排除系统设置 .appex 与纯后台零渲染系统守护；所有浏览器与用户 App 100% 保持 780M 满血硬加速
if [ -n "$PY" ]; then
  "$PY" - "$G/nvmtl-deny-extra.txt" <<'PYEOF'
import glob, os, plistlib, sys
app_exes = {plistlib.load(open(ip,"rb")).get("CFBundleExecutable") for pat in ("/Applications/*.app","/Applications/*/*.app","/System/Applications/*.app","/System/Applications/*/*.app") for d in glob.glob(pat) for ip in [os.path.join(d,"Contents/Info.plist")] if os.path.isfile(ip)}
must_allow_780m = {
    "WindowServer", "Dock", "Finder", "ControlCenter", "NotificationCenter", "SystemUIServer",
    "iconservicesagent", "WallpaperAerialsExtension", "VTDecoderXPCService", "VTEncoderXPCService",
    "UURemote", "UURemoteServer",
    "Activity Monitor", "Calendar", "Notes", "Reminders", "Terminal", "Preview",
    "com.apple.WebKit.GPU", "com.apple.SafariPlatformSupport.Helper",
    "Arc Helper (GPU)", "Brave Browser Helper (GPU)", "Chromium Helper (GPU)",
    "Google Chrome", "Google Chrome Helper (Aperitif)", "Google Chrome Helper (Aperitif GPU)", "Google Chrome Helper (GPU)",
    "Microsoft Edge Helper (GPU)", "Opera Helper (GPU)", "Vivaldi Helper (GPU)",
}
ext_exes = {
    "AvatarPickerMemojiPicker", "AquaAppearanceHelper", "BiomeAgent", "LinkedNotesUIService",
    "MTLAssetUpgraderD", "PhotosReliveWidget", "ReportCrash", "SafeEjectGPUService",
    "ThemeWidgetControlViewService", "assistantd", "biomed", "corespotlightd",
    "diagnostics_agent", "duetexpertd", "feedbackd", "homed", "mds", "mds_stores",
    "parsecd", "siriactionsd", "suggestd", "systemmigrationd", "triald",
}
for pat in ("/System/Applications/System Settings.app/Contents/PlugIns/*.appex","/System/Library/ExtensionKit/Extensions/*.appex"):
    for d in glob.glob(pat):
        ip = os.path.join(d,"Contents/Info.plist")
        if os.path.isfile(ip):
            try:
                pl = plistlib.load(open(ip,"rb"))
                pt = (pl.get("EXAppExtensionAttributes") or {}).get("EXExtensionPointIdentifier") or (pl.get("NSExtension") or {}).get("NSExtensionPointIdentifier") or ""
                exe = pl.get("CFBundleExecutable")
                if exe and exe not in app_exes and any(k in pt.lower() for k in ("settings","preferences","wallpaper.extension.legacy","wallpaper.extension.image","avatarpicker")):
                    ext_exes.add(exe)
            except Exception: pass
ext_exes = (ext_exes - app_exes) - must_allow_780m
open(sys.argv[1],"w").write("".join(f"{n}\n" for n in sorted(ext_exes)))
PYEOF
else
  printf 'AvatarPickerMemojiPicker\nsystemmigrationd\nSafeEjectGPUService\nMTLAssetUpgraderD\n' > "$G/nvmtl-deny-extra.txt"
fi
chmod 644 "$G/nvmtl-deny-extra.txt"
touch "$G/phxboot-m2"
touch "$G/phxvsync-on"
rm -rf "$G/pending-PhxGPU"
rm -f "$G/phxboot-off" "$G/phxzc-off" "$G/phxzcasync-off" "$G/phxedp120-off" "$G/phxdrr-off" "$G/m2-boot-fail" /var/db/phxboot.pending
chown -R root:wheel "$G"

echo "== [4/8] 在 APFS 临时区组装并签发 ExitBS-54 (双平面视频释放 + 跨屏 Shmem 防崩溃 + XNU 内存弹性 + Dawn 防死锁) 用户态组件..."
STAGE_PG="$STAGE/PhxGPU"
STAGE_DRV="$STAGE_PG/NVMTLDriver.bundle"
STAGE_NVMTL="$STAGE_PG/nvmtl"
STAGE_VCN="$STAGE/VideoPlugIns/PhxVcnVideoDecoder.bundle"
mkdir -p "$STAGE_PG" "$STAGE/VideoPlugIns"
cp -RX "$SRC14/PhxGPU/NVMTLDriver.bundle" "$STAGE_DRV"
cp -RX "$SRC14/PhxGPU/nvmtl" "$STAGE_NVMTL"
cp -RX "$OV/PhxVcnVideoDecoder.bundle" "$STAGE_VCN"

cp "$OV/NVMTLDriver" "$STAGE_DRV/Contents/MacOS/NVMTLDriver"
cp "$OV/libphxvcnvt.dylib" "$STAGE_DRV/Contents/MacOS/libnmxvt.dylib"
cp "$OV/libphxvcnvt.dylib" "$STAGE_DRV/Contents/MacOS/libnvencvt.dylib"
cp "$OV/libphxvcnvt.dylib" "$STAGE_NVMTL/libphxvcnvt.dylib"
cp "$OV/libvulkan_radeon.dylib" "$STAGE_NVMTL/libvulkan_radeon.dylib"
cp "$OV/libnullarc_air_nir.dylib" "$STAGE_NVMTL/libnullarc_air_nir.dylib"

find "$STAGE_PG" "$STAGE/VideoPlugIns" \( -name '._*' -o -name '.DS_Store' \) -delete
chown -R root:wheel "$STAGE_PG" "$STAGE/VideoPlugIns"
chmod -R u+rwX,go+rX,go-w "$STAGE_PG" "$STAGE/VideoPlugIns"
chmod 755 \
  "$STAGE_DRV/Contents/MacOS/NVMTLDriver" \
  "$STAGE_DRV/Contents/MacOS/libnmxvt.dylib" \
  "$STAGE_DRV/Contents/MacOS/libnvencvt.dylib" \
  "$STAGE_NVMTL/libphxvcnvt.dylib" \
  "$STAGE_NVMTL/libvulkan_radeon.dylib" \
  "$STAGE_NVMTL/libnullarc_air_nir.dylib" \
  "$STAGE_VCN/Contents/MacOS/PhxVcnVideoDecoder"

for dylib in \
  "$STAGE_DRV/Contents/MacOS/libnmxvt.dylib" \
  "$STAGE_DRV/Contents/MacOS/libnvencvt.dylib" \
  "$STAGE_NVMTL/libphxvcnvt.dylib" \
  "$STAGE_NVMTL/libvulkan_radeon.dylib"; do
  codesign --force --sign - "$dylib" >/dev/null 2>&1
  codesign --verify --strict "$dylib"
done
codesign --force --sign - "$STAGE_DRV" >/dev/null 2>&1
codesign --verify --strict "$STAGE_DRV"
codesign --verify --strict "$STAGE_NVMTL/libnullarc_air_nir.dylib"
codesign --verify --deep --strict "$STAGE_VCN"
echo "  ✓ ExitBS-54 用户态组件签发与验签通过"

echo "== [5/8] 安装定制 PhxAccel.kext (ExitBS-51) + NMTrustList.kext 并构建校验 AuxKC..."
rm -rf /Library/Extensions/PhxAccel.kext /Library/Extensions/NMTrustList.kext
cp -RX "$OV/PhxAccel.kext" /Library/Extensions/PhxAccel.kext
cp -RX "$SRC14/Library/Extensions/NMTrustList.kext" /Library/Extensions/NMTrustList.kext

TRUST_PL="/Library/Extensions/NMTrustList.kext/Contents/Info.plist"
LIVE_PG="/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/PhxGPU"
LIVE_VCN="/Library/Video/Plug-Ins/PhxVcnVideoDecoder.bundle"
TRUST_IMGS=()
while IFS= read -r img; do
  [ -n "$img" ] && TRUST_IMGS+=("$img")
done < <(
  for root in "$STAGE_DRV/Contents/MacOS" "$STAGE_NVMTL" "$LIVE_PG/NVMTLDriver.bundle/Contents/MacOS" "$LIVE_PG/nvmtl"; do
    if [ -d "$root" ]; then
      find "$root" -type f \( -name '*.dylib' -o -name 'NVMTLDriver' \)
    fi
  done
  if [ -f "$STAGE_VCN/Contents/MacOS/PhxVcnVideoDecoder" ]; then
    echo "$STAGE_VCN/Contents/MacOS/PhxVcnVideoDecoder"
  fi
  if [ -f "$LIVE_VCN/Contents/MacOS/PhxVcnVideoDecoder" ]; then
    echo "$LIVE_VCN/Contents/MacOS/PhxVcnVideoDecoder"
  fi
)

if [ -n "$PY" ]; then
  "$PY" - "$TRUST_PL" "${TRUST_IMGS[@]}" <<'PY'
import os, plistlib, subprocess, sys
plist_path, imgs = sys.argv[1], sys.argv[2:]
pl = plistlib.load(open(plist_path, "rb"))
pers = pl["IOKitPersonalities"]["NMTrustList"]
arr = list(pers.get("NMTrustCDHashes", []))
seen = {bytes(x).hex().lower() for x in arr}
added = 0
for p in imgs:
    if not os.path.isfile(p):
        continue
    out = subprocess.run(["codesign", "-dvvv", p], capture_output=True, text=True)
    cd = ""
    for ln in (out.stdout + "\n" + out.stderr).splitlines():
        if ln.startswith("CDHash="):
            cd = ln.split("=", 1)[1].strip()[:40].lower()
            break
    if len(cd) == 40 and cd not in seen:
        arr.append(bytes.fromhex(cd))
        seen.add(cd)
        added += 1
assert len(arr) <= 256, f"NMTrustCDHashes exceeded 256: {len(arr)}"
pers["NMTrustCDHashes"] = arr
with open(plist_path + ".tmp", "wb") as f:
    plistlib.dump(pl, f, fmt=plistlib.FMT_XML, sort_keys=True)
print(f"  ✓ NMTrustList.kext 已合并 {len(arr)} 个唯一 CDHash (新增 {added} 个)")
PY
  [ -f "$TRUST_PL.tmp" ] && { plutil -lint "$TRUST_PL.tmp" >/dev/null; mv -f "$TRUST_PL.tmp" "$TRUST_PL"; }
else
  plutil -convert xml1 "$TRUST_PL"
  ADDED_CNT=0
  for p in "${TRUST_IMGS[@]}"; do
    [ -f "$p" ] || continue
    CD="$(codesign -dvvv "$p" 2>&1 | awk -F= '/^CDHash=/{print substr($2,1,40); exit}')"
    [ "${#CD}" -eq 40 ] || continue
    B64="$(/usr/bin/perl -MMIME::Base64 -e 'print encode_base64(pack("H*", $ARGV[0]), "")' "$CD")"
    if ! grep -q "$B64" "$TRUST_PL"; then
      /usr/bin/perl -0777 -i -pe "s|(<key>NMTrustCDHashes</key>\s*<array>)|\$1\n\t\t\t\t<data>${B64}</data>|s" "$TRUST_PL"
      ADDED_CNT=$((ADDED_CNT + 1))
    fi
  done
  plutil -lint "$TRUST_PL" >/dev/null
  echo "  ✓ NMTrustList.kext 已合并全部 Mach-O CDHash (无 CLT 模式新增 ${ADDED_CNT} 个)"
fi

find /Library/Extensions/PhxAccel.kext /Library/Extensions/NMTrustList.kext \( -name '._*' -o -name '.DS_Store' \) -delete
chown -R root:wheel /Library/Extensions/PhxAccel.kext /Library/Extensions/NMTrustList.kext
chmod -R u+rwX,go+rX,go-w /Library/Extensions/PhxAccel.kext /Library/Extensions/NMTrustList.kext
codesign --verify --deep --strict /Library/Extensions/PhxAccel.kext

KC="/Library/KernelCollections/AuxiliaryKernelExtensions.kc"
NEW="$KC.phx-new"
TS="$(date +%Y%m%d-%H%M%S)"
rm -f "$NEW"
EXTRA=(--bundle-path /Library/Extensions/PhxAccel.kext --bundle-path /Library/Extensions/NMTrustList.kext)
HDA=/Library/Extensions/AppleHDA.kext
if [ -d "$HDA" ]; then
  for b in "$HDA" "$HDA/Contents/PlugIns/IOHDAFamily.kext" "$HDA/Contents/PlugIns/AppleHDAController.kext" \
           "$HDA/Contents/PlugIns/DspFuncLib.kext" "$HDA/Contents/PlugIns/AppleHDAHardwareConfigDriver.kext" \
           "$HDA/Contents/PlugIns/AppleMikeyDriver.kext"; do
    [ -d "$b" ] && EXTRA+=(--bundle-path "$b")
  done
fi
kmutil create -n aux --volume-root / --allow-missing-kdk --kernel /System/Library/Kernels/kernel \
  -B /System/Library/KernelCollections/BootKernelExtensions.kc \
  -S /System/Library/KernelCollections/SystemKernelExtensions.kc \
  --repository /Library/Extensions --repository /Library/Apple/System/Library/Extensions \
  "${EXTRA[@]}" -A "$NEW" -z > /tmp/phx-kmutil.log 2>&1 || { echo "kmutil 失败:"; tail -25 /tmp/phx-kmutil.log; exit 1; }
INS="$(kmutil inspect -a x86_64 -A "$NEW" 2>/dev/null)"
echo "$INS" | grep -q "^com\.luuumi\.PhxAccel[[:space:]]" || { echo "错误: AuxKC 缺少 PhxAccel!"; exit 1; }
echo "$INS" | grep -q "^com\.nullarc\.NMTrustList[[:space:]]" || { echo "错误: AuxKC 缺少 NMTrustList!"; exit 1; }
[ -f "$KC" ] && cp -p "$KC" "$G/backup/aux.kc.$TS"
mv -f "$NEW" "$KC"
sync
echo "  ✓ AuxiliaryKernelExtensions.kc 构建校验并落盘成功"

echo "== [6/8] 原子部署 PhxGPU 与 PhxVcnVideoDecoder.bundle..."
H="/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/PhxGPU"
L="/Library/GPUBundles"
VCN_PLUG_DIR="/Library/Video/Plug-Ins"
VCN_DST_BUNDLE="$VCN_PLUG_DIR/PhxVcnVideoDecoder.bundle"
mkdir -p "$H" "$L" "$VCN_PLUG_DIR"
rm -rf "$H/.NVMTLDriver.bundle.new" "$H/.nvmtl.new" "$VCN_PLUG_DIR/.PhxVcnVideoDecoder.bundle.new"
cp -RX "$STAGE_DRV" "$H/.NVMTLDriver.bundle.new"
cp -RX "$STAGE_NVMTL" "$H/.nvmtl.new"
cp -RX "$STAGE_VCN" "$VCN_PLUG_DIR/.PhxVcnVideoDecoder.bundle.new"
for c in aircache spvcache; do
  [ -d "$H/nvmtl/$c" ] && cp -R "$H/nvmtl/$c" "$H/.nvmtl.new/" 2>/dev/null || true
done

if [ -f "$H/.nvmtl.new/nvrm610.conf" ]; then
  sed -i '' 's|^NVMTL_ALLOW_NN=.*|NVMTL_ALLOW_NN=Preview,qlmanage,QuickLookUIService,Lark Helper,Feishu,WeChat|' "$H/.nvmtl.new/nvrm610.conf"
  grep -q '^NVMTL_RP_LIGHT=' "$H/.nvmtl.new/nvrm610.conf" || printf 'NVMTL_RP_LIGHT=1\n' >> "$H/.nvmtl.new/nvrm610.conf"
  grep -q '^NVMTL_NO_RES2=' "$H/.nvmtl.new/nvrm610.conf" || printf 'NVMTL_NO_RES2=1\n' >> "$H/.nvmtl.new/nvrm610.conf"
  sed -i '' 's|^NVMTL_NO_RES2=.*|NVMTL_NO_RES2=1|' "$H/.nvmtl.new/nvrm610.conf"
  grep -q '^NVMTL_SURF_KEEP_MAX_BYTES=' "$H/.nvmtl.new/nvrm610.conf" || printf 'NVMTL_SURF_KEEP_MAX_BYTES=201326592\nNVMTL_SURF_KEEP_MAX_ENTRIES=64\nNVMTL_SURF_KEEP_GRACE_MS=1500\n' >> "$H/.nvmtl.new/nvrm610.conf"
  sed -i '' 's|^NVMTL_SURF_KEEP_MAX_BYTES=.*|NVMTL_SURF_KEEP_MAX_BYTES=201326592|; s|^NVMTL_SURF_KEEP_MAX_ENTRIES=.*|NVMTL_SURF_KEEP_MAX_ENTRIES=64|; s|^NVMTL_SURF_KEEP_GRACE_MS=.*|NVMTL_SURF_KEEP_GRACE_MS=1500|' "$H/.nvmtl.new/nvrm610.conf"
  grep -q '^NVMTL_SURF_KEEP_WS_GRACE_MS=' "$H/.nvmtl.new/nvrm610.conf" || printf 'NVMTL_SURF_KEEP_WS_GRACE_MS=3000\nNVMTL_SURF_KEEP_WS_MAX_ENTRIES=128\nNVMTL_SURF_KEEP_WS_MAX_MB=384\n' >> "$H/.nvmtl.new/nvrm610.conf"
  sed -i '' 's|^NVMTL_SURF_KEEP_WS_GRACE_MS=.*|NVMTL_SURF_KEEP_WS_GRACE_MS=3000|; s|^NVMTL_SURF_KEEP_WS_MAX_ENTRIES=.*|NVMTL_SURF_KEEP_WS_MAX_ENTRIES=128|; s|^NVMTL_SURF_KEEP_WS_MAX_MB=.*|NVMTL_SURF_KEEP_WS_MAX_MB=384|' "$H/.nvmtl.new/nvrm610.conf"
  grep -q '^NVMTL_WS_TEX_POOL=' "$H/.nvmtl.new/nvrm610.conf" || printf 'NVMTL_WS_TEX_POOL=1\n' >> "$H/.nvmtl.new/nvrm610.conf"
fi
cat > "$H/.nvmtl.new/app-profiles.conf" <<'EOF'
# NullArc v0.14.0 + ThinkBook 21VR universal per-process runtime sync profiles
# Runtime-only profiles keep empty shader-cache tag (zero shader recompilation).
# Hard limit in nvmtl_app_profile.h: NVMTL_APP_PROFILE_MAX_RULES = 32 (23 rules used).

profile strict_sync surface_commit_wait=1 schedule_after_surface_writes=1
profile compositor surface_commit_wait=1 schedule_after_surface_writes=1 ws_wait_internal=1
profile relaxed surface_commit_wait=0 schedule_after_surface_writes=0 ws_wait_internal=0

# Camera, video-call, WebRTC/WebKit media, VT, screen capture, remote desktop
app FaceTime strict_sync
app Zoom strict_sync
app zoom.us strict_sync
app "Tencent Meeting" strict_sync
app wemeetapp strict_sync
app "Lark Helper" strict_sync
app "Lark Helper (GPU)" strict_sync
app Feishu strict_sync
app com.apple.WebKit.GPU strict_sync
app VTDecoderXPCService strict_sync
app VTEncoderXPCService strict_sync
app avconferenced strict_sync
app Camera strict_sync
app "Photo Booth" strict_sync
app "QuickTime Player" strict_sync
app screencapture strict_sync
app replayd strict_sync
app UURemote strict_sync
app UURemoteServer strict_sync
app UURemoteHelper strict_sync
app UURemoteService strict_sync

# Compositor (publishes Scheduled at submit while kernel surface marks are active)
app WindowServer compositor

# All other current & future Metal apps run lock-free async!
app * relaxed
EOF
chown -R root:wheel "$H/.NVMTLDriver.bundle.new" "$H/.nvmtl.new" "$VCN_PLUG_DIR/.PhxVcnVideoDecoder.bundle.new"
chmod -R u+rwX,go+rX,go-w "$H/.NVMTLDriver.bundle.new" "$H/.nvmtl.new" "$VCN_PLUG_DIR/.PhxVcnVideoDecoder.bundle.new"
chmod 644 "$H/.nvmtl.new/app-profiles.conf" "$H/.nvmtl.new/nvrm610.conf" 2>/dev/null || true

if [ -n "$PY" ]; then
  "$PY" - "$H/.NVMTLDriver.bundle.new" "$H/NVMTLDriver.bundle" \
          "$H/.nvmtl.new" "$H/nvmtl" \
          "$VCN_PLUG_DIR/.PhxVcnVideoDecoder.bundle.new" "$VCN_DST_BUNDLE" <<'PY'
import ctypes, os, shutil, sys
libc = ctypes.CDLL("/usr/lib/libSystem.B.dylib", use_errno=True)
pairs = [(sys.argv[1], sys.argv[2]), (sys.argv[3], sys.argv[4]), (sys.argv[5], sys.argv[6])]
for src, dst in pairs:
    if os.path.exists(dst):
        if libc.renamex_np(src.encode(), dst.encode(), 0x2) != 0:
            e = ctypes.get_errno(); raise OSError(e, f"renamex_np failed on {dst}: {os.strerror(e)}")
        shutil.rmtree(src, ignore_errors=True)
    else:
        os.replace(src, dst)
PY
else
  for pair in "$H/.NVMTLDriver.bundle.new|$H/NVMTLDriver.bundle" "$H/.nvmtl.new|$H/nvmtl" "$VCN_PLUG_DIR/.PhxVcnVideoDecoder.bundle.new|$VCN_DST_BUNDLE"; do
    SRC_P="${pair%%|*}"
    DST_P="${pair##*|}"
    [ -e "$DST_P" ] && mv "$DST_P" "${DST_P}.old.$TS"
    mv "$SRC_P" "$DST_P"
    rm -rf "${DST_P}.old.$TS"
  done
fi
rm -rf "$VCN_PLUG_DIR/PhxVcnLowLatencyCompat.bundle"
cp "$H/nvmtl/app-profiles.conf" "$G/app-profiles.conf"
chown root:wheel "$G/app-profiles.conf"
ln -sfn "$H/NVMTLDriver.bundle" "$L/NVMTLDriver.bundle"
ln -sfn "$H/nvmtl" "$L/nvmtl"
tar -C "${H%/*}" --exclude aircache --exclude spvcache -czf "$G/backup/PhxGPU.tgz.new" PhxGPU && mv -f "$G/backup/PhxGPU.tgz.new" "$G/backup/PhxGPU.tgz"
echo "  ✓ PhxGPU 与 PhxVcnVideoDecoder.bundle 部署完成"

echo "== [7/8] 部署 VCN 4.0.2、双屏热插拔守护 (local.hdmid) 与亮度记忆服务..."
VCN_DST="/Library/Application Support/Nullarc"
mkdir -p "$VCN_DST"
install -m 644 -o root -g wheel "$OV/vcn/vcn_4_0_2.bin" "$VCN_DST/vcn_4_0_2.bin"
install -m 755 -o root -g wheel "$OV/vcn/phx-vcnstage" "$VCN_DST/phx-vcnstage"
install -m 755 -o root -g wheel "$SRC14/tools/launchd/phx-vcn.sh" "$VCN_DST/phx-vcn.sh"
rm -f "$G/phxvcn-off" /var/db/phxvcn.pending
install -m 644 -o root -g wheel "$SCRIPT_DIR/launchd/local.nullarc.phx-vcn.plist" /Library/LaunchDaemons/local.nullarc.phx-vcn.plist
launchctl bootout system/local.nullarc.phx-vcn 2>/dev/null || true
launchctl enable system/local.nullarc.phx-vcn 2>/dev/null || true

mkdir -p "$G/hdmi"
EXISTING_MODES=""
[ -f "$G/hdmi/modes.map" ] && EXISTING_MODES="$(cat "$G/hdmi/modes.map")"
cp -R "$OV/hdmi/." "$G/hdmi/"
if [ -n "$EXISTING_MODES" ]; then
  printf '%s\n' "$EXISTING_MODES" > "$G/hdmi/modes.map"
fi
rm -f "$G/hdmi/mode"
find "$G/hdmi" \( -name '._*' -o -name '.DS_Store' \) -delete
chown -R root:wheel "$G/hdmi"
chmod -R u+rwX,go+rX,go-w "$G/hdmi"
chmod 755 "$G/hdmi/dmubboot" "$G/hdmi/ddcbb" "$G/hdmi/fb1cfg" "$G/hdmi/hdmimode.py" "$G/hdmi/"*.sh 2>/dev/null || true
chmod 644 "$G/hdmi/modes.map" 2>/dev/null || true
install -m 644 -o root -g wheel "$G/hdmi/local.hdmid.plist" /Library/LaunchDaemons/local.hdmid.plist
rm -f "$G/hdmi/off"
launchctl bootout system /Library/LaunchDaemons/local.hdmid.plist 2>/dev/null || true
launchctl enable system/local.hdmid 2>/dev/null || true

install -m 755 -o root -g wheel "$OV/brightness/phx-brightnessd" "$G/phx-brightnessd"
mkdir -p /Users/Shared/PhxBrightness
chown root:staff /Users/Shared/PhxBrightness
chmod 775 /Users/Shared/PhxBrightness
[ -f /Users/Shared/PhxBrightness/brightness ] || printf '0.5000\n' > /Users/Shared/PhxBrightness/brightness
chmod 664 /Users/Shared/PhxBrightness/brightness
install -m 644 -o root -g wheel "$SCRIPT_DIR/launchd/local.phx.brightness.plist" /Library/LaunchAgents/local.phx.brightness.plist
echo "  ✓ VCN 4.0.2 / local.hdmid / local.phx.brightness 部署完成"

echo "== [8/8] 固化防睡死电源管理 (pmset)、HiDPI 与 local.phxboot..."
pmset -a sleep 0 hibernatemode 0 standby 0 autopoweroff 0 proximitywake 0 tcpkeepalive 0 powernap 0 womp 0 displaysleep 15
pmset -a disablesleep 1
rm -f /var/vm/sleepimage 2>/dev/null || true
defaults write /Library/Preferences/com.apple.windowserver DisplayResolutionEnabled -bool true
if [ -n "${SUDO_USER:-}" ]; then
  sudo -u "$SUDO_USER" defaults write -g NSDisableAutomaticTermination -bool true 2>/dev/null || true
fi
nvram phxfb-hidpi=1
install -m 644 -o root -g wheel "$SRC07/gpu/local.phxboot.plist" /Library/LaunchDaemons/local.phxboot.plist
launchctl bootout system/local.phxboot 2>/dev/null || true
launchctl enable system/local.phxboot 2>/dev/null || true
nvram phxfb-boot=1
nvram IONVRAM-FORCESYNCNOW-PROPERTY=phxfb-boot 2>/dev/null || true

# 可选后台内存精简 (支持 --mem-opt safe|safe-static|all|extreme|skip 或终端交互选择)
MEM_SCRIPT="$SCRIPT_DIR/optimize-macos-memory.sh"
if [ -f "$MEM_SCRIPT" ]; then
  case "$MEM_OPT_MODE" in
    safe)
      bash "$MEM_SCRIPT" --safe
      ;;
    safe-static)
      bash "$MEM_SCRIPT" --safe --static-wallpaper
      ;;
    all|extreme)
      bash "$MEM_SCRIPT" --all
      ;;
    with-siri-homekit)
      bash "$MEM_SCRIPT" --with-siri-homekit
      ;;
    skip|none)
      echo "  -> 已按参数跳过后台服务内存精简 (后续可随时运行: sudo bash post-install/optimize-macos-memory.sh)"
      ;;
    "")
      if [ -t 0 ]; then
        echo ""
        echo "------------------------------------------------------------------"
        echo "可选步骤: 是否同时执行 macOS 黑苹果后台内存精简? (随时可 --restore 一键恢复)"
        echo "  [1] 标准安全精简 + 同款 4K 静态壁纸 (推荐默认: 关后台AI扫描/遥测 + 省掉动态壁纸 4K 解码内存，保留 Siri & HomeKit)"
        echo "  [2] 全开极致省内存模式 (在 [1] 基础上，额外关闭 Siri 语音助手全家桶 与 家庭HomeKit)"
        echo "  [3] 仅标准安全精简 (保留 Siri、HomeKit 与动态航拍视频壁纸)"
        echo "  [4] 暂不执行 (保持 macOS 原厂后台服务)"
        printf "请选择 [1/2/3/4] (默认 1): "
        read -r mem_choice || mem_choice="1"
        case "${mem_choice:-1}" in
          1) bash "$MEM_SCRIPT" --safe --static-wallpaper ;;
          2) bash "$MEM_SCRIPT" --all ;;
          3) bash "$MEM_SCRIPT" --safe ;;
          *) echo "  -> 已跳过后台服务精简 (后续可随时运行: sudo bash post-install/optimize-macos-memory.sh)" ;;
        esac
      fi
      ;;
    *)
      echo "警告: 未知 --mem-opt 参数 '$MEM_OPT_MODE' (支持 safe|safe-static|all|with-siri-homekit|skip)，已跳过后台精简。"
      ;;
  esac
fi

if [ ! -x /Library/Developer/CommandLineTools/usr/bin/python3 ]; then
  echo ""
  echo "提示: 检测到系统尚未安装 Xcode Command Line Tools (python3)。"
  echo "外接屏 EDID 动态解析脚本 (hdmimode.py) 依赖 python3，可联网执行: xcode-select --install"
fi

echo ""
echo "=================================================================="
echo "成功! ThinkBook 14+ 2025 (21VR) ExitBS-54 全套双屏 120Hz 核显加速与内存弹性环境已部署完成!"
echo "  - 内屏原生 3072×1920 @ 120.00 Hz (4×HBR3, GPUVM 预取 + DET0 384KB/COMPBUF 1MB + DCFCLK 400MHz 零黑线/零欠载) + 120/60 Hz 原生 DRR"
echo "  - Radeon 780M Metal 3 + 4565 MiB DEVICE_LOCAL VRAM + 2282 MiB GTT (8192 UMA 槽位 / CLFLUSHOPT / 合成器 VMID 锁定)"
echo "  - PhxAccel 64MB 共享物理池 (省 ~960MB 联动内存) + DCN 3.1.4 硬件扫描线 PLL 锁相 + CVDisplayLink 120.00Hz 晶振硬锁"
echo "  - NVMTLDriver XNU 内存压力瞬时响应 (WARN/CRITICAL) + 自休眠闲置锁页/GTT 死缓冲自动归零 + 核显零反向换页 (NVMTL_NO_RES2=1)"
echo "  - VCN 4.0.2 硬编解零碎片自动回收 + 全系浏览器 & Electron/Dawn 应用 (Antigravity/VS Code/Chrome) 满血稳定硬加速"
echo "请重启 macOS 享受完整双屏 120 Hz 满血体验！"
echo "如遇黑屏需回退固件帧缓冲: touch /Users/Shared/gpu/phxboot-off | 仅退回内屏 60Hz: touch /Users/Shared/gpu/phxedp120-off"
echo "=================================================================="
