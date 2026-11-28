#!/bin/bash
set -euo pipefail

version=${1:?Usage: build-n1-tutuicmptunnel.sh kernel-version packages output}
packages=$(realpath "${2:?Missing SDK package directory}")
output=$(realpath -m "${3:?Missing kernel output directory}")
[[ "$version" =~ ^(5\.(4|10|15)|6\.(1|6|12))\.[0-9]+$ ]] || { echo "Unsupported N1 kernel: $version" >&2; exit 1; }
[[ "$(cat "$packages/mode")" == n1 ]]
module_source=$(cat "$packages/module-source-dir")
[[ -f "$module_source/Makefile" ]]
series=${version%.*}
repo="unifreq/linux-$series.y"
work=$(mktemp -d "${RUNNER_TEMP:-/tmp}/tutuicmptunnel-n1.XXXXXX")
mkdir -p "$output" "$work/linux" "$work/modules" "$work/boot"
api_headers=(-H 'Accept: application/vnd.github+json')
if [[ -n "${GH_TOKEN:-}" ]]; then
    api_headers+=(-H "Authorization: Bearer $GH_TOKEN")
fi

# The Flippy repositories use "up to <version>" commits, not release tags.
page=1
source_ref=
while [[ -z "$source_ref" ]]; do
    commits=$(curl -fLsS --retry 3 "${api_headers[@]}" \
        "https://api.github.com/repos/$repo/commits?path=Makefile&per_page=100&page=$page")
    [[ "$(jq 'length' <<< "$commits")" != 0 ]] || { echo "Cannot find $version in $repo." >&2; exit 1; }
    source_ref=$(jq -r --arg version "$version" \
        '[.[] | select((.commit.message | split("\n")[0] | split(" ") | last) == $version)][0].sha // empty' <<< "$commits")
    page=$((page + 1))
done
curl -fLsS --retry 3 "https://codeload.github.com/$repo/tar.gz/$source_ref" -o "$work/linux.tar.gz"
tar -xzf "$work/linux.tar.gz" -C "$work/linux" --strip-components=1
git clone --depth=1 https://github.com/unifreq/arm64-kernel-configs.git "$work/configs"
mapfile -t configs < <(find "$work/configs/mainline/$series" -maxdepth 1 -type f -name 'config-*' | sort -V)
[[ ${#configs[@]} -gt 0 ]] || { echo "No Flippy config for $series." >&2; exit 1; }
config=${configs[${#configs[@]}-1]}
cp "$config" "$work/linux/.config"
export ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- LOCALVERSION=
cd "$work/linux"
[[ "$(make -s kernelversion)" == "$version" ]] || { echo "Kernel source version mismatch." >&2; exit 1; }

# Rebuild all modules with our own release name; never mix with prebuilt Flippy modules.
scripts/config --set-str LOCALVERSION '-flippy-tutu+' --disable LOCALVERSION_AUTO \
    --disable WERROR --disable LTO_CLANG --enable LTO_NONE --disable CFI_CLANG \
    --disable DEBUG_INFO --enable DEBUG_INFO_NONE --disable DEBUG_INFO_BTF \
    --disable DEBUG_INFO_BTF_MODULES --disable GCC_PLUGINS \
    --disable MODULE_SIG --disable MODULE_COMPRESS --enable MODULE_COMPRESS_NONE \
    --set-str SYSTEM_TRUSTED_KEYS '' --set-str SYSTEM_REVOCATION_KEYS '' \
    --enable BLK_DEV_INITRD --enable DEVTMPFS --enable BTRFS_FS
make olddefconfig
make -j"$(nproc)" Image modules dtbs
release=$(make -s kernelrelease)
[[ "$release" == "$version-flippy-tutu+" ]]
make modules_install INSTALL_MOD_PATH="$work/modules" INSTALL_MOD_STRIP=1

# Use exactly the same tutuicmptunnel source already used to build the musl tools.
make M="$module_source" clean
make -j"$(nproc)" M="$module_source" modules
module_vermagic=$(modinfo -F vermagic "$module_source/tutuicmptunnel.ko")
[[ "$module_vermagic" == "$release "* ]] || { echo "Module ABI mismatch: $module_vermagic (expected $release)." >&2; exit 1; }
install -Dm644 "$module_source/tutuicmptunnel.ko" \
    "$work/modules/lib/modules/$release/extra/tutuicmptunnel.ko"
depmod -b "$work/modules" -F System.map "$release"
cp arch/arm64/boot/Image "$work/boot/vmlinuz-$release"
cp System.map "$work/boot/System.map-$release"
cp .config "$work/boot/config-$release"
[[ -f arch/arm64/boot/dts/amlogic/meson-gxl-s905d-phicomm-n1.dtb ]]

# Upstream post-kernel.sh also generates an arm64 initramfs. Generate it against
# the newly built modules, rather than copying an old initrd with incompatible drivers.
# https://github.com/unifreq/arm64-kernel-configs/blob/main/kernel_scripts/post-kernel.sh
docker run --rm --platform linux/arm64 \
    -v "$work/modules/lib/modules:/lib/modules" \
    -v "$work/boot:/boot" \
    -e KERNEL_RELEASE="$release" \
    debian:bookworm-slim /bin/bash -euc '
        export DEBIAN_FRONTEND=noninteractive
        apt-get update
        apt-get install -y --no-install-recommends initramfs-tools busybox kmod btrfs-progs u-boot-tools
        printf "COMPRESS=gzip\nMODULES=most\nBUSYBOX=y\n" > /etc/initramfs-tools/conf.d/tutuicmptunnel
        mkinitramfs -o "/boot/initrd.img-$KERNEL_RELEASE" "$KERNEL_RELEASE"
        mkimage -A arm64 -O linux -T ramdisk -C gzip -n initramfs \
            -d "/boot/initrd.img-$KERNEL_RELEASE" "/boot/uInitrd-$KERNEL_RELEASE"
    '
[[ -s "$work/boot/uInitrd-$release" ]]
# The packer extracts boot files onto FAT, which cannot restore runner UID/GID.
tar --owner=0 --group=0 --numeric-owner -czf "$output/boot-$release.tar.gz" -C "$work/boot" \
    "vmlinuz-$release" "System.map-$release" "config-$release" \
    "initrd.img-$release" "uInitrd-$release"
tar --owner=0 --group=0 --numeric-owner -czf "$output/modules-$release.tar.gz" -C "$work/modules/lib/modules" "$release"
find arch/arm64/boot/dts/amlogic -name '*.dtb' -printf '%P\n' > "$work/dtb-list"
tar --owner=0 --group=0 --numeric-owner -czf "$output/dtb-amlogic-$release.tar.gz" -C arch/arm64/boot/dts/amlogic -T "$work/dtb-list"
tar -tzf "$output/modules-$release.tar.gz" > "$work/module-list"
grep -Fx "$release/extra/tutuicmptunnel.ko" "$work/module-list"
printf 'kernel=%s@%s\nconfig=%s@%s\nrelease=%s\n' "$repo" "$source_ref" \
    "$(basename "$config")" "$(git -C "$work/configs" rev-parse HEAD)" "$release" \
    >> "$packages/build-info.txt"
(
    cd "$output"
    sha256sum "boot-$release.tar.gz" "modules-$release.tar.gz" "dtb-amlogic-$release.tar.gz" > sha256sums
    sha256sum -c sha256sums
)
