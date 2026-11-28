#!/bin/bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
include="$repo/shell/include-tutuicmptunnel.sh"
mkdir -p "$work/ipks"
touch "$work/ipks/tutuicmptunnel_1_test.ipk" "$work/ipks/kmod-tutuicmptunnel_1_test.ipk"

for profile in rpi-4 redmi_ax6 redmi_ax6-stock; do
    (
        cd "$work"
        PROFILE=$profile INCLUDE_TUTUICMPTUNNEL=true
        TUTUICMPTUNNEL_PACKAGES_DIR="$work/ipks" PACKAGES=base
        source "$include"
        [[ "$PACKAGES" == 'base tutuicmptunnel kmod-tutuicmptunnel' ]]
        [[ -f packages/tutuicmptunnel_1_test.ipk && -f packages/kmod-tutuicmptunnel_1_test.ipk ]]
    )
done
(
    cd "$work"
    INCLUDE_TUTUICMPTUNNEL=false PACKAGES=base
    source "$include"
    [[ "$PACKAGES" == base ]]
)
if (PROFILE=rpi-3 INCLUDE_TUTUICMPTUNNEL=true; source "$include"); then
    echo "Unexpected success for rpi-3." >&2; exit 1
fi
mkdir "$work/missing"
touch "$work/missing/tutuicmptunnel_1_test.ipk"
if (PROFILE=rpi-4 INCLUDE_TUTUICMPTUNNEL=true TUTUICMPTUNNEL_PACKAGES_DIR="$work/missing"; source "$include"); then
    echo "Unexpected success without a kmod." >&2; exit 1
fi
mkdir "$work/n1"
touch "$work/n1/tutuicmptunnel_1_test.ipk"
printf 'n1\n' > "$work/n1/mode"
(
    cd "$work/n1"
    PROFILE=generic INCLUDE_TUTUICMPTUNNEL=true TUTUICMPTUNNEL_N1=true
    TUTUICMPTUNNEL_PACKAGES_DIR="$work/n1" PACKAGES=base
    source "$include"
    [[ "$PACKAGES" == 'base tutuicmptunnel' ]]
    [[ "$(cat files/etc/modules.d/99-tutuicmptunnel)" == tutuicmptunnel ]]
)
if (PROFILE=generic INCLUDE_TUTUICMPTUNNEL=true TUTUICMPTUNNEL_N1=true TUTUICMPTUNNEL_PACKAGES_DIR="$work/ipks"; source "$include"); then
    echo "N1 accepted an SDK kernel module." >&2; exit 1
fi
if (PROFILE=rpi-4 INCLUDE_TUTUICMPTUNNEL=true TUTUICMPTUNNEL_PACKAGES_DIR="$work/n1"; source "$include"); then
    echo "RPi accepted an N1 userspace-only package." >&2; exit 1
fi
touch "$work/ipks/tutuicmptunnel_2_test.ipk"
if (PROFILE=rpi-4 INCLUDE_TUTUICMPTUNNEL=true TUTUICMPTUNNEL_PACKAGES_DIR="$work/ipks"; source "$include"); then
    echo "Ambiguous userspace package was accepted." >&2; exit 1
fi

# Exercise SDK download, checksum, package selection and N1 dependency handling
# without downloading a toolchain or compiling for another architecture.
export TUTU_TEST_FIXTURE="$work/fixture" RUNNER_TEMP="$work"
mkdir -p "$TUTU_TEST_FIXTURE/sdk/scripts" "$TUTU_TEST_FIXTURE/sdk/package"
printf '#!/bin/sh\nexit 0\n' > "$TUTU_TEST_FIXTURE/sdk/scripts/feeds"
chmod +x "$TUTU_TEST_FIXTURE/sdk/scripts/feeds"
archive=immortalwrt-sdk-24.10.6-fixture.Linux-x86_64.tar.xz
tar -cJf "$TUTU_TEST_FIXTURE/$archive" -C "$TUTU_TEST_FIXTURE" sdk
(cd "$TUTU_TEST_FIXTURE"; sha256sum "$archive" > sha256sums)
curl() {
    local url= output=
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -o) output=$2; shift 2 ;;
            https://*) url=$1; shift ;;
            *) shift ;;
        esac
    done
    cp "$TUTU_TEST_FIXTURE/${url##*/}" "$output"
    if [[ "${TUTU_TEST_BAD_CHECKSUM:-false}" == true && "$url" == */sha256sums ]]; then
        printf '%064d  %s\n' 0 "${archive}" > "$output"
    fi
}
git() {
    case "$1" in
        clone)
            mkdir -p package/tutuicmptunnel
            printf 'PKG_SOURCE_VERSION:=HEAD\nDEPENDS:=+kmod-tutuicmptunnel +libmnl\n' > package/tutuicmptunnel/Makefile
            ;;
        ls-remote) printf '%040d\tHEAD\n' 1 ;;
        -C) printf '%040d\n' 2 ;;
        *) return 1 ;;
    esac
}
make() {
    if [[ "$*" == *'/compile'* ]]; then
        if [[ "${TUTU_TEST_MODE:-sdk}" == n1 ]]; then
            grep -Fx 'DEPENDS:=+libmnl' package/tutuicmptunnel/Makefile
        fi
        mkdir -p bin/packages build_dir/target-test/tutuicmptunnel-1/kmod
        touch bin/packages/tutuicmptunnel_1_test.ipk
        if [[ "${TUTU_TEST_MISSING_MODULE:-false}" != true ]]; then
            touch bin/packages/kmod-tutuicmptunnel_1_test.ipk
        fi
        printf 'obj-m := tutuicmptunnel.o\n' > build_dir/target-test/tutuicmptunnel-1/kmod/Makefile
    fi
}
export -f curl git make
export archive
bash "$repo/shell/build-tutuicmptunnel.sh" 24.10.6 bcm27xx/bcm2711 "$work/sdk-output"
[[ -f "$work/sdk-output/tutuicmptunnel_1_test.ipk" && -f "$work/sdk-output/kmod-tutuicmptunnel_1_test.ipk" ]]
TUTU_TEST_MODE=n1 bash "$repo/shell/build-tutuicmptunnel.sh" 24.10.6 armsr/armv8 "$work/n1-output" n1
[[ -f "$work/n1-output/tutuicmptunnel_1_test.ipk" && ! -f "$work/n1-output/kmod-tutuicmptunnel_1_test.ipk" ]]
[[ "$(cat "$work/n1-output/mode")" == n1 ]]
[[ -f "$(cat "$work/n1-output/module-source-dir")/Makefile" ]]
if TUTU_TEST_BAD_CHECKSUM=true bash "$repo/shell/build-tutuicmptunnel.sh" 24.10.6 bcm27xx/bcm2711 "$work/bad-output"; then
    echo "Bad SDK checksum was accepted." >&2; exit 1
fi
if TUTU_TEST_MISSING_MODULE=true bash "$repo/shell/build-tutuicmptunnel.sh" 24.10.6 qualcommax/ipq807x "$work/no-module-output"; then
    echo "SDK build succeeded without a module." >&2; exit 1
fi
if bash "$repo/shell/build-tutuicmptunnel.sh" 25.12.0 bcm27xx/bcm2711 "$work/invalid"; then
    echo "APK release was accepted by the IPK builder." >&2; exit 1
fi
if bash "$repo/shell/build-tutuicmptunnel.sh" 24.10.6 armsr/armv8 "$work/invalid"; then
    echo "N1 target accepted SDK module mode." >&2; exit 1
fi
echo "tutuicmptunnel tests passed."
