#!/bin/bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
export GITHUB_ENV="$work/env" GITHUB_OUTPUT="$work/output"
unset PREBUILT_LUCI_VERSION

expect_failure() {
    if bash "$repo/shell/finalize-n1-image.sh" "$1" 24.10.6 > "$work/log" 2>&1; then
        echo "Unexpected success: $1" >&2
        exit 1
    fi
    [[ ! -s "$GITHUB_OUTPUT" ]]
}

mkdir -p "$work/empty" "$work/rootfs-only" "$work/corrupt" "$work/multiple" "$work/good" "$work/prebuilt" "$work/no-version"
expect_failure "$work/missing"
expect_failure "$work/empty"
grep -q 'found 0' "$work/log"
touch "$work/rootfs-only/openwrt-armsr-armv8-generic-rootfs.tar.gz"
expect_failure "$work/rootfs-only"
grep -q 'PACKAGED_STATUS=success alone' "$work/log"
printf 'not gzip\n' > "$work/corrupt/openwrt_n1_k6.6.93.img.gz"
expect_failure "$work/corrupt"
printf 'fixture\n' | gzip > "$work/multiple/a_k6.6.93.img.gz"
cp "$work/multiple/a_k6.6.93.img.gz" "$work/multiple/b_k6.6.94.img.gz"
expect_failure "$work/multiple"
grep -q 'found 2' "$work/log"
cp "$work/multiple/a_k6.6.93.img.gz" "$work/no-version/image.img.gz"
expect_failure "$work/no-version"
grep -q 'Cannot identify the kernel version' "$work/log"

cp "$work/multiple/a_k6.6.93.img.gz" "$work/good/openwrt_s905d_n1_k6.6.93-flippy-tutu+.img.gz"
bash "$repo/shell/finalize-n1-image.sh" "$work/good" 24.10.6
name=immortalwrt-24.10.6-phicomm-n1-btrfs-k6.6.93.img.gz
[[ -s "$work/good/$name" ]]
[[ "$(gzip -dc "$work/good/$name")" == fixture ]]
grep -Fx "FILENAME=$name" "$GITHUB_ENV"
grep -Fx "image=$work/good/$name" "$GITHUB_OUTPUT"
cp "$work/good/$name" "$work/prebuilt/openwrt_n1_k6.6.93.img.gz"
PREBUILT_LUCI_VERSION=24.10.2 bash "$repo/shell/finalize-n1-image.sh" "$work/prebuilt" 24.10.6
[[ -s "$work/prebuilt/immortalwrt-24.10.2-phicomm-n1-btrfs-k6.6.93.img.gz" ]]
echo "N1 image validation tests passed."
