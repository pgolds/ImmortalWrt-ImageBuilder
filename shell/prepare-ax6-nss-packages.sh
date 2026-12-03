#!/usr/bin/env bash
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
source_tree=$(realpath "${1:?Missing NSS source tree}")
output=$(realpath -m "${2:?Missing output directory}")
work=$(realpath -m "$source_tree/../nss-project")
feed="$work/feed"
[[ ! -e $work ]] || { echo "Use a fresh NSS project staging directory." >&2; exit 1; }
mkdir -p "$feed" "$output" "$work/replaced"

PROFILE=redmi_ax6-stock
CUSTOM_PACKAGES=
source "$repo/shell/apk-custom-packages.sh"
declare -A selected=()
for package in curl luci luci-i18n-base-zh-cn luci-i18n-firewall-zh-cn \
    luci-theme-argon luci-app-argon-config luci-i18n-argon-config-zh-cn \
    luci-i18n-package-manager-zh-cn luci-i18n-ttyd-zh-cn openssh-sftp-server \
    $CUSTOM_PACKAGES tutuicmptunnel kmod-tutuicmptunnel luci-app-tutuicmptunnel \
    udp2raw-tunnel luci-app-udp2raw; do
    # The source recipe exposes the no-web core under the name easytier.
    [[ $package != easytier-noweb ]] || package=easytier
    if [[ $package == -* ]]; then
        unset "selected[${package#-}]"
    else
        selected[$package]=1
    fi
done
git clone --depth 1 https://github.com/kenzok8/small-package.git "$work/small"
printf 'small-package %s\n' "$(git -C "$work/small" rev-parse HEAD)" > "$output/project-sources.txt"
declare -A imported=()
import_recipe() {
    local recipe=$1 parent
    [[ -z ${imported[$recipe]:-} ]] || return 0
    [[ -f "$work/small/$recipe/Makefile" ]] || {
        echo "Missing small-package recipe: $recipe" >&2; exit 1;
    }
    (cd "$work/small"; cp -a --parents "$recipe" "$feed/")
    parent=$(dirname "$recipe")
    if [[ -f "$work/small/$parent/version.mk" ]]; then
        cp "$work/small/$parent/version.mk" "$feed/$parent/"
    fi
    imported[$recipe]=1
}

