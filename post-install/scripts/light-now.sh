#!/bin/bash
# light-now.sh: 手动一键点亮外接显示器 (优先原生 HDMI 口，若未接 HDMI 则检测 USB-C DP Alt-Mode)
# 用法: sudo /Users/Shared/gpu/hdmi/light-now.sh [WxH[@Hz]]
# 含零拷贝热插拔护栏 (暂停零拷贝 -> 点亮/上线 -> 稳定后恢复零拷贝)
set -euo pipefail
cd "$(dirname "$0")"
[ "$(id -u)" = 0 ] || { echo "请使用 sudo 运行此脚本"; exit 1; }
PY=/Library/Developer/CommandLineTools/usr/bin/python3
[ -x "$PY" ] || PY=/usr/bin/python3

WANT="${1:-}"
HW=$(sysctl -n debug.phxfb1_hw 2>/dev/null || echo "")
if [ -z "$HW" ] || [ "$HW" -lt 0 ]; then
    echo "错误: 未检测到第二帧缓冲 (debug.phxfb1_hw 无响应)。"
    echo "请确认已重启并使用了带 phxfb2=1 的新内核驱动。"
    exit 1
fi
PIPED=$(sysctl -n debug.nvaccel_heads_piped 2>/dev/null || echo 0)
echo "当前状态: debug.phxfb1_hw=$HW, debug.nvaccel_heads_piped=$PIPED"
if [ $(( PIPED & 2 )) -eq 0 ]; then
    echo "警告: Head 1 尚未在 NMXAccel 建好 pipe (piped=$PIPED)，请确认 phxboot 已完成。"
    exit 1
fi

ZC_GUARD=0; ZC_WAS=0; FLIP_WAS=0; ASYNC_WAS=0
zc_clear_underflow() {
    local _c _b
    _c=$(/Users/Shared/gpu/phxctl/phxctl regs 0x3ab3 2>/dev/null | awk '/^0x/{print $2}')
    if [ -n "$_c" ] && [ $(( (_c) & 0x00f008f5 )) -eq 0 ] && [ $(( (_c) & 0x70000000 )) -ne 0 ]; then
        _b=$(( (_c) & 0x0fffffff ))
        /Users/Shared/gpu/phxctl/phxctl wreg 0x3ab3 $(printf "0x%08x" $(( _b | 0x80000000 ))) >/dev/null 2>&1 || true
        /Users/Shared/gpu/phxctl/phxctl wreg 0x3ab3 $(printf "0x%08x" $_b) >/dev/null 2>&1 || true
    fi
}
zc_pause() {
    ZC_WAS=$(sysctl -n debug.phxfb_zerocopy 2>/dev/null || echo 0)
    FLIP_WAS=$(sysctl -n debug.nvaccel_iop_flip 2>/dev/null || echo 0)
    ASYNC_WAS=$(sysctl -n debug.phxfb_zc_async 2>/dev/null || echo 0)
    if [ "$ZC_WAS" = 1 ] || [ "$FLIP_WAS" = 1 ] || [ "$ASYNC_WAS" = 1 ]; then
        ZC_GUARD=1
        echo "热插拔护栏: 临时暂停零拷贝 (zc=$ZC_WAS flip=$FLIP_WAS async=$ASYNC_WAS)..."
        [ "$ASYNC_WAS" = 1 ] && sysctl -w debug.phxfb_zc_async=0 >/dev/null 2>&1 || true
        [ "$FLIP_WAS" = 1 ] && sysctl -w debug.nvaccel_iop_flip=0 >/dev/null 2>&1 || true
        [ "$ZC_WAS" = 1 ] && sysctl -w debug.phxfb_zerocopy=0 >/dev/null 2>&1 || true
        sleep 0.3
    fi
}
zc_resume() {
    [ "$ZC_GUARD" = 1 ] || return 0
    ZC_GUARD=0
    sleep "${1:-1.5}"
    if [ -e /Users/Shared/gpu/phxzc-off ] || [ "$(sysctl -n debug.phxfb_zc_faults 2>/dev/null || echo 1)" != 0 ]; then
        return 0
    fi
    zc_clear_underflow
    if [ "$FLIP_WAS" = 1 ] || [ "$ZC_WAS" = 1 ]; then
        sysctl -w debug.nvaccel_iop_flip="$FLIP_WAS" debug.phxfb_zerocopy="$ZC_WAS" >/dev/null 2>&1 || true
    fi
    if [ "$ASYNC_WAS" = 1 ] && [ ! -e /Users/Shared/gpu/phxzcasync-off ]; then
        sysctl -w debug.phxfb_zc_async=1 >/dev/null 2>&1 || true
    fi
}
trap 'zc_resume 1' EXIT

E=/tmp/hdmi-live-edid.bin
PD=/tmp/hdmi-live-plans
rm -rf "$PD" "$E"

if [ $(( HW & 1 )) -ne 0 ]; then
    echo "检测到原生 HDMI 口已接入显示器 (HPD2=1)，读取 EDID..."
    for i in 1 2 3; do
        ./ddcbb edid "$E" >/dev/null 2>&1 && [ "$(stat -f %z "$E" 2>/dev/null || echo 0)" -ge 128 ] && break
        sleep 1
    done
    [ -s "$E" ] || { echo "读取 HDMI EDID 失败，请检查线缆或重试"; exit 2; }
    zc_pause
    if "$PY" ./hdmimode.py "$E" "$PD" ${WANT:+"$WANT"}; then
        PLANS="$PD" ./hdmi-on.sh
        ./fb1cfg online "$E" mode $(cat "$PD/mode.txt")
    else
        echo "EDID 未生成自定义 plan，回退 2560x1440@60"
        ./hdmi-on.sh
        ./fb1cfg online "$E" 1440p
    fi
    zc_resume 2
elif [ $(( HW & 16 )) -ne 0 ]; then
    echo "检测到 USB-C DisplayPort 显示器 (HPD3=1)，开始训练链路..."
    zc_pause
    PIPE=1 ./dp-on.sh "$E" "$PD" ${WANT:+"$WANT"}
    ./fb1cfg online "$E" mode $(cat "$PD/mode.txt")
    zc_resume 2
else
    echo "当前 HDMI (HPD2) 与 USB-C DP (HPD3) 均未检测到外接显示器 (hw=$HW)。"
    echo "请确认显示器已开机并插紧线缆后重试。"
    exit 3
fi

echo "=== 完成! 当前 Head 1 状态 ==="
./fb1cfg show
echo "debug.phxfb1_hw = $(sysctl -n debug.phxfb1_hw)"
