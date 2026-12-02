#!/bin/bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
export RUNNER_TEMP="$work" N1_TEST_FIXTURE="$work/fixture"
export N1_TEST_VERSION=6.6.93 N1_TEST_RELEASE=6.6.93-flippy-tutu+
mkdir -p "$N1_TEST_FIXTURE/linux/scripts" "$work/ipks" "$work/module-source"
printf '#!/bin/sh\nexit 0\n' > "$N1_TEST_FIXTURE/linux/scripts/config"
chmod +x "$N1_TEST_FIXTURE/linux/scripts/config"
printf 'n1\n' > "$work/ipks/mode"
printf '%s\n' "$work/module-source" > "$work/ipks/module-source-dir"
touch "$work/module-source/Makefile"
tar -czf "$N1_TEST_FIXTURE/linux.tar.gz" -C "$N1_TEST_FIXTURE" linux
curl() {
    local url= output=
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -o) output=$2; shift 2 ;;
            https://*) url=$1; shift ;;
            *) shift ;;
        esac
    done
    if [[ "$url" == *'/commits?'* ]]; then
        printf '[{"sha":"test-ref","commit":{"message":"up to 6.6.93"}}]\n'
    else
        [[ "$url" == https://codeload.github.com/unifreq/linux-6.6.y/tar.gz/test-ref ]]
        cp "$N1_TEST_FIXTURE/linux.tar.gz" "$output"
    fi
}
jq() {
    if [[ "$1" == length ]]; then printf '1\n'; else printf 'test-ref\n'; fi
}
git() {
    if [[ "$1" == clone ]]; then
        local dest=${!#}
        mkdir -p "$dest/mainline/6.6"
        printf 'CONFIG_TEST=y\n' > "$dest/mainline/6.6/config-6.6.101-flippy-93+"
    else
        printf 'config-ref\n'
    fi
}
make() {
    local arg dest=
    case "$*" in
        '-s kernelversion') printf '%s\n' "${N1_TEST_SOURCE_VERSION:-$N1_TEST_VERSION}" ;;
        '-s kernelrelease') printf '%s\n' "$N1_TEST_RELEASE" ;;
        *' Image modules dtbs')
            mkdir -p arch/arm64/boot/dts/amlogic
            printf 'kernel\n' > arch/arm64/boot/Image
            printf 'map\n' > System.map
            printf 'dtb\n' > arch/arm64/boot/dts/amlogic/meson-gxl-s905d-phicomm-n1.dtb
            printf 'source-not-for-packaging\n' > arch/arm64/boot/dts/amlogic/other.dts
            ;;
        modules_install*)
            for arg in "$@"; do
                if [[ "$arg" == INSTALL_MOD_PATH=* ]]; then dest=${arg#*=}; fi
            done
            mkdir -p "$dest/lib/modules/$N1_TEST_RELEASE/kernel"
            printf 'base-module\n' > "$dest/lib/modules/$N1_TEST_RELEASE/kernel/base.ko"
            ;;
        *M=*' modules')
            for arg in "$@"; do
                if [[ "$arg" == M=* ]]; then dest=${arg#*=}; fi
            done
            printf 'tutu-module\n' > "$dest/tutuicmptunnel.ko"
            ;;
    esac
}
modinfo() { printf '%s SMP\n' "${N1_TEST_VERMAGIC:-$N1_TEST_RELEASE}"; }
depmod() { :; }
docker() {
    local arg boot= modules= platform=
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --platform) platform=$2; shift 2 ;;
            -v)
                arg=$2
                case "$arg" in
                    *:/boot) boot=${arg%:/boot} ;;
                    *:/lib/modules) modules=${arg%:/lib/modules} ;;
                esac
                shift 2 ;;
            *) shift ;;
        esac
    done
    [[ "$platform" == linux/arm64 ]]
    [[ -f "$modules/$N1_TEST_RELEASE/extra/tutuicmptunnel.ko" ]]
    [[ -f "$boot/config-$N1_TEST_RELEASE" ]]
    printf 'initrd\n' > "$boot/initrd.img-$N1_TEST_RELEASE"
    printf 'uInitrd\n' > "$boot/uInitrd-$N1_TEST_RELEASE"
}
export -f curl jq git make modinfo depmod docker
bash "$repo/shell/build-n1-tutuicmptunnel.sh" "$N1_TEST_VERSION" "$work/ipks" "$work/output"
[[ "$(tar -xOf "$work/output/boot-$N1_TEST_RELEASE.tar.gz" "vmlinuz-$N1_TEST_RELEASE")" == kernel ]]
[[ "$(tar -xOf "$work/output/boot-$N1_TEST_RELEASE.tar.gz" "uInitrd-$N1_TEST_RELEASE")" == uInitrd ]]
[[ "$(tar -xOf "$work/output/modules-$N1_TEST_RELEASE.tar.gz" "$N1_TEST_RELEASE/extra/tutuicmptunnel.ko")" == tutu-module ]]
[[ "$(tar -tzf "$work/output/dtb-amlogic-$N1_TEST_RELEASE.tar.gz")" == meson-gxl-s905d-phicomm-n1.dtb ]]
for archive in "$work/output/"*.tar.gz; do
    tar --numeric-owner -tvzf "$archive" | awk '$2 != "0/0" { exit 1 }'
done
if N1_TEST_SOURCE_VERSION=6.6.94 bash "$repo/shell/build-n1-tutuicmptunnel.sh" "$N1_TEST_VERSION" "$work/ipks" "$work/bad-version"; then
    echo "Mismatched source version was accepted." >&2; exit 1
fi
if N1_TEST_VERMAGIC=6.6.94-flippy-other bash "$repo/shell/build-n1-tutuicmptunnel.sh" "$N1_TEST_VERSION" "$work/ipks" "$work/bad-abi"; then
    echo "Mismatched module vermagic was accepted." >&2; exit 1
fi
echo "N1 kernel packaging tests passed (compilation and initramfs generation mocked)."
