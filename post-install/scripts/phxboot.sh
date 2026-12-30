#!/bin/bash
# Once per boot (LaunchDaemon local.phxboot): GPU bring-up and the Metal accelerator claim; when PhxAMDFB took the panel
# (M2) also the display arming, before WindowServer opens the panel. PhxAMDFB holds the GPU busy from boot until this
# script releases it (or its 120 s timer does), so GPUWrangler publishes the GPU with its accelerator and WindowServer
# composites on the 780M from its first start. Fail-safes: a boot whose previous attempt never finished skips everything,
# turns itself off and leaves PhxAMDFB off (the marker survives a hang); WindowServer crashing 3 times in 90 s is taken
# off the GPU; NVRAM phxfb-boot is armed again only after a good M2 boot and only while $G/phxboot-m2 exists.
# Kill switches: $G/phxboot-off (full GPU bringup), $G/phxedp120-off (built-in 120Hz), $G/phxdrr-off (120/60Hz DRR).
G=/Users/Shared/gpu; export HOME=/Users/Shared
LOG=/var/log/phxboot.log; MARK=/var/db/phxboot.pending; OFF=$G/phxboot-off; ZCOFF=$G/phxzc-off; M2FAIL=$G/m2-boot-fail
ALLOW=/Library/GPUBundles/nvmtl-allow.txt; DR=/Library/Logs/DiagnosticReports
exec >>"$LOG" 2>&1
echo "== $(date '+%F %T') phxboot"
# A macOS update rebuilds CoreTypes.bundle/Contents/Library and deletes PhxGPU (the Metal plugin + Mesa): without it
# WindowServer asserts "Failed to create MetalDevice" (seen on 26.7.2 -> 26.7.3). Put it back from the copy that
# install.sh and the end of every good boot keep in $PGT, before WindowServer looks for the Metal device.
PG=/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/PhxGPU; PGT=$G/backup/PhxGPU.tgz; RESTORED=0
if [ ! -e $PG/NVMTLDriver.bundle/Contents/MacOS/NVMTLDriver ] && [ -f $PGT ]; then
    tar -C ${PG%/*} -xzf $PGT && RESTORED=1 && echo "PhxGPU was missing (macOS update?): restored from $PGT"
fi
if [ -d "$G/pending-PhxGPU/NVMTLDriver.bundle" ] && \
   codesign --verify --strict "$G/pending-PhxGPU/NVMTLDriver.bundle" >/dev/null 2>&1; then
    _py=/Library/Developer/CommandLineTools/usr/bin/python3
    [ -x "$_py" ] || _py=/usr/local/bin/python3
    rm -rf "$PG/.NVMTLDriver.bundle.pend" "$PG/.nvmtl.pend"
    cp -RX "$G/pending-PhxGPU/NVMTLDriver.bundle" "$PG/.NVMTLDriver.bundle.pend"
    [ -d "$G/pending-PhxGPU/nvmtl" ] && cp -RX "$G/pending-PhxGPU/nvmtl" "$PG/.nvmtl.pend"
    chown -R root:wheel "$PG/.NVMTLDriver.bundle.pend" "$PG/.nvmtl.pend" 2>/dev/null || true
    if [ -x "$_py" ]; then
        "$_py" - "$PG" <<'PY' && rm -rf "$G/pending-PhxGPU" && echo "applied staged pending-PhxGPU update before WindowServer"
import ctypes, os, shutil, sys
pg = sys.argv[1]
libc = ctypes.CDLL("/usr/lib/libSystem.B.dylib", use_errno=True)
for s, d in [(".NVMTLDriver.bundle.pend", "NVMTLDriver.bundle"), (".nvmtl.pend", "nvmtl")]:
    sp, dp = os.path.join(pg, s), os.path.join(pg, d)
    if not os.path.exists(sp):
        continue
    if os.path.exists(dp):
        if libc.renamex_np(sp.encode(), dp.encode(), 0x2) != 0:
            e = ctypes.get_errno(); raise OSError(e, os.strerror(e))
        shutil.rmtree(sp, ignore_errors=True)
    else:
        os.replace(sp, dp)
PY
    else
        rm -rf "$PG/NVMTLDriver.bundle.old" "$PG/nvmtl.old"
        mv "$PG/NVMTLDriver.bundle" "$PG/NVMTLDriver.bundle.old" && mv "$PG/.NVMTLDriver.bundle.pend" "$PG/NVMTLDriver.bundle"
        [ -d "$PG/.nvmtl.pend" ] && mv "$PG/nvmtl" "$PG/nvmtl.old" && mv "$PG/.nvmtl.pend" "$PG/nvmtl"
        rm -rf "$PG/NVMTLDriver.bundle.old" "$PG/nvmtl.old" "$G/pending-PhxGPU"
        echo "applied staged pending-PhxGPU update before WindowServer"
    fi
    [ -f "$PG/nvmtl/app-profiles.conf" ] && cp -f "$PG/nvmtl/app-profiles.conf" "$G/app-profiles.conf" && chown root:wheel "$G/app-profiles.conf" && chmod 644 "$G/app-profiles.conf" 2>/dev/null || true
    rm -rf "$PG/.NVMTLDriver.bundle.pend" "$PG/.nvmtl.pend" 2>/dev/null || true
fi
release() { sysctl -w debug.phxfb_hold=0 >/dev/null 2>&1; }
# NVRAM changes reach flash on a clean shutdown only, unless forced: the arming written after a good boot was lost when
# the battery ran out overnight, and the next boot left WindowServer on the firmware framebuffer (2026-10-22)
nv_commit() { nvram IONVRAM-FORCESYNCNOW-PROPERTY=phxfb >/dev/null 2>&1; }
apps_only() { printf '# phxboot: Metal for the built-in test tools only\n' > $ALLOW; }
# every process gets the Metal device; WindowServer too once the accelerator is armed (NullMoth's own default list).
# Denied ("-name", before "*"): the background neural-network users. mediaanalysisd (Photos analysis, which starts by
# itself on an idle Mac on power) ran Espresso convolution kernels and hung the GPU within seconds (2026-10-21), and
# Spotlight and photoanalysisd load the same MPS/Espresso kernels; on the CPU they only take longer.
# iconservicesagent was denied once too, for flat yellow/green icons; that was the plugin's storage-texture aliasing
# (fixed 2026-10-21).
DENY="mediaanalysisd photoanalysisd Spotlight"
all_apps() { { printf '# phxboot: Metal for every app%s\n' "$1"; for d in $DENY; do printf -- '-%s\n' "$d"; done; [ -f $G/nvmtl-deny-extra.txt ] && sed 's/^/-/' $G/nvmtl-deny-extra.txt
               printf '*\n'; [ -z "$2" ] || printf '%s\n' "$2"; } > $ALLOW; }
# PhxAMDFB without the arming leaves the panel black:
# - Right after a PhxGPU restore, keep M2 armed for one reboot so WindowServer starts with PhxGPU in place.
# - On a transient pre-display bringup failure ("NMXAccel did not start", e.g. one-off AMD PSP LOAD_IP_FW refusal),
#   allow strictly 1 automatic warm-reboot retry (tracked by $M2FAIL) while keeping $G/phxboot-m2 and re-arming
#   one-shot NVRAM phxfb-boot=1; on the 2nd consecutive failure, or any WindowServer crash/early-open/missing kext,
#   permanently disarm M2 (delete phxfb-boot & $G/phxboot-m2) and reboot into the safe firmware framebuffer.
m2_fail() {
    if [ $RESTORED = 1 ]; then  # WindowServer was faster than the restore: try M2 once more with PhxGPU in place
        echo "M2 failed ($1) right after the PhxGPU restore: rebooting with M2 kept"
        apps_only; sysctl -w debug.phxfb_zerocopy=0 debug.nvaccel_iop_flip=0 debug.phxagdc=0 >/dev/null 2>&1 || true
        [ -e "$G/phxboot-m2" ] && { nvram phxfb-boot=1; nv_commit; }
        rm -f "$MARK"; sync; ${PHX_REBOOT:-shutdown -r now}; exit 0
    fi
    if [ "$1" = "NMXAccel did not start" ] && [ -e "$G/phxboot-m2" ] && [ ! -e "$M2FAIL" ]; then
        echo "M2 failed ($1) [attempt 1/2]: keeping PhxAMDFB armed for one automatic warm-reboot retry"
        apps_only; sysctl -w debug.phxfb_zerocopy=0 debug.nvaccel_iop_flip=0 debug.phxagdc=0 >/dev/null 2>&1 || true
        date '+%F %T' > "$M2FAIL"
        nvram phxfb-boot=1; nv_commit
        rm -f "$MARK"; sync; ${PHX_REBOOT:-shutdown -r now}; exit 0
    fi
    if [ -e "$M2FAIL" ]; then
        echo "M2 failed ($1) [attempt 2/2]: retry exhausted, PhxAMDFB off, rebooting"
    else
        echo "M2 failed ($1): PhxAMDFB off, rebooting"
    fi
    apps_only; sysctl -w debug.phxfb_zerocopy=0 debug.nvaccel_iop_flip=0 >/dev/null 2>&1
    sysctl -w debug.phxagdc=0 >/dev/null 2>&1
    nvram -d phxfb-boot; nv_commit; rm -f "$MARK" "$M2FAIL" $G/phxboot-m2; sync; ${PHX_REBOOT:-shutdown -r now}; exit 0
}
# PhxAMDFB comes from the Aux KC and takes ~2.5s inside start() to measure 60Hz refresh before installing debug.phxagdc.
# Wait until EITHER PhxAMDFB is registered+active WITH debug.phxagdc (real M2=1), OR IONDRVFramebuffer is registered+active
# (real M2=0 after PhxAMDFB declined phxfb-boot). Never exit early during PhxAMDFB::start()!
fb_is_phx() {
    ioreg -rc PhxAMDFB -d0 | grep -q 'class PhxAMDFB, .*, registered, .*active' && sysctl -n debug.phxagdc >/dev/null 2>&1
}
wait_fb() {
    for i in $(seq 1 90); do
        if fb_is_phx; then
            break
        fi
        if ioreg -rc IONDRVFramebuffer -d0 | grep -q 'class IONDRVFramebuffer, .*, registered, .*active'; then
            sleep 1
            break
        fi
        sleep 1
    done
}
if [ -e "$OFF" ]; then echo "kill switch present: nothing to do"; release; exit 0; fi
if [ -e "$MARK" ]; then
    echo "previous attempt did not finish: phxboot and PhxAMDFB off"
    touch "$OFF"; rm -f "$MARK" "$M2FAIL"; nvram -d phxfb-boot; nv_commit; sync
    wait_fb; fb_is_phx && { echo "PhxAMDFB took the panel: rebooting"; ${PHX_REBOOT:-shutdown -r now}; }
    release; exit 0
fi
for i in $(seq 1 60); do ioreg -l | grep -q '"phx-build"' && break; sleep 1; done
wait_fb
M2=0; M2_HEALTHY=0; _boot_sp=""
boot_sleep() {
    sleep "$1" </dev/null >/dev/null 2>&1 & _boot_sp=$!
    wait "$_boot_sp" 2>/dev/null || true
    _boot_sp=""
}
# Clean shutdown / reboot (launchd SIGTERM) during the ~90 s startup watch is NOT a kernel/GPU hang:
# clear this boot's pending marker so the next boot does not trip $OFF (phxboot-off), and if M2 has
# already proven healthy (frames presented on 780M, zero WindowServer crashes, zero ZC faults), re-arm
# one-shot NVRAM phxfb-boot=1 that PhxAMDFB::start() consumed at boot start.
on_boot_term() {
    trap - TERM INT HUP
    [ -n "$_boot_sp" ] && kill "$_boot_sp" 2>/dev/null || true
    if [ "$M2" = 1 ] && [ "$M2_HEALTHY" = 1 ] && [ -e "$G/phxboot-m2" ] && [ ! -e "$OFF" ]; then
        local _n=0
        if [ -n "${before:-}" ] && [ -d "$DR" ]; then
            _n=$(( $(ls "$DR" 2>/dev/null | grep -c '^WindowServer[-_]' || true) - before ))
        fi
        if [ "$_n" -le 0 ] && \
           [ "$(sysctl -n debug.nvaccel_iop_ok 2>/dev/null || echo 0)" -gt 0 ] && \
           [ "$(sysctl -n debug.phxfb_zc_faults 2>/dev/null || echo 0)" = "0" ]; then
            nvram phxfb-boot=1 >/dev/null 2>&1 && { nv_commit; echo "clean shutdown during startup watch: PhxAMDFB re-armed for next boot"; }
        fi
    fi
    if [ -e "$MARK" ]; then
        echo "phxboot: terminated by signal during startup window; clearing $MARK"
        rm -f "$MARK"
    fi
    release
    sync
    exit 0
}
fb_is_phx && M2=1
ioreg -l | grep -q '"phx-build"' || { [ $M2 = 1 ] && m2_fail "PhxBringup not loaded"; echo "PhxBringup not loaded"; exit 0; }
echo "PhxAMDFB on the panel: $M2"
trap on_boot_term TERM INT HUP
touch "$MARK"; sync
apps_only
MC=1 CS=1 ADOPT=1 GFX=1 AG=1 bash $G/full.sh kiqsched | grep -E "^compute:|^gfx:|adopt"
$G/phxctl/mesboot claim
# no BO cache flushing per submit/wait (the GPU maps system memory snooped): 41 fps window drag instead of 13, and no
# artifacts seen (2026-10-20)
sysctl -w debug.phxbos_flush=0 >/dev/null 2>&1
sysctl -w debug.nvaccel_iop_flip=0 debug.phxfb_zerocopy=0 >/dev/null 2>&1 || true
for i in $(seq 1 20); do ioreg -rc NMXAccel -d0 | grep -q NMXAccel && break; sleep 1; done
if ! ioreg -rc NMXAccel -d0 | grep -q NMXAccel; then
    [ $M2 = 1 ] && m2_fail "NMXAccel did not start"
    echo "NMXAccel did not start"; release; rm -f "$MARK" "$M2FAIL"; exit 0
fi
# Wait for NMXAccel::start() to finish installing debug.nvaccelfb AND withholding MetalPluginName.
# In PhxAccel (nvrm-accel.cpp:1031-1035), nvaccelInstallSysctl() runs ~300ms BEFORE removeProperty("MetalPluginName").
# Calling debug.nvaccelfb=1 inside that window grows framebuffer count 0->2 while fMetalPlugin is still NULL,
# then start() permanently deletes MetalPluginName for the whole boot -> WindowServer SIGABRT in CoreDisplay (2026-12-25 13:02).
for _w in $(seq 1 20); do
    if sysctl -n debug.nvaccelfb >/dev/null 2>&1 && ! ioreg -rc NMXAccel -d0 | grep -q '"MetalPluginName"'; then
        break
    fi
    sleep 0.5
done
if [ $M2 = 1 ] && ! fb_is_phx; then
    echo "WARN: PhxAMDFB/PhxAGDC not active on panel; demoting M2 -> 0 (safe firmware framebuffer)"
    M2=0
elif [ $M2 = 0 ] && fb_is_phx; then
    echo "WARN: PhxAMDFB/PhxAGDC finished publishing late; promoting M2 -> 1"
    M2=1
fi
if [ $M2 = 1 ]; then
    sysctl -w debug.nvaccelfb=1 >/dev/null; sleep 1
    if ! ioreg -rc NMXAccel -d0 | grep -q '"MetalPluginName"'; then
        echo "WARN: MetalPluginName missing after debug.nvaccelfb=1; retrying once"
        sleep 1
        sysctl -w debug.nvaccelfb=1 >/dev/null 2>&1 || true
    fi
    sysctl -w debug.nvaccel_iop=1 >/dev/null; sysctl -w debug.nvaccelfb=3 >/dev/null; sleep 1
    sysctl -w debug.phxagdc=1 >/dev/null; sleep 1
    # frames copied with SSE streaming loads (XMM saved around them): 1.0 ms a frame against 2.1 (2026-10-20)
    sysctl -w debug.nvaccel_iop_sse=1 >/dev/null
    # a copied frame completes on the next VBL tick, as a flip latches: fewer frames presented twice within one refresh
    # and then a skipped one (2026-10-21)
    sysctl -w debug.nvaccel_iop_vsync=1 >/dev/null 2>&1
    all_apps "; WindowServer composites on the 780M (armed only)" '!WindowServer'
    # WindowServer's process starts early but opens the panel only once GPUWrangler publishes the GPU, which the busy
    # hold delays. A panel opened before the arming (the hold timed out) stays black, and a restarted WindowServer then
    # asserts in CoreDisplay_CreateDisplayForCGXDisplayDevice and hangs: no way back but a reboot.
    ioreg -rc PhxAMDFB -d2 | grep -q IOFramebufferUserClient && m2_fail "WindowServer opened the panel before the arming"

    # ExitBS-51: Pre-initialize DCN 3.1.4 DMUB firmware & switch built-in eDP0 to native 3072x1920 @ 120 Hz
    # BEFORE release() so WindowServer opens Head 0 natively at 120 Hz from Frame 1 (zero mode-switch flicker).
    # On any failure or non-21VR panel, edp0-120hz auto-rolls back to 60 Hz and boot proceeds normally.
    _early_lock=0
    for _w in $(seq 1 100); do
        if mkdir /tmp/hdmid.lock 2>/dev/null; then _early_lock=1; break; fi
        sleep 0.1
    done
    if [ "$_early_lock" = 1 ]; then
        if [ ! -e "$G/phxdmub-off" ] && [ ! -e "$G/hdmi/off" ] && [ -x "$G/hdmi/dmubboot" ] && [ -f "$G/hdmi/dcn_3_1_4_dmcub.bin" ] && [ -f "$G/hdmi/vbios.bin" ]; then
            _r36a3=$($G/phxctl/phxctl regs 0x36a3 2>/dev/null | awk '/^0x/{print $2}')
            _r36a4=$($G/phxctl/phxctl regs 0x36a4 2>/dev/null | awk '/^0x/{print $2}')
            if [ "$_r36a3" != "0x00000003" ] || [ "$_r36a4" != "0x08006500" ]; then
                ( cd "$G/hdmi" && \
                  $G/phxctl/phxctl loadfw dcn_3_1_4_dmcub.bin 256 350368 51 0x900000 >/dev/null 2>&1 && \
                  ./dmubboot start vbios.bin >/dev/null 2>&1 && \
                  ./streams.sh >/dev/null 2>&1 ) && \
                  echo "pre-initialized DCN 3.1.4 DMUB firmware before release" || \
                  echo "WARN: early DMUB pre-init failed (will retry safely later)"
            fi
        fi
        if [ ! -e "$G/phxedp120-off" ] && [ -x "$G/edp0-120hz" ]; then
            if $G/edp0-120hz boot; then
                if sysctl -w debug.phxfb_reprobe=1 >/dev/null 2>&1; then
                    _mhz=$(sysctl -n debug.phxfb_reprobe 2>/dev/null || echo 0)
                    echo "eDP0 120Hz armed before WindowServer: PhxAMDFB=${_mhz} mHz"
                    if [ "${_mhz:-0}" -ge 115000 ] && [ ! -e "$G/phxdrr-off" ]; then
                        sysctl -w debug.phxfb_drr=1 >/dev/null 2>&1 && echo "eDP0 DRR 120Hz/60Hz mode twins enabled" || true
                    fi
                else
                    echo "WARN: debug.phxfb_reprobe=1 failed; restoring eDP0 60Hz to keep kernel & panel in sync"
                    $G/edp0-120hz restore >/dev/null 2>&1 || true
                fi
            else
                echo "WARN: edp0-120hz boot skipped or rolled back; continuing cleanly at 60 Hz"
            fi
        fi
        rmdir /tmp/hdmid.lock 2>/dev/null || true
    fi
    ioreg -rc PhxAMDFB -d2 | grep -q IOFramebufferUserClient && m2_fail "WindowServer opened the panel before the arming"

    # crash reports and watchdog spins (WindowServer_..._userspace_watchdog_timeout.spin) both count
    before=$(ls $DR | grep -c '^WindowServer[-_]')
    release
    echo "armed and released at $(date '+%T'); agdc $(sysctl -n debug.phxagdc)"
    for ((t = 0; t < 20; t += 5)); do
        boot_sleep 5
        n=$(( $(ls $DR | grep -c '^WindowServer[-_]') - before ))
        [ $n -ge 3 ] && m2_fail "WindowServer crashed or hung $n times on the 780M"
    done
    pgrep -qx WindowServer || m2_fail "no WindowServer"
    [ "$(sysctl -n debug.nvaccel_iop_ok 2>/dev/null || echo 0)" -gt 0 ] && M2_HEALTHY=1
    if [ ! -e "$ZCOFF" ] && [ "$(sysctl -n debug.nvaccel_iop_ok 2>/dev/null || echo 0)" -gt 0 ] && [ "$(sysctl -n debug.phxfb_zc_faults 2>/dev/null || echo 1)" = "0" ]; then
        # Acquire /tmp/hdmid.lock across BOTH DMUB pre-init AND zero-copy sysctl enablement so hdmid.sh
        # can never interleave zc_pause() mid-transition and snapshot zc=0 flip=1 (2026-12-25 13:35).
        _zc_lock=0
        for _w in $(seq 1 300); do
            if mkdir /tmp/hdmid.lock 2>/dev/null; then _zc_lock=1; break; fi
            sleep 0.1
        done
        # Idempotent fallback: ensure DCN 3.1.4 DMUB firmware is up before zero-copy if early init skipped
        if [ "$_zc_lock" = 1 ] && [ ! -e "$G/phxdmub-off" ] && [ ! -e "$G/hdmi/off" ] && [ -x "$G/hdmi/dmubboot" ] && [ -f "$G/hdmi/dcn_3_1_4_dmcub.bin" ] && [ -f "$G/hdmi/vbios.bin" ]; then
            _r36a3=$($G/phxctl/phxctl regs 0x36a3 2>/dev/null | awk '/^0x/{print $2}')
            _r36a4=$($G/phxctl/phxctl regs 0x36a4 2>/dev/null | awk '/^0x/{print $2}')
            if [ "$_r36a3" != "0x00000003" ] || [ "$_r36a4" != "0x08006500" ]; then
                ( cd "$G/hdmi" && \
                  $G/phxctl/phxctl loadfw dcn_3_1_4_dmcub.bin 256 350368 51 0x900000 >/dev/null 2>&1 && \
                  ./dmubboot start vbios.bin >/dev/null 2>&1 && \
                  ./streams.sh >/dev/null 2>&1 ) && \
                  echo "pre-initialized DCN 3.1.4 DMUB firmware before zero-copy" || \
                  echo "WARN: boot-time DMUB pre-init failed (will retry safely via hdmid guard)"
            fi
        fi
        echo "enabling DCN 3.1.4 zero-copy at $(date '+%T')"
        # 21VR 3072x1920: clear sticky UEFI GOP HUBP_UNDERFLOW_STATUS (0x30000000) before zero-copy
        _c=$($G/phxctl/phxctl regs 0x3ab3 2>/dev/null | awk '/^0x/{print $2}')
        if [ -n "$_c" ] && [ $(( ($_c) & 0x00f008f5 )) -eq 0 ] && [ $(( ($_c) & 0x70000000 )) -ne 0 ]; then
            _b=$(( ($_c) & 0x0fffffff ))
            $G/phxctl/phxctl wreg 0x3ab3 $(printf "0x%08x" $(( _b | 0x80000000 ))) >/dev/null 2>&1 || true
            $G/phxctl/phxctl wreg 0x3ab3 $(printf "0x%08x" $_b) >/dev/null 2>&1 || true
        fi
        sysctl -w debug.phxfb_zerocopy=1 debug.nvaccel_iop_flip=1 debug.phxfb_hwcursor=1
        [ ! -e "$G/phxzcasync-off" ] && sysctl -w debug.phxfb_zc_async=1 >/dev/null 2>&1 || true
        sysctl -w debug.phxfb1_hwcursor=1 >/dev/null 2>&1 || true
        [ "$_zc_lock" = 1 ] && rmdir /tmp/hdmid.lock 2>/dev/null || true
        pmset -a disablesleep 1 >/dev/null 2>&1 || true
        [ ! -e "$G/phxvsync-on" ] && sysctl -w debug.nvaccel_iop_vsync=0 >/dev/null 2>&1 || true
        [ ! -e "$G/phxpm-off" ] && sysctl -w debug.phx_pm_gfx_min=0 debug.phx_pm_gfx_max=0 debug.phx_pm_cg=1 debug.phx_pm_mode=1 >/dev/null 2>&1 || true
    fi
    for ((t = 20; t < 90; t += 5)); do
        boot_sleep 5
        n=$(( $(ls $DR | grep -c '^WindowServer[-_]') - before ))
        [ $n -ge 3 ] && m2_fail "WindowServer crashed or hung $n times after zero-copy"
        if [ "$(sysctl -n debug.phxfb_zc_faults 2>/dev/null || echo 0)" != "0" ]; then
            echo "zero-copy fault detected during boot watch: disabling immediately"
            sysctl -w debug.phxfb_zerocopy=0 debug.nvaccel_iop_flip=0 >/dev/null 2>&1 || true
        fi
    done
    pgrep -qx WindowServer || m2_fail "no WindowServer"
    echo "WindowServer pid $(pgrep -x WindowServer), frames on the panel $(sysctl -n debug.nvaccel_iop_ok), zc_flips $(sysctl -n debug.phxfb_zc_flips 2>/dev/null || echo 0), zc_faults $(sysctl -n debug.phxfb_zc_faults 2>/dev/null || echo 0)"
else
    release
    all_apps " (WindowServer stays on the firmware framebuffer)" ""
fi
# Re-lock SleepDisabled=1 after powerd finishes early-boot init (avoids accidental lid/menu sleep hang on AMD 780M)
pmset -a disablesleep 1 >/dev/null 2>&1 || true
rm -f "$M2FAIL"
[ -e $G/phxboot-m2 ] && nvram phxfb-boot=1 && { nv_commit; echo "PhxAMDFB armed for the next boot"; }
rm -f "$MARK"; sync
trap - TERM INT HUP
echo "done $(date '+%T')"
# keep $PGT in step with the installed PhxGPU (a new plugin build or nvrm610.conf), shader caches left out
if [ -e $PG/NVMTLDriver.bundle/Contents/MacOS/NVMTLDriver ] && { [ ! -f $PGT ] || \
   [ -n "$(find $PG -newer $PGT -not -path '*cache*' -print -quit)" ]; }; then
    tar -C ${PG%/*} --exclude aircache --exclude spvcache -czf $PGT.new PhxGPU && mv -f $PGT.new $PGT && echo "PhxGPU copy refreshed: $PGT"
fi

# A GPU hang leaves WindowServer waiting on a fence until watchdogd kills it, and every WindowServer after it hangs the
# same way: the session is logged out and the screen stays black. There is no GPU reset yet, so two WindowServer
# reports within 5 minutes reboot the Mac; three such reboots within an hour take WindowServer off the GPU.
watch_hangs() {
    local base n now first=0 zc_rearms=0 sp=""
    trap '[ -n "$sp" ] && kill "$sp" 2>/dev/null || true; exit 0' INT TERM HUP
    base=$(ls $DR | grep -c '^WindowServer-.*\.ips$')
    while :; do
        sleep 15 </dev/null >/dev/null 2>&1 & sp=$!; wait "$sp" 2>/dev/null || true; sp=""
        # ExitBS-36: fail-closed auto-rearm for debug.phxfb_zc_async if an early-boot/login 100ms timeout
        # caused a 1-strike demote while zero-copy itself has 0 VM faults (capped at 3 re-arms per boot).
        if [ ! -e "$G/phxzcasync-off" ] && [ "$zc_rearms" -lt 3 ] && \
           [ "$(sysctl -n debug.phxfb_zerocopy 2>/dev/null || echo 0)" = "1" ] && \
           [ "$(sysctl -n debug.phxfb_zc_faults 2>/dev/null || echo 1)" = "0" ] && \
           [ "$(sysctl -n debug.phxfb_zc_async 2>/dev/null || echo 1)" = "0" ]; then
            local _demotes
            _demotes=$(sysctl -n debug.phxfb_zc_async_demotes 2>/dev/null || echo 99)
            if [ "$_demotes" -le 3 ]; then
                zc_rearms=$((zc_rearms + 1))
                echo "$(date '+%F %T') async zero-copy re-arm #$zc_rearms (zc_faults=0, demotes=$_demotes)"
                sysctl -w debug.phxfb_zc_async=1 >/dev/null 2>&1 || true
            fi
        fi
        if [ "$(sysctl -n debug.phxfb_zerocopy 2>/dev/null || echo 0)" != "0" ] && [ "$(sysctl -n debug.phxfb_zc_faults 2>/dev/null || echo 0)" != "0" ]; then
            echo "$(date '+%F %T') zero-copy VM fault detected during runtime: disabling immediately"
            sysctl -w debug.phxfb_zerocopy=0 debug.nvaccel_iop_flip=0 >/dev/null 2>&1 || true
        fi
        n=$(ls $DR | grep -c '^WindowServer-.*\.ips$'); [ $n -gt $base ] || continue
        now=$(date +%s); [ $first = 0 ] && first=$now
        if [ $((n - base)) -ge 2 ]; then
            echo "$(date '+%F %T') WindowServer hung $((n - base)) times on the GPU: rebooting"
            sysctl -w debug.phxfb_zerocopy=0 debug.nvaccel_iop_flip=0 >/dev/null 2>&1 || true
            echo $now >> $G/hang-reboots
            if [ $(awk -v t=$((now - 3600)) '$1 > t' $G/hang-reboots | wc -l) -ge 3 ]; then
                echo "3 GPU hangs within an hour: WindowServer goes back to the firmware framebuffer"
                rm -f $G/phxboot-m2; nvram -d phxfb-boot; nv_commit
            fi
            sync; ${PHX_REBOOT:-shutdown -r now}; return
        fi
        [ $((now - first)) -gt 300 ] && { base=$n; first=0; }
    done
}
[ $M2 = 1 ] && watch_hangs
