#!/bin/bash
# Sourced after the existing package preparation, which clears packages/.
if [[ "${INCLUDE_TUTUICMPTUNNEL:-false}" != true ]]; then
    return 0
fi
case "${TUTUICMPTUNNEL_N1:-false}:$PROFILE" in
    true:generic|false:rpi-4|false:redmi_ax6|false:redmi_ax6-stock) ;;
    *) echo "tutuicmptunnel is not enabled for profile $PROFILE." >&2; return 1 ;;
esac
_tutu_dir=${TUTUICMPTUNNEL_PACKAGES_DIR:-/home/build/immortalwrt/tutuicmptunnel-packages}
case "${TUTUICMPTUNNEL_FORMAT:-ipk}" in
    ipk)
        _tutu_tools=("$_tutu_dir"/tutuicmptunnel_*.ipk)
        _tutu_modules=("$_tutu_dir"/kmod-tutuicmptunnel_*.ipk)
        _tutu_luci=("$_tutu_dir"/luci-app-tutuicmptunnel_*.ipk)
        ;;
    apk)
        _tutu_tools=("$_tutu_dir"/tutuicmptunnel-[0-9]*.apk)
        _tutu_modules=("$_tutu_dir"/kmod-tutuicmptunnel-[0-9]*.apk)
        _tutu_luci=("$_tutu_dir"/luci-app-tutuicmptunnel-[0-9]*.apk)
        ;;
    *) echo "Unsupported tutuicmptunnel package format." >&2; return 1 ;;
esac
if [[ ${#_tutu_tools[@]} != 1 || ! -f "${_tutu_tools[0]}" ]]; then
    echo "Missing or ambiguous tutuicmptunnel userspace package." >&2
    return 1
fi
if [[ ${#_tutu_luci[@]} != 1 || ! -f "${_tutu_luci[0]}" ]]; then
    echo "Missing or ambiguous luci-app-tutuicmptunnel package." >&2
    return 1
fi
if [[ "${TUTUICMPTUNNEL_N1:-false}" == true ]]; then
    if [[ ! -f "$_tutu_dir/mode" || "$(cat "$_tutu_dir/mode")" != n1 || -f "${_tutu_modules[0]}" ]]; then
        echo "N1 requires the userspace-only package, not an SDK kmod." >&2
        return 1
    fi
    mkdir -p files/etc/modules.d || return 1
    printf '%s\n' tutuicmptunnel > files/etc/modules.d/99-tutuicmptunnel || return 1
else
    if [[ -f "$_tutu_dir/mode" || ${#_tutu_modules[@]} != 1 || ! -f "${_tutu_modules[0]}" ]]; then
        echo "Missing or ambiguous SDK kmod-tutuicmptunnel package." >&2
        return 1
    fi
fi
mkdir -p packages || return 1
cp "${_tutu_tools[0]}" packages/ || return 1
cp "${_tutu_luci[0]}" packages/ || return 1
PACKAGES="$PACKAGES tutuicmptunnel luci-app-tutuicmptunnel"
if [[ "${TUTUICMPTUNNEL_N1:-false}" != true ]]; then
    cp "${_tutu_modules[0]}" packages/ || return 1
    PACKAGES="$PACKAGES kmod-tutuicmptunnel"
fi
unset _tutu_dir _tutu_tools _tutu_modules _tutu_luci
