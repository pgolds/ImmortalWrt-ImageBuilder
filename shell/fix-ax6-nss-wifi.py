#!/usr/bin/env python3
"""Adapt ZqinKing's legacy Wi-Fi defaults hook to native deferred detection."""

import sys
from pathlib import Path


OLD = """    if is_vikingyfy_owrt_build; then
        local wifi_detect_path="""

NEW = """    local native_hotplug="$BUILD_DIR/package/network/config/wifi-scripts/files/etc/hotplug.d/ieee80211/10-wifi-detect"
    local native_command='[ "${ACTION}" = "add" ] && [ -f /etc/board.json ] && /sbin/wifi config --hotplug'
    if is_vikingyfy_owrt_build && [[ -f "$native_hotplug" ]] &&
        [[ "$(awk '!/^[[:space:]]*#/ && NF { print }' "$native_hotplug")" = "$native_command" ]]; then
        local native_root="$BUILD_DIR/package/network/config/wifi-scripts/files"
        local expected
        for expected in \\
            "const DEFERRED = 75;" \\
            "function retry_hotplug(bus)" \\
            "cfg.commit('wireless')" \\
            "get_all('/etc/config/router-tool')" \\
            "if (bus && ARGV[0] == '--hotplug')" \\
            "retry_hotplug(bus);"; do
            if ! grep -Fq "$expected" "$native_root/lib/wifi/mac80211.uc"; then
                echo "AX6 NSS: unsupported native Wi-Fi generator: missing $expected" >&2
                return 1
            fi
        done
        for expected in \\
            'ucode /lib/wifi/mac80211.uc "$1"' \\
            '75) ucode /lib/wifi/mac80211.uc --deferred' \\
            'config) wifi_config "$2"'; do
            if ! grep -Fq "$expected" "$native_root/sbin/wifi"; then
                echo "AX6 NSS: unsupported native Wi-Fi command: missing $expected" >&2
                return 1
            fi
        done
        # Detection, commits and retry are handled together by native ucode.
        # A separate legacy UCI writer can race the deferred worker.
        rm -f "$wifi_defaults_path"
        echo "AX6 NSS: retaining native deferred Wi-Fi defaults; no legacy hotplug hook."
    elif is_vikingyfy_owrt_build; then
        local wifi_detect_path="""


def patch(upstream):
    path = Path(upstream) / "wrt_core/modules/default_settings.sh"
    text = path.read_text(encoding="utf-8")
    if NEW in text:
        return
    if text.count(OLD) != 1:
        raise ValueError("Unsupported upstream Wi-Fi defaults hook; refusing to patch")
    path.write_text(text.replace(OLD, NEW, 1), encoding="utf-8", newline="\n")


if __name__ == "__main__":
    patch(sys.argv[1])
