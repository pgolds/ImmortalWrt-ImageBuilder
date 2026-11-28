#!/bin/bash
set -euo pipefail

profile=${1:?Missing device profile}
case "$profile" in
    redmi_ax6|redmi_ax6-stock) ;;
    *) exit 0 ;;
esac
files=${2:?Missing ImageBuilder files directory}
url=https://github.com/spongebob888/shadowquic/releases/download/v0.4.14/shadowquic-aarch64-linux-musl
sha256=ebe041c61ce74ac80a09ec3d05aea12a929ab201a78b5a9e7763ec86f4a79f2b
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
curl -fLsS --retry 3 --connect-timeout 20 --max-time 300 "$url" -o "$work/shadowquic"
printf '%s  %s\n' "$sha256" "$work/shadowquic" | sha256sum -c -
install -Dm755 "$work/shadowquic" "$files/usr/bin/shadowquic"
echo "Installed ShadowQUIC v0.4.14 for $profile: /usr/bin/shadowquic"
