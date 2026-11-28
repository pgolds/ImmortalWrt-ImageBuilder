#!/bin/bash
set -euo pipefail

profile=${1:?Missing profile}
requested=" ${2:-} "
case "$profile" in
    redmi_ax6|redmi_ax6-stock) ;;
    *) exit 0 ;;
esac

shopt -s nullglob
missing=()
for package in easytier-noweb luci-app-easytier; do
    [[ "$requested" == *" $package "* ]] || continue
    candidates=(packages/"$package"-[0-9]*.apk)
    case ${#candidates[@]} in
        0) missing+=("$package") ;;
        1) ;;
        *) echo "Ambiguous local APKs for $package." >&2; exit 1 ;;
    esac
done
[[ ${#missing[@]} != 0 ]] || exit 0

# Official release: SNAPSHOT archives contain OpenWrt APKs, not Android APKs.
# https://github.com/EasyTier/luci-app-easytier/releases/tag/v2.6.4
version=2.6.4
sha256=f2b7c1ffec51ff5a7a06162b6be8ee319b363157eef2be0a9bbca25598c50ef5
url="https://github.com/EasyTier/luci-app-easytier/releases/download/v$version/EasyTier-v$version-aarch64_cortex-a53-SNAPSHOT.zip"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
echo "Downloading missing EasyTier APKs: ${missing[*]} (v$version, aarch64_cortex-a53)"
curl -fLsS --retry 3 --connect-timeout 15 --max-time 300 "$url" -o "$work/easytier.zip"
printf '%s  %s\n' "$sha256" "$work/easytier.zip" | sha256sum -c -
unzip -q "$work/easytier.zip" -d "$work/unpack"

files=()
for package in "${missing[@]}"; do
    mapfile -t candidates < <(find "$work/unpack" -type f -name "$package-[0-9]*.apk")
    if [[ ${#candidates[@]} != 1 ]]; then
        echo "Missing or ambiguous official APK for $package." >&2
        exit 1
    fi
    files+=("${candidates[0]}")
done
mkdir -p packages
cp "${files[@]}" packages/
