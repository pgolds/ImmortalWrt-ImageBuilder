#!/bin/bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
export SHADOWQUIC_TEST_WORK="$work"

curl() {
    local output= url=
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -o) output=$2; shift 2 ;;
            --retry|--connect-timeout|--max-time) shift 2 ;;
            https://*) url=$1; shift ;;
            *) shift ;;
        esac
    done
    [[ "$url" == https://github.com/spongebob888/shadowquic/releases/download/v0.4.14/shadowquic-aarch64-linux-musl ]] || return 1
    echo download >> "$SHADOWQUIC_TEST_WORK/downloads"
    [[ "${SHADOWQUIC_TEST_FAIL_DOWNLOAD:-0}" == 0 ]] || return 22
    if [[ -n "${SHADOWQUIC_TEST_BINARY:-}" ]]; then
        cp "$SHADOWQUIC_TEST_BINARY" "$output"
    else
        printf 'binary fixture\n' > "$output"
    fi
}
sha256sum() {
    if [[ -n "${SHADOWQUIC_TEST_BINARY:-}" ]]; then
        command sha256sum "$@"
        return
    fi
    local checksum file
    read -r checksum file
    [[ "$checksum" == ebe041c61ce74ac80a09ec3d05aea12a929ab201a78b5a9e7763ec86f4a79f2b ]]
    [[ "$(cat "$file")" == 'binary fixture' ]]
    [[ "${SHADOWQUIC_TEST_BAD_CHECKSUM:-0}" == 0 ]]
}
install() {
    [[ "$1" == -Dm755 ]] || return 1
    command install "$@"
}
export -f curl sha256sum install

bash "$repo/shell/prepare-shadowquic.sh" other-device "$work/skipped"
[[ ! -e "$work/skipped" && ! -e "$work/downloads" ]]
for profile in redmi_ax6 redmi_ax6-stock; do
    bash "$repo/shell/prepare-shadowquic.sh" "$profile" "$work/$profile"
    binary="$work/$profile/usr/bin/shadowquic"
    [[ -s "$binary" ]]
    case "$(uname -s)" in
        MINGW*|MSYS*) echo "Windows: checked install mode 755; Unix execute-bit check unavailable." ;;
        *) [[ -x "$binary" ]] ;;
    esac
    if [[ -n "${SHADOWQUIC_TEST_BINARY:-}" ]]; then
        cmp "$SHADOWQUIC_TEST_BINARY" "$binary"
    else
        [[ "$(cat "$binary")" == 'binary fixture' ]]
    fi
done
if SHADOWQUIC_TEST_FAIL_DOWNLOAD=1 bash "$repo/shell/prepare-shadowquic.sh" redmi_ax6 "$work/failed-download"; then
    echo "Failed download was accepted." >&2; exit 1
fi
[[ ! -e "$work/failed-download/usr/bin/shadowquic" ]]
if SHADOWQUIC_TEST_BINARY= SHADOWQUIC_TEST_BAD_CHECKSUM=1 bash "$repo/shell/prepare-shadowquic.sh" redmi_ax6 "$work/bad-checksum"; then
    echo "Invalid checksum was accepted." >&2; exit 1
fi
[[ ! -e "$work/bad-checksum/usr/bin/shadowquic" ]]
for version in 24 25; do
    grep -Fq 'bash shell/prepare-shadowquic.sh "$PROFILE" /home/build/immortalwrt/files || exit 1' "$repo/mediatek-filogic/build$version.sh"
done
echo "ShadowQUIC integration tests passed."
