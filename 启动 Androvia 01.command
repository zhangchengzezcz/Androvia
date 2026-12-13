#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Isolated macOS test guest. Keep the system and userdata paths fixed as a pair.
set -euo pipefail
cd "$(dirname "$0")/.build/AndroviaLab"
umask 077
number="${2:-01}"
case "$number" in
    01|02) ;;
    *) exit 2 ;;
esac
instance="$PWD/Instance-$number"
mode="${1:-auto}"
case "$mode" in
    auto|normal|recovery|check) ;;
    *) exit 2 ;;
esac
test -f "$instance/data.img" && test -f "$instance/identity.json" || {
    echo "找不到原数据盘或实例身份，已停止启动。"
    exit 1
}
echo "Androvia 正在校验 Android 系统盘…"
test -x bin/uml-darwin-android17
/usr/bin/shasum -a 256 -c <<'DIGESTS'
b3154c328399ed4375816f02be610248d0ffeffac762c00db3283ee83c900d5d  Android17-Play/guest/system.img
ccf0f5ea7e8f7b52ca1157dac3bf08f402be85849a03f15911464c59b91f27e7  Android17-Play/guest/partition-layout.json
4204d28f1ef1f71a869830c86f2d0547477e8220e682769f084fa24e31ff85fa  Android17-Play/boot/kernel-command-line.txt
b94b96e81a4bbf83281850459da9a331a50d1373e9694bb7899bd0c9b300e3c9  Android17-Play/release-manifest.json
DIGESTS
if [ "$mode" = check ]; then echo "实例 $number 文件已就绪。"; exit 0; fi
if ! /usr/bin/shlock -f "$instance/launcher.pid" -p $$; then
    echo "实例正在使用中，请勿重复启动。"
    exit 1
fi
trap 'unlink "$instance/launcher.pid" 2>/dev/null || true' EXIT
echo "Androvia · Android 17 · 实例 $number"
echo "请在 Android 内正常关机，运行时保留此窗口。"
if [ "$mode" != recovery ]; then
    if [ "$number" = 02 ]; then
        echo "已完成首次设置。点击桌面的 Play Store 图标即可进入商店。"
    else
        echo "如已设置屏幕锁，请上滑解锁。首次设置时也可以选 Skip，稍后在 Play 商店登录。"
    fi
fi
"$PWD/bin/uml-darwin-android17" \
    --android-release="$PWD/Android17-Play" --android-data-disk="$instance/data.img" \
    --android-identity="$instance/identity.json" --android-boot-mode="$mode" \
    --gpu --gpu-display=native --gpu-auto-resize=off --gpu-width=828 --gpu-height=1792 --gpu-dpi=320 \
    --video --video-encoder --audio-output=null ncpus=4 mem=4096M --execution-engine=jit \
    2>&1 | /usr/bin/awk '
        /processing action .*sys.boot_completed=1/ && !booted { print "Android 已启动。"; booted=1; fflush() }
        /recovery: Clearing BCB/ { print "已进入 Recovery。"; fflush() }
        /guest powered off|Darwin UML stopped:|Kernel panic|^usage:|^Unable to/ { print; fflush() }'
