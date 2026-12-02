#!/bin/bash
set -euo pipefail

version=${1:?Usage: build-tutuicmptunnel.sh version target output [n1]}
target=${2:?Missing target}
output=$(realpath -m "${3:?Missing output directory}")
mode=${4:-sdk}
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
if [[ "$version" =~ ^24\.10\.[0-9]+$ ]]; then
    tools_pattern='tutuicmptunnel_*.ipk'
    modules_pattern='kmod-tutuicmptunnel_*.ipk'
    luci_pattern='luci-app-tutuicmptunnel_*.ipk'
elif [[ "$version" =~ ^25\.12\.[0-9]+$ ]]; then
    # APK names use a hyphen before the version, unlike IPK names.
    # https://github.com/immortalwrt/immortalwrt/blob/openwrt-25.12/include/package-pack.mk
    tools_pattern='tutuicmptunnel-[0-9]*.apk'
    modules_pattern='kmod-tutuicmptunnel-[0-9]*.apk'
    luci_pattern='luci-app-tutuicmptunnel-[0-9]*.apk'
else
    echo "Only 24.10 IPK and 25.12 APK SDKs are supported." >&2
    exit 1
fi
case "$target:$mode" in
    bcm27xx/bcm2711:sdk|qualcommax/ipq807x:sdk|armsr/armv8:n1) ;;
    *) echo "Unsupported target/mode: $target:$mode" >&2; exit 1 ;;
esac
mkdir -p "$output"
work=$(mktemp -d "${RUNNER_TEMP:-/tmp}/tutuicmptunnel-sdk.XXXXXX")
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

# Follow the upstream SDK recipe, pinning the source instead of its moving HEAD.
# https://github.com/hrimfaxi/openwrt-tutuicmptunnel-kmod/blob/main/README.md
git clone --depth=1 https://github.com/hrimfaxi/openwrt-tutuicmptunnel-kmod.git package/tutuicmptunnel
source_ref=$(git ls-remote https://github.com/hrimfaxi/tutuicmptunnel-kmod.git HEAD | awk '{print $1}')
[[ "$source_ref" =~ ^[0-9a-f]{40}$ ]]
sed -i "s/^PKG_SOURCE_VERSION:=HEAD$/PKG_SOURCE_VERSION:=$source_ref/" package/tutuicmptunnel/Makefile
grep -Fx "PKG_SOURCE_VERSION:=$source_ref" package/tutuicmptunnel/Makefile
if [[ "$mode" == n1 ]]; then
    # Flippy supplies the module; never install an armsr kernel dependency on N1.
    sed -i 's/+kmod-tutuicmptunnel //g' package/tutuicmptunnel/Makefile
    if grep -Fq '+kmod-tutuicmptunnel' package/tutuicmptunnel/Makefile; then
        echo "Cannot remove the SDK kernel dependency for N1." >&2
        exit 1
    fi
fi
cp -R "$repo/package/luci-app-tutuicmptunnel" package/
./scripts/feeds update -a
./scripts/feeds install libmnl
./scripts/feeds install luci-base rpcd-mod-file jshn flock
printf '\nCONFIG_PACKAGE_tutuicmptunnel=m\nCONFIG_PACKAGE_luci-app-tutuicmptunnel=m\n' >> .config
if [[ "$mode" == sdk ]]; then
    printf 'CONFIG_PACKAGE_kmod-tutuicmptunnel=m\n' >> .config
fi
make defconfig
grep -qx 'CONFIG_PACKAGE_luci-app-tutuicmptunnel=m' .config ||
    { echo "LuCI package was not selected; check SDK feeds." >&2; exit 1; }
if [[ "$version" == 25.12.* ]] && ! grep -qx 'CONFIG_USE_APK=y' .config; then
    echo "The 25.12 SDK must have CONFIG_USE_APK=y." >&2
    exit 1
fi
compile_args=()
if [[ "$mode" == n1 ]]; then
    # Keep the pinned sources for the subsequent Flippy module build.
    # https://github.com/immortalwrt/immortalwrt/blob/openwrt-24.10/include/package.mk
    compile_args+=(CONFIG_AUTOREMOVE=)
fi
make -j"$(nproc)" package/tutuicmptunnel/compile V=s "${compile_args[@]}"
make -j"$(nproc)" package/luci-app-tutuicmptunnel/compile V=s

mapfile -t tools < <(find bin -type f -name "$tools_pattern")
[[ ${#tools[@]} == 1 ]] || { echo "Missing or ambiguous userspace package." >&2; exit 1; }
cp "${tools[0]}" "$output/"
mapfile -t luci < <(find bin -type f -name "$luci_pattern")
[[ ${#luci[@]} == 1 ]] || { echo "Missing or ambiguous LuCI package." >&2; exit 1; }
cp "${luci[0]}" "$output/"
if [[ "$mode" == sdk ]]; then
    mapfile -t modules < <(find bin -type f -name "$modules_pattern")
    [[ ${#modules[@]} == 1 ]] || { echo "Missing or ambiguous kernel package." >&2; exit 1; }
    cp "${modules[0]}" "$output/"
else
    mapfile -t sources < <(find build_dir -type f -path '*/tutuicmptunnel-*/kmod/Makefile')
    [[ ${#sources[@]} == 1 ]] || { echo "Cannot locate module sources." >&2; exit 1; }
    realpath "$(dirname "${sources[0]}")" > "$output/module-source-dir"
    printf '%s\n' n1 > "$output/mode"
fi
printf 'sdk=%s/%s\nsource=%s\npackage=%s\n' "$version" "$target" "$source_ref" \
    "$(git -C package/tutuicmptunnel rev-parse HEAD)" > "$output/build-info.txt"
