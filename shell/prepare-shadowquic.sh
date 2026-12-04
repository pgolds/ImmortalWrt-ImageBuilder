#!/bin/bash
set -euo pipefail

profile=${1:?Missing device profile}
case "$profile" in
    redmi_ax6|redmi_ax6-stock) ;;
    *) exit 0 ;;
esac
files=${2:?Missing ImageBuilder files directory}
url=https://github.com/spongebob888/shadowquic/releases/download/v0.4.15/shadowquic-aarch64-linux-musl
sha256=1a877cb248cf033fc5076a08e814b675a267f24cb0a82fc5598332a6a1588f55
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
curl -fLsS --retry 3 --connect-timeout 20 --max-time 300 "$url" -o "$work/shadowquic"
printf '%s  %s\n' "$sha256" "$work/shadowquic" | sha256sum -c -
install -Dm755 "$work/shadowquic" "$files/usr/bin/shadowquic"
echo "Installed ShadowQUIC v0.4.15 for $profile: /usr/bin/shadowquic"
