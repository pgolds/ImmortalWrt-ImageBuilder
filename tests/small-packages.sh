#!/bin/bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
# Selection tests must not depend on the user's editable recipe list.
mkdir -p "$work/repo/shell"
cp "$repo/shell/"{build-small-packages.sh,select-small-packages.sh,include-small-packages.sh,plan-small-package-build.py,custom-packages.sh,apk-custom-packages.sh} "$work/repo/shell/"
repo="$work/repo"
printf "CUSTOM_PACKAGES='luci-app-passwall luci-app-lucky xray-core luci-app-ddns-go easytier'\n" > "$repo/shell/custom-packages.sh"
printf "CUSTOM_PACKAGES='luci-app-passwall luci-app-lucky xray-core luci-app-ddns-go easytier-noweb'\n" > "$repo/shell/apk-custom-packages.sh"
cat > "$repo/shell/small-package-recipes.txt" <<'EOF'
luci-app-passwall luci-app-passwall luci-i18n-passwall-zh-cn
lucky lucky
luci-app-lucky luci-app-lucky luci-i18n-lucky-zh-cn
luci-app-easytier/easytier easytier
luci-app-easytier/easytier-noweb easytier-noweb
xray-core xray-core
ddns-go ddns-go
EOF
# Git Bash's python3 may be a Windows Store alias rather than Python.
if [[ "${OSTYPE:-}" == msys* ]]; then
    python3() {
        local args=() arg
        for arg in "$@"; do
            [[ "$arg" != /* ]] || arg=$(cygpath -m "$arg")
            args+=("$arg")
        done
        python "${args[@]}" | tr -d '\r'
    }
    export -f python3
fi
export SMALL_TEST_REPO="$repo" SMALL_TEST_FIXTURE="$work/fixture" RUNNER_TEMP="$work"
mkdir -p "$SMALL_TEST_FIXTURE/sdk/scripts" "$SMALL_TEST_FIXTURE/sdk/tmp" "$SMALL_TEST_FIXTURE/sdk/feeds/packages/lang/golang"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "$SMALL_TEST_FIXTURE/feeds.log"\n' > "$SMALL_TEST_FIXTURE/sdk/scripts/feeds"
chmod +x "$SMALL_TEST_FIXTURE/sdk/scripts/feeds"
touch "$SMALL_TEST_FIXTURE/sdk/feeds.conf.default"
cat > "$SMALL_TEST_FIXTURE/sdk/scripts/package-metadata.pl" <<'EOF'
open my $info, '<', $ARGV[1] or die $!;
local $/;
my $text = <$info>;
die "runtime dependencies leaked into scheduling input"
    if $text =~ m{luci-app-passwall/Makefile\nDepends:};
print '$(curdir)/feeds/small/luci-app-passwall/compile += $(curdir)/feeds/luci/luci-base/host/compile', "\n";
EOF
for name in luci-app-passwall lucky luci-app-lucky easytier easytier-noweb; do
    printf 'Source-Makefile: package/feeds/small/%s/Makefile\nDepends: +curl +kmod-tun\n' "$name" >> "$SMALL_TEST_FIXTURE/sdk/tmp/.packageinfo"
done

for spec in '24.10.6 generic' '24.10.6 rpi-4' '24.10.6 redmi_ax6' '25.12.2 redmi_ax6'; do
    read -r version profile <<< "$spec"
    selection=$(bash "$repo/shell/select-small-packages.sh" "$version" "$profile")
    grep -q $'ddns-go\tddns-go' <<< "$selection"
    grep -q $'luci-app-passwall\tluci-app-passwall' <<< "$selection"
    if [[ "$version" == 25.* ]]; then
        grep -q $'luci-app-easytier/easytier-noweb\teasytier-noweb' <<< "$selection"
        ! grep -q $'\teasytier$' <<< "$selection"
    else
        grep -q $'luci-app-easytier/easytier\teasytier' <<< "$selection"
    fi
    ! grep -Eq 'bandix|aurora|kmod-|udp2raw|tutuicmptunnel' <<< "$selection"
done
if bash "$repo/shell/select-small-packages.sh" 25.12.2 generic; then
    echo "Unsupported N1 25.12 accepted." >&2; exit 1
fi

curl() {
    local url= output=
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -o) output=$2; shift 2 ;;
            https://*) url=$1; shift ;;
            *) shift ;;
        esac
    done
    cp "$SMALL_TEST_FIXTURE/${url##*/}" "$output"
    if [[ "${SMALL_TEST_BAD_CHECKSUM:-false}" == true && "$url" == */sha256sums ]]; then
        printf '%064d  %s\n' 0 "$SMALL_TEST_ARCHIVE" > "$output"
    fi
}
git() {
    case "$1" in
        clone)
            local dest=${!#}
            mkdir -p "$dest"
            if [[ "$*" == *packages_lang_golang.git* ]]; then
                [[ "$*" == *'--branch 26.x'* ]]
                return
            fi
            [[ "$*" == *https://github.com/kenzok8/small-package.git* ]] || return 1
            local path packages
            while read -r path packages; do
                [[ -n "$path" && "$path" != \#* ]] || continue
                [[ "$path" != "${SMALL_TEST_MISSING_RECIPE:-}" ]] || continue
                mkdir -p "$dest/$path"
                printf 'PKG_BUILD_DEPENDS:=golang/host\n' > "$dest/$path/Makefile"
                case "$path" in
                    luci-app-passwall|luci-app-lucky)
                        printf 'include ../../luci.mk\n' >> "$dest/$path/Makefile" ;;
                    lucky|luci-app-easytier/*)
                        printf 'define Build/Compile\nendef\n' >> "$dest/$path/Makefile" ;;
                esac
                printf 'EASYTIER_VERSION=1.2.3\n' > "$dest/$(dirname "$path")/version.mk"
            done < "$SMALL_TEST_REPO/shell/small-package-recipes.txt"
            mkdir "$dest/base-files"
            touch "$dest/base-files/Makefile" ;;
        -C)
            [[ "$3 $4" == 'rev-parse HEAD' ]]
            printf '%040d\n' 1 ;;
        *) return 1 ;;
    esac
}
make() {
    case "$*" in
        defconfig)
            [[ "${SMALL_TEST_NO_APK:-false}" == true || "$SMALL_TEST_FORMAT" != apk ]] || printf 'CONFIG_USE_APK=y\n' >> .config
            [[ "${SMALL_TEST_DESELECT:-false}" != true ]] || sed -i '/^CONFIG_PACKAGE_xray-core=/d' .config ;;
        *'/compile'*)
            [[ "${SMALL_TEST_COMPILE_FAIL:-false}" != true ]] || return 2
            case "$*" in
                *'package/feeds/small/luci-app-passwall/compile V=s')
                    [[ "$*" == *'package/feeds/small/luci-app-passwall/compile=package/feeds/luci/luci-base/host/compile'* ]] ;;
                *'package/feeds/small/easytier/compile V=s')
                    [[ "$*" == *'package/feeds/small/easytier/compile= '* ]] ;;
                *'package/feeds/small/easytier-noweb/compile V=s')
                    [[ "$*" == *'package/feeds/small/easytier-noweb/compile= '* ]] ;;
            esac
            local feed path package
            feed=$(awk '$1 == "src-link" && $2 == "small" { print $3 }' feeds.conf)
            [[ -f "$feed/luci-app-easytier/version.mk" && ! -e "$feed/base-files" ]]
            mkdir -p bin/packages
            while IFS=$'\t' read -r path package; do
                [[ "$package" != "${SMALL_TEST_MISSING_PACKAGE:-}" ]] || continue
                if [[ "$SMALL_TEST_FORMAT" == ipk ]]; then
                    touch "bin/packages/${package}_1.2.3-1_test.ipk"
                else
                    touch "bin/packages/${package}-1.2.3-r1.apk"
                fi
            done < <(bash "$SMALL_TEST_REPO/shell/select-small-packages.sh" "$SMALL_TEST_RELEASE" "$SMALL_TEST_PROFILE")
            # Never export arbitrary SDK dependencies or kernel packages.
            touch bin/packages/libc_1_test.ipk bin/packages/kmod-tun-1.apk ;;
        *) echo "Unexpected make: $*" >&2; return 1 ;;
    esac
}
export -f curl git make

for spec in '24.10.6 armsr/armv8 generic' '24.10.6 bcm27xx/bcm2711 rpi-4' \
    '24.10.6 qualcommax/ipq807x redmi_ax6' '25.12.2 qualcommax/ipq807x redmi_ax6'; do
    read -r SMALL_TEST_RELEASE target SMALL_TEST_PROFILE <<< "$spec"
    export SMALL_TEST_RELEASE SMALL_TEST_PROFILE
    export SMALL_TEST_FORMAT=ipk
    [[ "$SMALL_TEST_RELEASE" != 25.* ]] || SMALL_TEST_FORMAT=apk
    export SMALL_TEST_ARCHIVE="immortalwrt-sdk-$SMALL_TEST_RELEASE-fixture.Linux-x86_64.tar.xz"
    tar -cJf "$SMALL_TEST_FIXTURE/$SMALL_TEST_ARCHIVE" -C "$SMALL_TEST_FIXTURE" sdk
    (cd "$SMALL_TEST_FIXTURE"; command sha256sum "$SMALL_TEST_ARCHIVE" > sha256sums)
    output="$work/output-$SMALL_TEST_RELEASE-$SMALL_TEST_PROFILE"
    bash "$repo/shell/build-small-packages.sh" "$SMALL_TEST_RELEASE" "$target" "$SMALL_TEST_PROFILE" "$output"
    grep -Fx "sdk=$SMALL_TEST_RELEASE/$target" "$output/build-info.txt"
    [[ ! -e "$output/libc_1_test.ipk" && ! -e "$output/kmod-tun-1.apk" ]]
    (
        mkdir "$work/include-$SMALL_TEST_RELEASE-$SMALL_TEST_PROFILE"
        cd "$work/include-$SMALL_TEST_RELEASE-$SMALL_TEST_PROFILE"
        mkdir packages
        touch packages/xray-core_0_test.ipk packages/xray-core-0.apk packages/xray-core-helper-0.apk
        INCLUDE_SMALL_PACKAGES=true SMALL_PACKAGES_DIR="$output" SMALL_PACKAGES_FORMAT=$SMALL_TEST_FORMAT
        PACKAGES='base xray-core luci-i18n-passwall-zh-cn'
        source "$repo/shell/include-small-packages.sh"
        [[ "$PACKAGES" != *' xray-core '* ]]
        [[ -e packages/xray-core-helper-0.apk ]]
        if [[ "$SMALL_TEST_FORMAT" == ipk ]]; then
            [[ "$PACKAGES" == *'packages/xray-core_1.2.3-1_test.ipk'* && "$PACKAGES" != *'xray-core='* ]]
            [[ ! -e packages/xray-core_0_test.ipk ]]
        else
            [[ "$PACKAGES" == *'xray-core=1.2.3-r1'* ]]
            [[ ! -e packages/xray-core-0.apk ]]
        fi
    )
done
for failure in 'SMALL_TEST_BAD_CHECKSUM=true' 'SMALL_TEST_MISSING_RECIPE=xray-core' \
    'SMALL_TEST_NO_APK=true' 'SMALL_TEST_DESELECT=true' 'SMALL_TEST_COMPILE_FAIL=true' \
    'SMALL_TEST_MISSING_PACKAGE=xray-core'; do
    output="$work/fail-${failure%%=*}"
    if env "$failure" bash "$repo/shell/build-small-packages.sh" 25.12.2 qualcommax/ipq807x redmi_ax6 "$output"; then
        echo "Failure accepted: $failure" >&2; exit 1
    fi
    [[ ! -e "$output/packages.tsv" ]]
done
(
    INCLUDE_SMALL_PACKAGES=false PACKAGES=base
    source "$repo/shell/include-small-packages.sh"
    [[ "$PACKAGES" == base ]]
)
if (INCLUDE_SMALL_PACKAGES=true SMALL_PACKAGES_DIR="$work/missing"; source "$repo/shell/include-small-packages.sh"); then
    echo "Missing manifest accepted." >&2; exit 1
fi
if (cd "$work"; INCLUDE_SMALL_PACKAGES=true SMALL_PACKAGES_DIR="$work/output-25.12.2-redmi_ax6" SMALL_PACKAGES_FORMAT=ipk PACKAGES=base; source "$repo/shell/include-small-packages.sh"); then
    echo "Wrong package format accepted." >&2; exit 1
fi
grep -Fx 'install -f -a -p small' "$SMALL_TEST_FIXTURE/feeds.log"
grep -Fx 'update -i packages' "$SMALL_TEST_FIXTURE/feeds.log"
[[ -z "$(find "$work" -maxdepth 1 -type d -name 'small-package-sdk.*' -print -quit)" ]]
echo "small-package selection, SDK and pinned injection tests passed (compilation mocked)."
