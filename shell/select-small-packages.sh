#!/bin/bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
version=${1:?Missing release}
PROFILE=${2:?Missing profile}
CUSTOM_PACKAGES=
case "$version:$PROFILE" in
    24.10.*:generic|24.10.*:rpi-4|24.10.*:redmi_ax6|24.10.*:redmi_ax6-stock)
        source "$repo/shell/custom-packages.sh" ;;
    25.12.*:redmi_ax6|25.12.*:redmi_ax6-stock)
        source "$repo/shell/apk-custom-packages.sh" ;;
    *) echo "Unsupported small-package release/profile: $version/$PROFILE" >&2; exit 1 ;;
esac

# These are also selected directly by the four ImageBuilder build scripts.
requested="luci-theme-argon luci-app-argon-config luci-i18n-argon-config-zh-cn $CUSTOM_PACKAGES"
[[ "$PROFILE" != generic ]] || requested+=" luci-app-amlogic luci-i18n-amlogic-zh-cn"
declare -A selected=()
for package in $requested; do
    if [[ "$package" == -* ]]; then
        unset "selected[${package#-}]"
    else
        selected[$package]=1
    fi
done
# Some upstream LuCI packages do not declare their core as a hard dependency.
for pair in 'luci-app-lucky:lucky' 'luci-app-ddns-go:ddns-go' \
    'luci-app-quickstart:quickstart' 'luci-app-quickfile:quickfile'; do
    app=${pair%:*}
    core=${pair#*:}
    translation="luci-i18n-${app#luci-app-}-zh-cn"
    if [[ -n "${selected[$app]:-}${selected[$translation]:-}" ]]; then
        selected[$core]=1
    fi
done
while read -r path packages; do
    [[ -n "$path" && "$path" != \#* ]] || continue
    for package in $packages; do
        if [[ -n "${selected[$package]:-}" ]]; then
            for output in $packages; do
                printf '%s\t%s\n' "$path" "$output"
            done
            break
        fi
    done
done < "$repo/shell/small-package-recipes.txt"
