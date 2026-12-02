#!/bin/bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
include="$repo/shell/include-tutuicmptunnel.sh"
mkdir -p "$work/ipks"
touch "$work/ipks/tutuicmptunnel_1_test.ipk" "$work/ipks/kmod-tutuicmptunnel_1_test.ipk" \
    "$work/ipks/luci-app-tutuicmptunnel_1_all.ipk"

for profile in rpi-4 redmi_ax6 redmi_ax6-stock; do
    (
        cd "$work"
        PROFILE=$profile INCLUDE_TUTUICMPTUNNEL=true
        TUTUICMPTUNNEL_PACKAGES_DIR="$work/ipks" PACKAGES=base
        source "$include"
        [[ "$PACKAGES" == 'base tutuicmptunnel luci-app-tutuicmptunnel kmod-tutuicmptunnel' ]]
        [[ -f packages/tutuicmptunnel_1_test.ipk && -f packages/kmod-tutuicmptunnel_1_test.ipk ]]
        [[ -f packages/luci-app-tutuicmptunnel_1_all.ipk ]]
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
touch "$work/missing/tutuicmptunnel_1_test.ipk" "$work/missing/luci-app-tutuicmptunnel_1_all.ipk"
if (PROFILE=rpi-4 INCLUDE_TUTUICMPTUNNEL=true TUTUICMPTUNNEL_PACKAGES_DIR="$work/missing"; source "$include"); then
    echo "Unexpected success without a kmod." >&2; exit 1
fi
mkdir "$work/n1"
touch "$work/n1/tutuicmptunnel_1_test.ipk" "$work/n1/luci-app-tutuicmptunnel_1_all.ipk"
printf 'n1\n' > "$work/n1/mode"
(
    cd "$work/n1"
    PROFILE=generic INCLUDE_TUTUICMPTUNNEL=true TUTUICMPTUNNEL_N1=true
    TUTUICMPTUNNEL_PACKAGES_DIR="$work/n1" PACKAGES=base
    source "$include"
    [[ "$PACKAGES" == 'base tutuicmptunnel luci-app-tutuicmptunnel' ]]
    [[ "$(cat files/etc/modules.d/99-tutuicmptunnel)" == tutuicmptunnel ]]
)
if (PROFILE=generic INCLUDE_TUTUICMPTUNNEL=true TUTUICMPTUNNEL_N1=true TUTUICMPTUNNEL_PACKAGES_DIR="$work/ipks"; source "$include"); then
    echo "N1 accepted an SDK kernel module." >&2; exit 1
fi
if (PROFILE=rpi-4 INCLUDE_TUTUICMPTUNNEL=true TUTUICMPTUNNEL_PACKAGES_DIR="$work/n1"; source "$include"); then
    echo "RPi accepted an N1 userspace-only package." >&2; exit 1
fi
mkdir "$work/no-luci"
cp "$work/ipks/tutuicmptunnel_1_test.ipk" "$work/ipks/kmod-tutuicmptunnel_1_test.ipk" "$work/no-luci/"
if (PROFILE=rpi-4 INCLUDE_TUTUICMPTUNNEL=true TUTUICMPTUNNEL_PACKAGES_DIR="$work/no-luci"; source "$include"); then
    echo "ImageBuilder accepted missing LuCI." >&2; exit 1
fi
touch "$work/ipks/luci-app-tutuicmptunnel_2_all.ipk"
if (PROFILE=rpi-4 INCLUDE_TUTUICMPTUNNEL=true TUTUICMPTUNNEL_PACKAGES_DIR="$work/ipks"; source "$include"); then
    echo "ImageBuilder accepted ambiguous LuCI." >&2; exit 1
fi
rm "$work/ipks/luci-app-tutuicmptunnel_2_all.ipk"
touch "$work/ipks/tutuicmptunnel_2_test.ipk"
if (PROFILE=rpi-4 INCLUDE_TUTUICMPTUNNEL=true TUTUICMPTUNNEL_PACKAGES_DIR="$work/ipks"; source "$include"); then
    echo "Ambiguous userspace package was accepted." >&2; exit 1
fi

mkdir "$work/apks"
touch "$work/apks/tutuicmptunnel-1.apk" "$work/apks/kmod-tutuicmptunnel-6.12.1-r1.apk" \
    "$work/apks/luci-app-tutuicmptunnel-1.apk"
# Similar names must not be mistaken for the main package.
touch "$work/apks/tutuicmptunnel-helper-1.apk"
for profile in redmi_ax6 redmi_ax6-stock; do
    (
        mkdir "$work/$profile"
        cd "$work/$profile"
        PROFILE=$profile INCLUDE_TUTUICMPTUNNEL=true TUTUICMPTUNNEL_FORMAT=apk
        TUTUICMPTUNNEL_PACKAGES_DIR="$work/apks" PACKAGES=base
        source "$include"
        [[ "$PACKAGES" == 'base tutuicmptunnel luci-app-tutuicmptunnel kmod-tutuicmptunnel' ]]
        [[ -f packages/tutuicmptunnel-1.apk && -f packages/kmod-tutuicmptunnel-6.12.1-r1.apk ]]
        [[ -f packages/luci-app-tutuicmptunnel-1.apk ]]
        [[ ! -f packages/tutuicmptunnel-helper-1.apk ]]
    )
done
if (PROFILE=redmi_ax6 INCLUDE_TUTUICMPTUNNEL=true TUTUICMPTUNNEL_FORMAT=apk TUTUICMPTUNNEL_PACKAGES_DIR="$work/ipks"; source "$include"); then
    echo "APK build accepted IPK packages." >&2; exit 1
fi
if (PROFILE=redmi_ax6 INCLUDE_TUTUICMPTUNNEL=true TUTUICMPTUNNEL_PACKAGES_DIR="$work/apks"; source "$include"); then
    echo "IPK build accepted APK packages." >&2; exit 1
fi
if (PROFILE=redmi_ax6 INCLUDE_TUTUICMPTUNNEL=true TUTUICMPTUNNEL_FORMAT=zip; source "$include"); then
    echo "Unsupported package format was accepted." >&2; exit 1
fi
mkdir "$work/apk-missing"
cp "$work/apks/tutuicmptunnel-1.apk" "$work/apks/luci-app-tutuicmptunnel-1.apk" "$work/apk-missing/"
if (PROFILE=redmi_ax6 INCLUDE_TUTUICMPTUNNEL=true TUTUICMPTUNNEL_FORMAT=apk TUTUICMPTUNNEL_PACKAGES_DIR="$work/apk-missing"; source "$include"); then
    echo "APK build succeeded without a module." >&2; exit 1
fi
touch "$work/apks/tutuicmptunnel-2.apk"
if (PROFILE=redmi_ax6 INCLUDE_TUTUICMPTUNNEL=true TUTUICMPTUNNEL_FORMAT=apk TUTUICMPTUNNEL_PACKAGES_DIR="$work/apks"; source "$include"); then
    echo "Ambiguous APK userspace packages were accepted." >&2; exit 1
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
    local artifact_format=${TUTU_TEST_ARTIFACT_FORMAT:-${TUTU_TEST_FORMAT:-ipk}}
    local autoremove=true arg
    if [[ "$*" == *package/luci-app-tutuicmptunnel/compile* ]]; then
        [[ -f package/luci-app-tutuicmptunnel/Makefile ]]
        grep -qx 'CONFIG_PACKAGE_luci-app-tutuicmptunnel=m' .config
        return
    fi
    for arg in "$@"; do
        [[ "$arg" != CONFIG_AUTOREMOVE= ]] || autoremove=false
    done
    if [[ "$*" == defconfig && "${TUTU_TEST_FORMAT:-ipk}" == apk && "${TUTU_TEST_NO_APK_CONFIG:-false}" != true ]]; then
        printf 'CONFIG_USE_APK=y\n' >> .config
    fi
    if [[ "$*" == *'/compile'* ]]; then
        if [[ "${TUTU_TEST_MODE:-sdk}" == n1 ]]; then
            grep -Fx 'DEPENDS:=+libmnl' package/tutuicmptunnel/Makefile
        fi
        mkdir -p bin/packages build_dir/target-test/tutuicmptunnel-1/kmod
        if [[ "$artifact_format" == apk ]]; then
            touch bin/packages/tutuicmptunnel-1.apk
            touch bin/packages/tutuicmptunnel-helper-1.apk
        else
            touch bin/packages/tutuicmptunnel_1_test.ipk
        fi
        if [[ "${TUTU_TEST_MISSING_LUCI:-false}" != true ]]; then
            if [[ "$artifact_format" == apk ]]; then
                touch bin/packages/luci-app-tutuicmptunnel-1.apk
            else
                touch bin/packages/luci-app-tutuicmptunnel_1_all.ipk
            fi
        fi
        if [[ "${TUTU_TEST_MISSING_MODULE:-false}" != true ]]; then
            if [[ "$artifact_format" == apk ]]; then
                touch bin/packages/kmod-tutuicmptunnel-6.12.1-r1.apk
            else
                touch bin/packages/kmod-tutuicmptunnel_1_test.ipk
            fi
        fi
        printf 'obj-m := tutuicmptunnel.o\n' > build_dir/target-test/tutuicmptunnel-1/kmod/Makefile
        printf '/* module source fixture */\n' > build_dir/target-test/tutuicmptunnel-1/kmod/tutuicmptunnel.c
        # Release SDKs clean sources after packaging unless explicitly disabled.
        if [[ "$autoremove" == true ]]; then
            rm -f build_dir/target-test/tutuicmptunnel-1/kmod/Makefile \
                build_dir/target-test/tutuicmptunnel-1/kmod/tutuicmptunnel.c
        fi
    fi
}
export -f curl git make
export archive
bash "$repo/shell/build-tutuicmptunnel.sh" 24.10.6 bcm27xx/bcm2711 "$work/sdk-output"
[[ -f "$work/sdk-output/tutuicmptunnel_1_test.ipk" && -f "$work/sdk-output/kmod-tutuicmptunnel_1_test.ipk" ]]
[[ -f "$work/sdk-output/luci-app-tutuicmptunnel_1_all.ipk" ]]
TUTU_TEST_MODE=n1 bash "$repo/shell/build-tutuicmptunnel.sh" 24.10.6 armsr/armv8 "$work/n1-output" n1
[[ -f "$work/n1-output/tutuicmptunnel_1_test.ipk" && ! -f "$work/n1-output/kmod-tutuicmptunnel_1_test.ipk" ]]
[[ "$(cat "$work/n1-output/mode")" == n1 ]]
[[ -f "$(cat "$work/n1-output/module-source-dir")/Makefile" ]]
[[ -f "$(cat "$work/n1-output/module-source-dir")/tutuicmptunnel.c" ]]
if TUTU_TEST_BAD_CHECKSUM=true bash "$repo/shell/build-tutuicmptunnel.sh" 24.10.6 bcm27xx/bcm2711 "$work/bad-output"; then
    echo "Bad SDK checksum was accepted." >&2; exit 1
