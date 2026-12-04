#!/usr/bin/env bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export NSS_TEST_ROOT="$tmp"
export NSS_TEST_REPO="$repo"
if ! python3 --version >/dev/null 2>&1; then
    python3() { python "$@"; }
    export -f python3
fi

git() {
    local dest name
    case "$1" in
        clone)
            dest=${!#}
            if [[ $dest == */small ]]; then
                cp -a "$NSS_TEST_ROOT/small" "$dest"
            else
                mkdir -p "$dest"
                cp "$NSS_TEST_REPO/tests/fixtures/tutuicmptunnel-configure.mk" "$dest/Makefile"
            fi
            ;;
        ls-remote) printf '%040d\tHEAD\n' 1 ;;
        init)
            dest=$2
            mkdir -p "$dest"
            printf 'include $(TOPDIR)/rules.mk\n' > "$dest/Makefile"
            if [[ $dest == */luci-app-udp2raw ]]; then
                printf '# DEPENDS:=+udp2raw-tunnel\n' >> "$dest/Makefile"
            fi
            ;;
        -C)
            [[ $3 != rev-parse ]] || printf '%040d\n' 1
            ;;
        *) echo "Unexpected git call: $*" >&2; return 1 ;;
    esac
}
make() {
    [[ $* == defconfig ]]
    # LuCI translations depend on their app; they do not select it.
    if ! grep -Fxq 'CONFIG_PACKAGE_luci-app-passwall=y' .config; then
        sed -i '/^CONFIG_PACKAGE_luci-i18n-passwall-zh-cn=/d' .config
    fi
    if [[ -n ${NSS_TEST_DROP_PACKAGE:-} ]]; then
        sed -i "/^CONFIG_PACKAGE_${NSS_TEST_DROP_PACKAGE}=/d" .config
    fi
    if [[ -n ${NSS_TEST_EXTRA_PACKAGE:-} ]]; then
        sed -i "/^# CONFIG_PACKAGE_${NSS_TEST_EXTRA_PACKAGE} is not set$/d" .config
        printf 'CONFIG_PACKAGE_%s=y\n' "$NSS_TEST_EXTRA_PACKAGE" >> .config
    fi
}
curl() {
    local dest=
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -o) dest=$2; shift 2 ;;
            *) shift ;;
        esac
    done
    printf 'shadowquic fixture\n' > "$dest"
}
sha256sum() {
    if [[ ${1:-} == -c ]]; then
        local hash file
        read -r hash file
        [[ $hash == ebe041c61ce74ac80a09ec3d05aea12a929ab201a78b5a9e7763ec86f4a79f2b ]]
        [[ $(cat "$file") == 'shadowquic fixture' ]]
    else
        command sha256sum "$@"
    fi
}
export -f git make curl sha256sum

mkdir -p "$tmp/small/luci-app-passwall" "$tmp/small/luci-app-easytier/easytier" \
    "$tmp/small/luci-app-bandix/bandix"
for recipe in luci-app-passwall luci-app-easytier luci-app-easytier/easytier \
    luci-app-bandix luci-app-bandix/bandix; do
    printf 'include $(TOPDIR)/rules.mk\n' > "$tmp/small/$recipe/Makefile"
done
printf 'EASYTIER_VERSION:=fixture\n' > "$tmp/small/luci-app-easytier/version.mk"

prepare_source() {
    local src=$1
    mkdir -p "$src/tmp" "$src/scripts" "$src/package/custom/luci-app-passwall"
    cp "$repo/tests/fixtures/ax6-nss-feeds.sh" "$src/scripts/feeds"
    chmod +x "$src/scripts/feeds"
    printf 'src-git packages fixture\n' > "$src/feeds.conf.default"
    printf 'CONFIG_EASYTIER_INCLUDE_WEBCONSOLE=y\n' > "$src/.config"
    for package in luci-app-oaf luci-app-smartdns smartdns sing-box \
        shadowsocks-rust-sslocal tcpdump coremark kmod-usb3 \
        luci-theme-argon luci-theme-bootstrap luci-app-argon-config \
        luci-i18n-argon-config-zh-cn; do
        printf 'Package: %s\n' "$package" >> "$src/tmp/.packageinfo"
        printf 'CONFIG_PACKAGE_%s=y\n' "$package" >> "$src/.config"
    done
    printf 'CONFIG_DEFAULT_kmod-usb3=y\nCONFIG_CCACHE=y\nCONFIG_ATH11K_NSS_WIFI=y\n' >> "$src/.config"
    printf 'CONFIG_PACKAGE_luci-app-passwall_INCLUDE_SingBox=y\n' >> "$src/.config"
    PROFILE=redmi_ax6-stock
    CUSTOM_PACKAGES=
    source "$repo/shell/apk-custom-packages.sh"
    for package in curl luci luci-i18n-base-zh-cn luci-i18n-firewall-zh-cn \
        luci-theme-vantage luci-i18n-vantage-theme-zh-cn \
        luci-i18n-package-manager-zh-cn luci-i18n-ttyd-zh-cn openssh-sftp-server \
        $CUSTOM_PACKAGES; do
        case $package in bandix|luci-app-bandix|luci-i18n-bandix-zh-cn) continue ;; esac
        printf 'Package: %s\n' "${package/easytier-noweb/easytier}" >> "$src/tmp/.packageinfo"
    done
}

