#!/bin/bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
export EASY_TEST_WORK="$work"
helper="$repo/shell/prepare-easytier-apk.sh"

# Mock external download and extraction, exercising selection and failure handling.
curl() {
    local output= url=
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -o) output=$2; shift 2 ;;
            https://*) url=$1; shift ;;
            *) shift ;;
        esac
    done
    [[ "$url" == https://github.com/EasyTier/luci-app-easytier/releases/download/v2.6.4/EasyTier-v2.6.4-aarch64_cortex-a53-SNAPSHOT.zip ]]
    touch "$EASY_TEST_WORK/downloaded"
    [[ "${EASY_TEST_DOWNLOAD_FAIL:-false}" != true ]] || return 1
    printf 'archive fixture\n' > "$output"
}
sha256sum() {
    local line
    IFS= read -r line
    [[ "$line" == 'f2b7c1ffec51ff5a7a06162b6be8ee319b363157eef2be0a9bbca25598c50ef5  '* ]]
    [[ "${EASY_TEST_BAD_CHECKSUM:-false}" != true ]]
}
unzip() {
    [[ "$1" == -q && "$3" == -d ]]
    mkdir -p "$4/nested"
    if [[ "${EASY_TEST_NO_CORE:-false}" != true ]]; then
        printf 'core\n' > "$4/nested/easytier-noweb-2.6.4.apk"
    fi
    printf 'luci\n' > "$4/nested/luci-app-easytier-2.6.4-r1.apk"
    touch "$4/nested/easytier-2.6.4.apk"
    touch "$4/nested/easytier_2.6.4_aarch64_cortex-a53.ipk"
    if [[ "${EASY_TEST_AMBIGUOUS:-false}" == true ]]; then
        touch "$4/nested/easytier-noweb-2.6.3.apk"
    fi
}
export -f curl sha256sum unzip

for profile in redmi_ax6 redmi_ax6-stock; do
    (
        mkdir "$work/$profile"
        cd "$work/$profile"
        CUSTOM_PACKAGES= PROFILE=$profile
        source "$repo/shell/apk-custom-packages.sh"
        [[ " $CUSTOM_PACKAGES " == *' easytier-noweb '* ]]
        [[ " $CUSTOM_PACKAGES " != *' easytier '* ]]
        bash "$helper" "$profile" "$CUSTOM_PACKAGES"
        [[ "$(cat packages/easytier-noweb-2.6.4.apk)" == core ]]
        [[ "$(cat packages/luci-app-easytier-2.6.4-r1.apk)" == luci ]]
        [[ ! -f packages/easytier-2.6.4.apk ]]
        [[ $(find packages -type f | wc -l) == 2 ]]
        rm -f "$work/downloaded"
        bash "$helper" "$profile" 'easytier-noweb luci-app-easytier'
        [[ ! -f "$work/downloaded" ]]
    )
done
(
    # An unrelated small-package selection must not disable missing APK fallback.
    mkdir -p "$work/small-enabled/small-packages" "$work/small-enabled/packages"
    cd "$work/small-enabled"
    printf 'luci-theme-vantage\t1.3.0-r1\tluci-theme-vantage-1.3.0-r1.apk\n' > small-packages/packages.tsv
    printf 'fixture\n' > small-packages/build-info.txt
    touch small-packages/luci-theme-vantage-1.3.0-r1.apk
    INCLUDE_SMALL_PACKAGES=true SMALL_PACKAGES_FORMAT=apk SMALL_PACKAGES_DIR="$PWD/small-packages"
    PACKAGES='base easytier-noweb luci-app-easytier luci-theme-vantage'
    source "$repo/shell/include-small-packages.sh"
    bash "$helper" redmi_ax6 "$PACKAGES"
    [[ -f packages/easytier-noweb-2.6.4.apk && -f packages/luci-app-easytier-2.6.4-r1.apk ]]
    [[ "$PACKAGES" == *'luci-theme-vantage=1.3.0-r1'* ]]
    rm -f "$work/downloaded"
)
(
    # SDK-provided EasyTier APKs must not trigger an unnecessary release download.
    mkdir -p "$work/small-easytier/small-packages"
    cd "$work/small-easytier"
    printf 'easytier-noweb\t2.6.4-r1\teasytier-noweb-2.6.4-r1.apk\nluci-app-easytier\t2.6.4-r1\tluci-app-easytier-2.6.4-r1.apk\n' > small-packages/packages.tsv
    printf 'fixture\n' > small-packages/build-info.txt
    touch small-packages/{easytier-noweb,luci-app-easytier}-2.6.4-r1.apk
    INCLUDE_SMALL_PACKAGES=true SMALL_PACKAGES_FORMAT=apk SMALL_PACKAGES_DIR="$PWD/small-packages"
    PACKAGES='base easytier-noweb luci-app-easytier'
    source "$repo/shell/include-small-packages.sh"
    bash "$helper" redmi_ax6 "$PACKAGES"
    [[ ! -f "$work/downloaded" ]]
    [[ -f packages/easytier-noweb-2.6.4-r1.apk && -f packages/luci-app-easytier-2.6.4-r1.apk ]]
)
(
    mkdir -p "$work/partial/packages"
    cd "$work/partial"
    printf 'existing core\n' > packages/easytier-noweb-2.6.3.apk
    bash "$helper" redmi_ax6 'easytier-noweb luci-app-easytier'
    [[ "$(cat packages/easytier-noweb-2.6.3.apk)" == 'existing core' ]]
    [[ ! -f packages/easytier-noweb-2.6.4.apk ]]
    [[ -f packages/luci-app-easytier-2.6.4-r1.apk ]]
    rm -f "$work/downloaded"
)
(
    mkdir "$work/disabled"
    cd "$work/disabled"
    bash "$helper" redmi_ax6 'base -easytier-noweb -luci-app-easytier'
    bash "$helper" other-profile 'easytier-noweb luci-app-easytier'
    [[ ! -f "$work/downloaded" && ! -d packages ]]
    CUSTOM_PACKAGES= PROFILE=other-profile
    source "$repo/shell/apk-custom-packages.sh"
    [[ " $CUSTOM_PACKAGES " == *' easytier '* ]]
    [[ " $CUSTOM_PACKAGES " != *' easytier-noweb '* ]]
)
for failure in DOWNLOAD_FAIL BAD_CHECKSUM NO_CORE AMBIGUOUS; do
    (
        mkdir "$work/$failure"
        cd "$work/$failure"
        export "EASY_TEST_$failure=true"
        if bash "$helper" redmi_ax6 'easytier-noweb luci-app-easytier'; then
            echo "Unexpected EasyTier success for $failure." >&2
            exit 1
        fi
        [[ ! -d packages ]]
    )
done
if [[ -n "${EASYTIER_TEST_ARCHIVE:-}" ]]; then
    (
        unset -f sha256sum unzip
        curl() {
            local output=
            while [[ $# -gt 0 ]]; do
                case "$1" in
                    -o) output=$2; shift 2 ;;
                    *) shift ;;
                esac
            done
            cp "$EASYTIER_TEST_ARCHIVE" "$output"
        }
        export -f curl
        mkdir "$work/real-archive"
        cd "$work/real-archive"
        bash "$helper" redmi_ax6 'easytier-noweb luci-app-easytier'
        [[ -s packages/easytier-noweb-2.6.4.apk && -s packages/luci-app-easytier-2.6.4-r1.apk ]]
        [[ ! -f packages/easytier-2.6.4.apk ]]
        [[ $(find packages -type f | wc -l) == 2 ]]
        echo "Real official ZIP checksum, extraction and package selection passed."
    )
fi
echo "EasyTier APK tests passed (download and extraction mocked)."
