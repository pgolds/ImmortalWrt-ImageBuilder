#!/usr/bin/env bash
set -euo pipefail

fail() {
    echo "AX6 stock NSS: $*" >&2
    exit 1
}

require_line() {
    grep -Fxq -- "$2" "$1" || fail "Missing '$2' in $1"
}

case "${1:-}" in
    prepare)
        upstream=${2:?Missing upstream directory}
        source_ref=${3:?Missing source commit}
        [[ $source_ref =~ ^[0-9a-f]{40}$ ]] || fail "Expected a full source commit"
        ini="$upstream/wrt_core/compilecfg/redmi_ax6_immwrt.ini"
        config="$upstream/wrt_core/deconfig/redmi_ax6_immwrt.config"
        require_line "$ini" "REPO_BRANCH=owrt"
        require_line "$ini" "CONFIG_FRAGMENTS=nssppe,proxy"
        require_line "$config" "CONFIG_TARGET_DEVICE_qualcommax_ipq807x_DEVICE_redmi_ax6-stock=y"
        sed -i '/^COMMIT_HASH=/d' "$ini"
        printf '\nCOMMIT_HASH=%s\n' "$source_ref" >> "$ini"
        # Upstream enables both layouts; never ship the expand image on this path.
        sed -i \
            -e '/^CONFIG_TARGET_DEVICE_qualcommax_ipq807x_DEVICE_redmi_ax6=/d' \
            -e '/^CONFIG_TARGET_DEVICE_PACKAGES_qualcommax_ipq807x_DEVICE_redmi_ax6=/d' \
            "$config"
        ;;
    check-config)
        config=${2:?Missing build config}
        for symbol in \
            TARGET_qualcommax TARGET_qualcommax_ipq807x \
            TARGET_DEVICE_qualcommax_ipq807x_DEVICE_redmi_ax6-stock \
            ATH11K_NSS_WIFI NSS_FIRMWARE_VERSION_11_4; do
            require_line "$config" "CONFIG_$symbol=y"
        done
        # Per-device rootfs builds can select packages as modules.
        for package in kmod-nss-wifi-drv ath11k-firmware-ipq8074-ddwrt \
            nss-firmware-ipq807x qca-ppe-qos; do
            grep -Eq "^CONFIG_PACKAGE_${package}=(y|m)$" "$config" ||
                fail "Missing package selection: $package"
        done
        if grep -Eq '^CONFIG_TARGET_DEVICE_.*=y$' "$config"; then
            unexpected=$(grep -E '^CONFIG_TARGET_DEVICE_.*=y$' "$config" |
                grep -Fvx 'CONFIG_TARGET_DEVICE_qualcommax_ipq807x_DEVICE_redmi_ax6-stock=y' || true)
            [[ -z $unexpected ]] || fail "Unexpected device selection: $unexpected"
        fi
        ;;
    collect)
        target=${2:?Missing target output directory}
        output=${3:?Missing artifact directory}
        shopt -s nullglob
        images=("$target/"*-redmi_ax6-stock-squashfs-sysupgrade.bin)
        manifests=("$target/"*-redmi_ax6-stock.manifest)
        [[ ${#images[@]} == 1 && ${#manifests[@]} == 1 ]] ||
            fail "Expected exactly one stock sysupgrade image and manifest"
        for package in kmod-nss-wifi-drv nss-firmware-ipq807x \
            ath11k-firmware-ipq8074-ddwrt qca-ppe-qos; do
            grep -Eq "^${package} - " "${manifests[0]}" ||
                fail "Missing acceleration package in manifest: $package"
        done
        if [[ -n ${4:-} ]]; then
            while read -r package; do
                awk -v name="$package" '$1 == name && $2 == "-" { found=1 } END { exit !found }' "${manifests[0]}" ||
                    fail "Missing project package in manifest: $package"
            done < "$4"
        fi
        [[ -s ${images[0]} ]] || fail "Empty stock image"
        mkdir -p "$output"
        cp "${images[0]}" "${manifests[0]}" "$output/"
        (
            cd "$output"
            sha256sum -- *-redmi_ax6-stock-squashfs-sysupgrade.bin \
                *-redmi_ax6-stock.manifest > SHA256SUMS
        )
        ;;
    *)
        fail "Usage: $0 {prepare UPSTREAM SOURCE_COMMIT|check-config CONFIG|collect TARGET OUTPUT [PACKAGE_LIST]}"
        ;;
esac
