#!/bin/bash
set -euo pipefail

version=${1:?Usage: build-udp2raw.sh version target output}
target=${2:?Missing target}
output=$(realpath -m "${3:?Missing output directory}")
case "$version:$target" in
    24.10.*:armsr/armv8|24.10.*:bcm27xx/bcm2711|24.10.*:qualcommax/ipq807x)
        format=ipk ;;
    25.12.*:qualcommax/ipq807x)
        format=apk ;;
    *) echo "Unsupported udp2raw release/target: $version/$target" >&2; exit 1 ;;
esac
[[ "$version" =~ ^(24\.10|25\.12)\.[0-9]+$ ]] || { echo "Invalid SDK release." >&2; exit 1; }
mkdir -p "$output"
work=$(mktemp -d "${RUNNER_TEMP:-/tmp}/udp2raw-sdk.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
base="https://downloads.immortalwrt.org/releases/$version/targets/$target"
curl -fLsS --retry 3 "$base/sha256sums" -o "$work/sha256sums"
mapfile -t sdks < <(awk '$2 ~ /^\*?immortalwrt-sdk-.*Linux-x86_64\.tar\.(xz|zst)$/ { sub(/^\*/, "", $2); print $2 }' "$work/sha256sums")
[[ ${#sdks[@]} == 1 ]] || { echo "Expected exactly one SDK for $version/$target." >&2; exit 1; }
sdk_archive=${sdks[0]}
curl -fLsS --retry 3 "$base/$sdk_archive" -o "$work/$sdk_archive"
(
    cd "$work"
    awk -v name="$sdk_archive" '$2 == name || $2 == "*" name' sha256sums | sha256sum -c -
)
mkdir "$work/sdk"
tar -xf "$work/$sdk_archive" -C "$work/sdk" --strip-components=1
cd "$work/sdk"

core_ref=0b4bd362a12b44c6143e40c3fa19b148a3c9dc00
luci_ref=0fc4992fbe933319b67365d4fc1b7f8d7ac028c5
git clone https://github.com/pgolds/openwrt-udp2raw.git package/openwrt-udp2raw
git -C package/openwrt-udp2raw checkout --detach "$core_ref"
git clone https://github.com/sensec/luci-app-udp2raw.git package/luci-app-udp2raw
git -C package/luci-app-udp2raw checkout --detach "$luci_ref"

# The old Lua UI omits its core, LuCI compatibility and iptables dependencies.
sed -i 's/^[[:space:]]*#[[:space:]]*DEPENDS:=+udp2raw-tunnel$/\tDEPENDS:=+udp2raw-tunnel +luci-compat +iptables-nft/' \
    package/luci-app-udp2raw/Makefile
grep -Fx $'\tDEPENDS:=+udp2raw-tunnel +luci-compat +iptables-nft' package/luci-app-udp2raw/Makefile
./scripts/feeds update -a
./scripts/feeds install luci-compat
printf '\nCONFIG_PACKAGE_udp2raw-tunnel=m\nCONFIG_PACKAGE_luci-app-udp2raw=m\n' >> .config
make defconfig
for package in udp2raw-tunnel luci-app-udp2raw; do
    grep -Eq "^CONFIG_PACKAGE_$package=[my]$" .config || { echo "$package was not selected." >&2; exit 1; }
done
if [[ "$format" == apk ]] && ! grep -qx 'CONFIG_USE_APK=y' .config; then
    echo "The 25.12 SDK must have CONFIG_USE_APK=y." >&2
    exit 1
fi

mkdir -p "$work/host/bin"
make -C package/luci-app-udp2raw/tools/po2lmo
make -C package/luci-app-udp2raw/tools/po2lmo install PREFIX="$work/host/bin"
export PATH="$work/host/bin:$PATH"
make -j"$(nproc)" package/openwrt-udp2raw/compile V=s
make -j"$(nproc)" package/luci-app-udp2raw/compile V=s

files=()
for package in udp2raw-tunnel luci-app-udp2raw; do
    if [[ "$format" == ipk ]]; then
        pattern="${package}_*.ipk"
    else
        pattern="${package}-[0-9]*.apk"
    fi
    mapfile -t candidates < <(find bin -type f -name "$pattern")
    [[ ${#candidates[@]} == 1 ]] || { echo "Missing or ambiguous $package $format." >&2; exit 1; }
    files+=("${candidates[0]}")
done
cp "${files[@]}" "$output/"
printf 'sdk=%s/%s\ncore=%s\nluci=%s\n' "$version" "$target" "$core_ref" "$luci_ref" > "$output/build-info.txt"
