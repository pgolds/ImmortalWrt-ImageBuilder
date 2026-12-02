#!/bin/bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
include="$repo/shell/include-udp2raw.sh"
mkdir -p "$work/ipks" "$work/apks"
touch "$work/ipks/udp2raw-tunnel_1_test.ipk" "$work/ipks/luci-app-udp2raw_1_all.ipk"
touch "$work/apks/udp2raw-tunnel-1.apk" "$work/apks/luci-app-udp2raw-1.apk"
touch "$work/apks/udp2raw-tunnel-helper-1.apk"
for profile in generic rpi-4 redmi_ax6 redmi_ax6-stock; do
    (
        mkdir -p "$work/include-$profile"
        cd "$work/include-$profile"
        PROFILE=$profile INCLUDE_UDP2RAW=true UDP2RAW_PACKAGES_DIR="$work/ipks" PACKAGES=base
        source "$include"
        [[ "$PACKAGES" == 'base udp2raw-tunnel luci-app-udp2raw' ]]
        [[ -f packages/udp2raw-tunnel_1_test.ipk && -f packages/luci-app-udp2raw_1_all.ipk ]]
    )
done
for profile in redmi_ax6 redmi_ax6-stock; do
    (
        mkdir -p "$work/apk-$profile"
        cd "$work/apk-$profile"
        PROFILE=$profile INCLUDE_UDP2RAW=true UDP2RAW_FORMAT=apk
        UDP2RAW_PACKAGES_DIR="$work/apks" PACKAGES=base
        source "$include"
        [[ "$PACKAGES" == 'base udp2raw-tunnel luci-app-udp2raw' ]]
        [[ -f packages/udp2raw-tunnel-1.apk && -f packages/luci-app-udp2raw-1.apk ]]
        [[ ! -f packages/udp2raw-tunnel-helper-1.apk ]]
    )
done
(
    cd "$work"
    INCLUDE_UDP2RAW=false PACKAGES=base
    source "$include"
    [[ "$PACKAGES" == base && ! -d packages ]]
)
if (PROFILE=rpi-3 INCLUDE_UDP2RAW=true; source "$include"); then
    echo "Unsupported profile was accepted." >&2; exit 1
fi
for format in ipk apk invalid; do
    wrong_dir="$work/apks"
    [[ "$format" != apk ]] || wrong_dir="$work/ipks"
    if (PROFILE=redmi_ax6 INCLUDE_UDP2RAW=true UDP2RAW_FORMAT=$format UDP2RAW_PACKAGES_DIR="$wrong_dir"; source "$include"); then
        echo "Wrong package format was accepted." >&2; exit 1
    fi
done
mkdir "$work/missing"
cp "$work/ipks/udp2raw-tunnel_1_test.ipk" "$work/missing/"
if (PROFILE=generic INCLUDE_UDP2RAW=true UDP2RAW_PACKAGES_DIR="$work/missing"; source "$include"); then
    echo "Missing LuCI package was accepted." >&2; exit 1
fi
touch "$work/ipks/udp2raw-tunnel_2_test.ipk"
if (PROFILE=rpi-4 INCLUDE_UDP2RAW=true UDP2RAW_PACKAGES_DIR="$work/ipks"; source "$include"); then
    echo "Ambiguous packages were accepted." >&2; exit 1
fi