prepare_source "$tmp/good/source"
bash "$repo/shell/prepare-ax6-nss-packages.sh" "$tmp/good/source" "$tmp/output"
for package in easytier luci-app-passwall luci-i18n-passwall-zh-cn \
    kmod-tutuicmptunnel luci-app-tutuicmptunnel \
    tutuicmptunnel udp2raw-tunnel luci-app-udp2raw bandix; do
    grep -Fxq "CONFIG_PACKAGE_$package=y" "$tmp/good/source/.config"
    grep -Fxq "$package" "$tmp/output/project-packages.txt"
done
! grep -q easytier-noweb "$tmp/output/project-packages.txt"
! grep -Fxq CONFIG_EASYTIER_INCLUDE_WEBCONSOLE=y "$tmp/good/source/.config"
for package in luci-app-oaf luci-app-smartdns smartdns sing-box \
    shadowsocks-rust-sslocal tcpdump coremark luci-theme-argon \
    luci-theme-bootstrap luci-app-argon-config luci-i18n-argon-config-zh-cn; do
    grep -Fxq "# CONFIG_PACKAGE_$package is not set" "$tmp/good/source/.config"
done
for package in kmod-usb3 kmod-nss-wifi-drv nss-firmware-ipq807x \
    qca-ppe-qos luci-app-qca-ppe-qos luci-app-wol luci-app-upnp \
    luci-theme-vantage luci-i18n-vantage-theme-zh-cn; do
    grep -Fxq "CONFIG_PACKAGE_$package=y" "$tmp/good/source/.config"
done
! grep -q argon "$tmp/output/project-packages.txt"
! grep -q 'CONFIG_PACKAGE_luci-app-vantage-theme' "$tmp/good/source/.config"
grep -Fxq CONFIG_CCACHE=y "$tmp/good/source/.config"
grep -Fxq CONFIG_ATH11K_NSS_WIFI=y "$tmp/good/source/.config"
grep -Fxq '# CONFIG_PACKAGE_luci-app-passwall_INCLUDE_SingBox is not set' "$tmp/good/source/.config"
grep -Fxq CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Xray=y "$tmp/good/source/.config"
test -s "$tmp/good/source/files/usr/bin/shadowquic"
test -f "$tmp/good/nss-project/feed/luci-app-easytier/version.mk"
test -f "$tmp/good/nss-project/feed/luci-app-bandix/bandix/Makefile"
test -d "$tmp/good/nss-project/replaced/package_custom_luci-app-passwall"
grep -Fxq 'install -f -a -p nssproject' "$tmp/feeds.log"

# Expand the real Configure macro with GNU make, including the failing ccache case.
mkdir -p "$tmp/toolchain"
touch "$tmp/toolchain/rules.mk"
for cache in y ''; do
    configured=$(command make -s -n \
        -f "$tmp/good/nss-project/feed/tutuicmptunnel/Makefile" \
        --eval=$'configure:\n\t$(Build/Configure)' configure \
        TOPDIR="$tmp/toolchain" PKG_BUILD_DIR=/build/tutuicmptunnel \
        TARGET_CC="${cache:+ccache }aarch64-openwrt-linux-musl-gcc" \
        TARGET_CC_NOCACHE=aarch64-openwrt-linux-musl-gcc \
        STAGING_DIR_HOST=/staging/host CONFIG_CCACHE="$cache")
    grep -Fq -- '-DCMAKE_C_COMPILER="aarch64-openwrt-linux-musl-gcc"' <<< "$configured"
    launcher=
    [[ -z $cache ]] || launcher=/staging/host/bin/ccache
    grep -Fq -- "-DCMAKE_C_COMPILER_LAUNCHER=\"$launcher\"" <<< "$configured"
done

prepare_source "$tmp/missing/source"
if NSS_TEST_DROP_PACKAGE=kmod-tutuicmptunnel bash "$repo/shell/prepare-ax6-nss-packages.sh" \
    "$tmp/missing/source" "$tmp/missing-output" > "$tmp/failure.log" 2>&1; then
    echo "Missing kmod configuration was accepted" >&2
    exit 1
fi
grep -Fq 'Package not selected by NSS defconfig: kmod-tutuicmptunnel' "$tmp/failure.log"

prepare_source "$tmp/extra/source"
if NSS_TEST_EXTRA_PACKAGE=sing-box bash "$repo/shell/prepare-ax6-nss-packages.sh" \
    "$tmp/extra/source" "$tmp/extra-output" > "$tmp/extra.log" 2>&1; then
    echo "Unexpected proxy core was accepted" >&2
    exit 1
fi
grep -Fq 'Unrequested NSS applications/cores: sing-box' "$tmp/extra.log"
echo "AX6 NSS source package integration tests passed"
