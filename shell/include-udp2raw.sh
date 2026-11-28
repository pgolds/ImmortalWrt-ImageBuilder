#!/bin/bash
# Source after package preparation, which clears packages/.
if [[ "${INCLUDE_UDP2RAW:-false}" != true ]]; then
    return 0
fi
case "$PROFILE" in
    generic|rpi-4|redmi_ax6|redmi_ax6-stock) ;;
    *) echo "udp2raw is not enabled for profile $PROFILE." >&2; return 1 ;;
esac
_udp_dir=${UDP2RAW_PACKAGES_DIR:-/home/build/immortalwrt/udp2raw-packages}
_udp_files=()
for _udp_package in udp2raw-tunnel luci-app-udp2raw; do
    case "${UDP2RAW_FORMAT:-ipk}" in
        ipk) _udp_candidates=("$_udp_dir"/"$_udp_package"_*.ipk) ;;
        apk) _udp_candidates=("$_udp_dir"/"$_udp_package"-[0-9]*.apk) ;;
        *) echo "Unsupported udp2raw package format." >&2; return 1 ;;
    esac
    if [[ ${#_udp_candidates[@]} != 1 || ! -f "${_udp_candidates[0]}" ]]; then
        echo "Missing or ambiguous $_udp_package package." >&2
        return 1
    fi
    _udp_files+=("${_udp_candidates[0]}")
done
mkdir -p packages || return 1
cp "${_udp_files[@]}" packages/ || return 1
PACKAGES="$PACKAGES udp2raw-tunnel luci-app-udp2raw"
unset _udp_dir _udp_files _udp_package _udp_candidates