export UDP2RAW_TEST_FIXTURE="$work/fixture" RUNNER_TEMP="$work"
mkdir -p "$UDP2RAW_TEST_FIXTURE/sdk/scripts" "$UDP2RAW_TEST_FIXTURE/sdk/package"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "$UDP2RAW_TEST_FIXTURE/feeds.log"\n' > "$UDP2RAW_TEST_FIXTURE/sdk/scripts/feeds"
chmod +x "$UDP2RAW_TEST_FIXTURE/sdk/scripts/feeds"
curl() {
    local url= output=
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -o) output=$2; shift 2 ;;
            https://*) url=$1; shift ;;
            *) shift ;;
        esac
    done
    cp "$UDP2RAW_TEST_FIXTURE/${url##*/}" "$output"
    if [[ "${UDP2RAW_TEST_BAD_CHECKSUM:-false}" == true && "$url" == */sha256sums ]]; then
        printf '%064d  %s\n' 0 "$UDP2RAW_TEST_ARCHIVE" > "$output"
    fi
}
git() {
    case "$1" in
        clone)
            local dest=${!#}
            case "$dest" in
                package/openwrt-udp2raw)
                    [[ "$2" == https://github.com/pgolds/openwrt-udp2raw.git ]]
                    mkdir -p "$dest" ;;
                package/luci-app-udp2raw)
                    [[ "$2" == https://github.com/sensec/luci-app-udp2raw.git ]]
                    mkdir -p "$dest/tools/po2lmo"
                    printf '#\tDEPENDS:=+udp2raw-tunnel\n' > "$dest/Makefile" ;;
                *) return 1 ;;
            esac ;;
        -C)
            [[ "$3 $4" == 'checkout --detach' ]]
            case "$2:$5" in
                package/openwrt-udp2raw:0b4bd362a12b44c6143e40c3fa19b148a3c9dc00) ;;
                package/luci-app-udp2raw:0fc4992fbe933319b67365d4fc1b7f8d7ac028c5) ;;
                *) return 1 ;;
            esac ;;
        *) return 1 ;;
    esac
}
make() {
    local format=${UDP2RAW_TEST_ARTIFACT_FORMAT:-$UDP2RAW_TEST_FORMAT}
    case "$*" in
        defconfig)
            if [[ "$UDP2RAW_TEST_FORMAT" == apk && "${UDP2RAW_TEST_NO_APK_CONFIG:-false}" != true ]]; then
                printf 'CONFIG_USE_APK=y\n' >> .config
            fi ;;
        '-C package/luci-app-udp2raw/tools/po2lmo') ;;
        '-C package/luci-app-udp2raw/tools/po2lmo install PREFIX='*)
            local prefix=${4#PREFIX=}
            [[ "$prefix" == "$RUNNER_TEMP"/udp2raw-sdk.*/host/bin ]]
            printf '#!/bin/sh\nexit 0\n' > "$prefix/po2lmo"
            chmod +x "$prefix/po2lmo" ;;
        *'/compile'*)
            [[ "${UDP2RAW_TEST_COMPILE_FAIL:-false}" != true ]] || return 2
            grep -Fx $'\tDEPENDS:=+udp2raw-tunnel +luci-compat +iptables-nft' package/luci-app-udp2raw/Makefile
            [[ "$(command -v po2lmo)" == "$RUNNER_TEMP"/udp2raw-sdk.*/host/bin/po2lmo ]]
            local package=
            case "$*" in
                *package/openwrt-udp2raw/compile*) package=udp2raw-tunnel ;;
                *package/luci-app-udp2raw/compile*) package=luci-app-udp2raw ;;
                *) return 1 ;;
            esac
            [[ "${UDP2RAW_TEST_MISSING_LUCI:-false}:$package" != true:luci-app-udp2raw ]] || return 0
            mkdir -p bin/packages
            if [[ "$format" == ipk ]]; then
                touch "bin/packages/${package}_1_test.ipk"
            else
                touch "bin/packages/$package-1.apk" "bin/packages/$package-helper-1.apk"
            fi ;;
        *) echo "Unexpected make command: $*" >&2; return 1 ;;
    esac
}
export -f curl git make

for release in 24.10.6 25.12.2; do
    export UDP2RAW_TEST_ARCHIVE="immortalwrt-sdk-$release-fixture.Linux-x86_64.tar.xz"
    tar -cJf "$UDP2RAW_TEST_FIXTURE/$UDP2RAW_TEST_ARCHIVE" -C "$UDP2RAW_TEST_FIXTURE" sdk
    (cd "$UDP2RAW_TEST_FIXTURE"; command sha256sum "$UDP2RAW_TEST_ARCHIVE" > sha256sums)
    export UDP2RAW_TEST_FORMAT=ipk
    targets=(armsr/armv8 bcm27xx/bcm2711 qualcommax/ipq807x)
    if [[ "$release" == 25.* ]]; then
        UDP2RAW_TEST_FORMAT=apk
        targets=(qualcommax/ipq807x)
    fi
    for target in "${targets[@]}"; do
        output="$work/output-$release-${target//\//-}"
        bash "$repo/shell/build-udp2raw.sh" "$release" "$target" "$output"
        [[ "$(find "$output" -type f -name "*.$UDP2RAW_TEST_FORMAT" | wc -l)" == 2 ]]
        grep -Fx "sdk=$release/$target" "$output/build-info.txt"
    done
    for failure in UDP2RAW_TEST_BAD_CHECKSUM UDP2RAW_TEST_MISSING_LUCI UDP2RAW_TEST_COMPILE_FAIL; do
        output="$work/$release-$failure"
        if env "$failure=true" bash "$repo/shell/build-udp2raw.sh" "$release" qualcommax/ipq807x "$output"; then
            echo "$failure was accepted." >&2; exit 1
        fi
        [[ -z "$(find "$output" -type f -name "*.$UDP2RAW_TEST_FORMAT" -print -quit)" ]]
    done
done
grep -Fx 'install luci-compat' "$UDP2RAW_TEST_FIXTURE/feeds.log"
if UDP2RAW_TEST_NO_APK_CONFIG=true bash "$repo/shell/build-udp2raw.sh" 25.12.2 qualcommax/ipq807x "$work/wrong-config"; then
    echo "25.12 SDK without APK configuration was accepted." >&2; exit 1
fi
if UDP2RAW_TEST_ARTIFACT_FORMAT=ipk bash "$repo/shell/build-udp2raw.sh" 25.12.2 qualcommax/ipq807x "$work/wrong-format"; then
    echo "25.12 SDK with IPK artifacts was accepted." >&2; exit 1
fi
if bash "$repo/shell/build-udp2raw.sh" 25.12.2 armsr/armv8 "$work/unsupported"; then
    echo "Unsupported N1 25.12 target was accepted." >&2; exit 1
fi
[[ -z "$(find "$work" -maxdepth 1 -type d -name 'udp2raw-sdk.*' -print -quit)" ]]
echo "udp2raw SDK and ImageBuilder tests passed (compilation mocked)."
