#!/bin/bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

# Exercise the actual build-time architecture setup without running ImageBuilder.
sed -n '/^# 插入架构优先级/,/^# 修改树莓派/p' \
    "$repo/raspberrypi/24.10/build.sh" > "$work/architectures.sh"
test -s "$work/architectures.sh"

for profile in rpi-3 rpi-4 rpi-5; do
    case "$profile" in
        rpi-3) cpu=aarch64_cortex-a53 ;;
        rpi-4) cpu=aarch64_cortex-a72 ;;
        rpi-5) cpu=aarch64_cortex-a76 ;;
    esac
    (
        cd "$work"
        printf 'src/gz test https://example.invalid/packages\n' > repositories.conf
        PROFILE=$profile CPU_ARCH=$cpu
        source ./architectures.sh
        grep -qx 'arch aarch64_generic 10' repositories.conf
        grep -qx "arch $cpu 15" repositories.conf
        if [ "$profile" = rpi-4 ]; then
            grep -qx 'arch aarch64_cortex-a53 12' repositories.conf
            # Keep build-time and installed-system architecture priorities aligned.
            for arch in aarch64_generic aarch64_cortex-a53 aarch64_cortex-a72; do
                diff <(grep "^arch $arch " repositories.conf) \
                     <(grep "^arch $arch " "$repo/arch/rpi4.conf")
            done
        else
            ! grep -qx 'arch aarch64_cortex-a53 12' repositories.conf
        fi
        grep -qx 'src/gz test https://example.invalid/packages' repositories.conf
    )
done
echo "RPi 4 package architecture tests passed."