fi
if TUTU_TEST_MISSING_MODULE=true bash "$repo/shell/build-tutuicmptunnel.sh" 24.10.6 qualcommax/ipq807x "$work/no-module-output"; then
    echo "SDK build succeeded without a module." >&2; exit 1
fi
if TUTU_TEST_MISSING_LUCI=true bash "$repo/shell/build-tutuicmptunnel.sh" 24.10.6 qualcommax/ipq807x "$work/no-luci-output"; then
    echo "SDK build succeeded without LuCI." >&2; exit 1
fi
if bash "$repo/shell/build-tutuicmptunnel.sh" 26.12.0 bcm27xx/bcm2711 "$work/invalid"; then
    echo "Unsupported release was accepted." >&2; exit 1
fi
if bash "$repo/shell/build-tutuicmptunnel.sh" 24.10.6 armsr/armv8 "$work/invalid"; then
    echo "N1 target accepted SDK module mode." >&2; exit 1
fi

# Use a distinct release archive and manifest for the APK SDK.
archive=immortalwrt-sdk-25.12.2-fixture.Linux-x86_64.tar.xz
tar -cJf "$TUTU_TEST_FIXTURE/$archive" -C "$TUTU_TEST_FIXTURE" sdk
(cd "$TUTU_TEST_FIXTURE"; sha256sum "$archive" > sha256sums)
export TUTU_TEST_FORMAT=apk
bash "$repo/shell/build-tutuicmptunnel.sh" 25.12.2 qualcommax/ipq807x "$work/apk-output"
[[ -f "$work/apk-output/tutuicmptunnel-1.apk" && -f "$work/apk-output/kmod-tutuicmptunnel-6.12.1-r1.apk" ]]
[[ -f "$work/apk-output/luci-app-tutuicmptunnel-1.apk" ]]
[[ ! -f "$work/apk-output/tutuicmptunnel-helper-1.apk" ]]
if TUTU_TEST_MISSING_MODULE=true bash "$repo/shell/build-tutuicmptunnel.sh" 25.12.2 qualcommax/ipq807x "$work/apk-no-module"; then
    echo "APK SDK build succeeded without a module." >&2; exit 1
fi
if TUTU_TEST_MISSING_LUCI=true bash "$repo/shell/build-tutuicmptunnel.sh" 25.12.2 qualcommax/ipq807x "$work/apk-no-luci"; then
    echo "APK SDK build succeeded without LuCI." >&2; exit 1
fi
if TUTU_TEST_NO_APK_CONFIG=true bash "$repo/shell/build-tutuicmptunnel.sh" 25.12.2 qualcommax/ipq807x "$work/apk-wrong-config"; then
    echo "25.12 SDK accepted IPK configuration." >&2; exit 1
fi
if TUTU_TEST_ARTIFACT_FORMAT=ipk bash "$repo/shell/build-tutuicmptunnel.sh" 25.12.2 qualcommax/ipq807x "$work/apk-wrong-format"; then
    echo "25.12 SDK accepted IPK artifacts." >&2; exit 1
fi
if TUTU_TEST_BAD_CHECKSUM=true bash "$repo/shell/build-tutuicmptunnel.sh" 25.12.2 qualcommax/ipq807x "$work/apk-bad-checksum"; then
    echo "Bad APK SDK checksum was accepted." >&2; exit 1
fi
echo "tutuicmptunnel tests passed."
