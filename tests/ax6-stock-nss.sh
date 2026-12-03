#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
script="$root/shell/ax6-stock-nss.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

reject() {
    if bash "$script" "$@" >"$tmp/rejected.log" 2>&1; then
        echo "Expected failure: $*" >&2
        exit 1
    fi
}

mkdir -p "$tmp/upstream/wrt_core/compilecfg" "$tmp/upstream/wrt_core/deconfig"
ini="$tmp/upstream/wrt_core/compilecfg/redmi_ax6_immwrt.ini"
config="$tmp/upstream/wrt_core/deconfig/redmi_ax6_immwrt.config"
printf '%s\n' REPO_BRANCH=owrt CONFIG_FRAGMENTS=nssppe,proxy > "$ini"
printf '%s\n' \
    CONFIG_TARGET_DEVICE_qualcommax_ipq807x_DEVICE_redmi_ax6-stock=y \
    CONFIG_TARGET_DEVICE_qualcommax_ipq807x_DEVICE_redmi_ax6=y \
    'CONFIG_TARGET_DEVICE_PACKAGES_qualcommax_ipq807x_DEVICE_redmi_ax6="ipq-wifi-redmi_ax6"' > "$config"
ref=f916023909726d51d5fd4ec1ff840e35f5a98f1c
bash "$script" prepare "$tmp/upstream" "$ref"
bash "$script" prepare "$tmp/upstream" "$ref"
test "$(grep -c '^COMMIT_HASH=' "$ini")" = 1
grep -Fxq "COMMIT_HASH=$ref" "$ini"
! grep -q 'DEVICE_redmi_ax6=' "$config"
! grep -q 'PACKAGES_.*DEVICE_redmi_ax6=' "$config"
grep -Fxq CONFIG_TARGET_DEVICE_qualcommax_ipq807x_DEVICE_redmi_ax6-stock=y "$config"
reject prepare "$tmp/upstream" main

for symbol in TARGET_qualcommax TARGET_qualcommax_ipq807x \
    PACKAGE_kmod-nss-wifi-drv PACKAGE_ath11k-firmware-ipq8074-ddwrt \
    PACKAGE_nss-firmware-ipq807x PACKAGE_qca-ppe-qos \
    ATH11K_NSS_WIFI NSS_FIRMWARE_VERSION_11_4; do
    printf 'CONFIG_%s=y\n' "$symbol" >> "$config"
done
bash "$script" check-config "$config"
cp "$config" "$tmp/good.config"
sed 's/^CONFIG_PACKAGE_\(.*\)=y$/CONFIG_PACKAGE_\1=m/' "$tmp/good.config" > "$config"
bash "$script" check-config "$config"
cp "$tmp/good.config" "$config"
printf '%s\n' CONFIG_TARGET_DEVICE_qualcommax_ipq807x_DEVICE_redmi_ax6=y >> "$config"
reject check-config "$config"
sed '/^CONFIG_PACKAGE_kmod-nss-wifi-drv=/d' "$tmp/good.config" > "$config"
reject check-config "$config"
sed '/^CONFIG_ATH11K_NSS_WIFI=/d' "$tmp/good.config" > "$config"
reject check-config "$config"

mkdir -p "$tmp/target"
image="$tmp/target/immortalwrt-test-redmi_ax6-stock-squashfs-sysupgrade.bin"
manifest="$tmp/target/immortalwrt-test-redmi_ax6-stock.manifest"
reject collect "$tmp/target" "$tmp/output"
grep -Fq 'Stock sysupgrade images found: 0' "$tmp/rejected.log"
test -f "$tmp/output/target-files.txt"
printf 'fixture\n' > "$image"
for package in kmod-nss-wifi-drv nss-firmware-ipq807x \
    ath11k-firmware-ipq8074-ddwrt qca-ppe-qos; do
    printf '%s - 1.0\n' "$package" >> "$manifest"
done
bash "$script" collect "$tmp/target" "$tmp/output"
(cd "$tmp/output" && sha256sum -c SHA256SUMS)
# Full source builds emit IMG_PREFIX.manifest without a device suffix.
generic_manifest="$tmp/target/immortalwrt-test.manifest"
mv "$manifest" "$generic_manifest"
bash "$script" collect "$tmp/target" "$tmp/generic-output"
cmp "$generic_manifest" "$tmp/generic-output/$(basename "$manifest")"
(cd "$tmp/generic-output" && sha256sum -c SHA256SUMS)
# Never substitute a manifest from a different build.
mv "$generic_manifest" "$tmp/target/other-build.manifest"
reject collect "$tmp/target" "$tmp/output"
mv "$tmp/target/other-build.manifest" "$manifest"
cp "$image" "$tmp/target/other-redmi_ax6-stock-squashfs-sysupgrade.bin"
reject collect "$tmp/target" "$tmp/output"
rm "$tmp/target/other-redmi_ax6-stock-squashfs-sysupgrade.bin"
printf 'tutuicmptunnel\nluci-app-tutuicmptunnel\nudp2raw-tunnel\nluci-app-udp2raw\n' > "$tmp/project-packages.txt"
for package in tutuicmptunnel luci-app-tutuicmptunnel udp2raw-tunnel luci-app-udp2raw; do
    printf '%s - 1.0\n' "$package" >> "$manifest"
done
bash "$script" collect "$tmp/target" "$tmp/output" "$tmp/project-packages.txt"
sed -i '/^tutuicmptunnel /d' "$manifest"
reject collect "$tmp/target" "$tmp/output" "$tmp/project-packages.txt"
printf 'tutuicmptunnel - 1.0\n' >> "$manifest"
sed -i '/^kmod-nss-wifi-drv /d' "$manifest"
reject collect "$tmp/target" "$tmp/output"
printf 'kmod-nss-wifi-drv - 1.0\n' >> "$manifest"
: > "$image"
reject collect "$tmp/target" "$tmp/output"
echo "AX6 stock NSS tests passed"