# Keep the existing curated overrides, but compile them with the NSS toolchain.
while read -r recipe packages || [[ -n $recipe ]]; do
    [[ -n $recipe && $recipe != \#* ]] || continue
    for package in $packages; do
        if [[ -n ${selected[$package]:-} ]]; then
            import_recipe "$recipe"
            # LuCI translations depend on the app without selecting it.
            for companion in $packages; do
                selected[$companion]=1
            done
            break
        fi
    done
done < "$repo/shell/small-package-recipes.txt"
printf '%s\n' "${!selected[@]}" | sort > "$output/project-packages.txt"

# Upstream's feeds need not contain every app selected by the 25.12 workflow.
while read -r package; do
    case "$package" in
        tutuicmptunnel|kmod-tutuicmptunnel|luci-app-tutuicmptunnel|udp2raw-tunnel|luci-app-udp2raw) continue ;;
    esac
    if grep -Fxq "Package: $package" "$source_tree/tmp/.packageinfo"; then
        continue
    fi
    recipe=$package
    if [[ $package == luci-i18n-*-zh-cn ]]; then
        recipe="luci-app-${package#luci-i18n-}"
        recipe=${recipe%-zh-cn}
    fi
    if [[ -f "$work/small/$recipe/Makefile" ]]; then
        import_recipe "$recipe"
        continue
    fi
    mapfile -t matches < <(find "$work/small" -maxdepth 3 -type d -name "$recipe")
    [[ ${#matches[@]} == 1 ]] || {
        echo "Missing or ambiguous source recipe for $package" >&2; exit 1;
    }
    import_recipe "${matches[0]#"$work/small/"}"
done < "$output/project-packages.txt"

git clone --depth 1 https://github.com/hrimfaxi/openwrt-tutuicmptunnel-kmod.git "$feed/tutuicmptunnel"
tutu_ref=$(git ls-remote https://github.com/hrimfaxi/tutuicmptunnel-kmod.git HEAD | awk '{print $1}')
[[ $tutu_ref =~ ^[0-9a-f]{40}$ ]]
sed -i "s/^PKG_SOURCE_VERSION:=HEAD$/PKG_SOURCE_VERSION:=$tutu_ref/" "$feed/tutuicmptunnel/Makefile"
grep -Fxq "PKG_SOURCE_VERSION:=$tutu_ref" "$feed/tutuicmptunnel/Makefile"
# CMake requires a compiler executable, not TARGET_CC's "ccache gcc" command.
grep -Fq -- '-DCMAKE_C_COMPILER="$(TARGET_CC)"' "$feed/tutuicmptunnel/Makefile" || {
    echo "Unsupported tutuicmptunnel CMake compiler configuration." >&2; exit 1;
}
sed -i 's|-DCMAKE_C_COMPILER="$(TARGET_CC)"|-DCMAKE_C_COMPILER="$(TARGET_CC_NOCACHE)" -DCMAKE_C_COMPILER_LAUNCHER="$(if $(CONFIG_CCACHE),$(STAGING_DIR_HOST)/bin/ccache)"|' \
    "$feed/tutuicmptunnel/Makefile"
cp -a "$repo/package/luci-app-tutuicmptunnel" "$feed/"
printf 'tutuicmptunnel-recipe %s\ntutuicmptunnel-kmod %s\n' \
    "$(git -C "$feed/tutuicmptunnel" rev-parse HEAD)" "$tutu_ref" >> "$output/project-sources.txt"

for entry in \
    openwrt-udp2raw:pgolds:0b4bd362a12b44c6143e40c3fa19b148a3c9dc00 \
    luci-app-udp2raw:sensec:0fc4992fbe933319b67365d4fc1b7f8d7ac028c5; do
    IFS=: read -r name owner ref <<< "$entry"
    git init "$feed/$name"
    git -C "$feed/$name" remote add origin "https://github.com/$owner/$name.git"
    git -C "$feed/$name" fetch --depth 1 origin "$ref"
    git -C "$feed/$name" checkout --detach FETCH_HEAD
    printf '%s %s\n' "$name" "$ref" >> "$output/project-sources.txt"
done
sed -i 's/^[[:space:]]*#[[:space:]]*DEPENDS:=+udp2raw-tunnel$/\tDEPENDS:=+udp2raw-tunnel +luci-compat +iptables-nft/' \
    "$feed/luci-app-udp2raw/Makefile"
grep -Fq 'DEPENDS:=+udp2raw-tunnel +luci-compat +iptables-nft' "$feed/luci-app-udp2raw/Makefile"

cd "$source_tree"
[[ -f feeds.conf ]] || cp feeds.conf.default feeds.conf
printf '\nsrc-link nssproject %s\n' "$feed" >> feeds.conf
./scripts/feeds update nssproject
# Replace only matching recipe directories, including upstream's direct custom packages.
while IFS= read -r -d '' makefile; do
    grep -Eq 'include .*rules.mk' "$makefile" || continue
    name=$(basename "$(dirname "$makefile")")
    ./scripts/feeds uninstall "$name"
    while IFS= read -r -d '' old; do
        mv "$old" "$work/replaced/$(printf '%s' "$old" | tr / _)"
    done < <(find package -name "$name" \( -type d -o -type l \) -print0)
done < <(find "$feed" -name .git -prune -o -name Makefile -type f -print0)
./scripts/feeds install -f -a -p nssproject
./scripts/feeds install -a
while read -r package; do
    sed -i "/^CONFIG_PACKAGE_${package}=/d; /^# CONFIG_PACKAGE_${package} is not set$/d" .config
    printf 'CONFIG_PACKAGE_%s=y\n' "$package" >> .config
done < "$output/project-packages.txt"
sed -i '/^CONFIG_EASYTIER_INCLUDE_WEBCONSOLE=/d; /^# CONFIG_EASYTIER_INCLUDE_WEBCONSOLE is not set$/d' .config
printf '# CONFIG_EASYTIER_INCLUDE_WEBCONSOLE is not set\nCONFIG_LUCI_LANG_zh_Hans=y\n' >> .config
make defconfig
while read -r package; do
    grep -Fxq "CONFIG_PACKAGE_$package=y" .config || {
        echo "Package not selected by NSS defconfig: $package" >&2; exit 1;
    }
done < "$output/project-packages.txt"
! grep -Fxq CONFIG_EASYTIER_INCLUDE_WEBCONSOLE=y .config
bash "$repo/shell/prepare-shadowquic.sh" "$PROFILE" "$source_tree/files"
printf 'shadowquic v0.4.14 sha256=%s\n' \
    "$(sha256sum files/usr/bin/shadowquic | awk '{print $1}')" >> "$output/project-sources.txt"
