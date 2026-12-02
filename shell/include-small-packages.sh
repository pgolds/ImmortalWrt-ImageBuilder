#!/bin/bash
# Source after all downloads/preparation and immediately before make image.
if [[ "${INCLUDE_SMALL_PACKAGES:-false}" != true ]]; then
    return 0
fi
_small_dir=${SMALL_PACKAGES_DIR:-/home/build/immortalwrt/small-packages}
[[ -s "$_small_dir/packages.tsv" ]] || { echo "Missing small-package build manifest." >&2; return 1; }
mkdir -p packages || return 1
_small_pins=()
while IFS=$'\t' read -r _small_name _small_version _small_file; do
    [[ "$_small_name" =~ ^[a-z0-9][a-z0-9+.-]*$ && "$_small_version" =~ ^[a-zA-Z0-9.+_~:-]+$ ]] || return 1
    [[ "$_small_file" != */* && -f "$_small_dir/$_small_file" ]] || { echo "Missing small-package artifact: $_small_file" >&2; return 1; }
    case "${SMALL_PACKAGES_FORMAT:-ipk}" in
        ipk)
            [[ "$_small_file" == "${_small_name}_${_small_version}_"*.ipk ]] || return 1
            rm -f packages/"$_small_name"_*.ipk || return 1
            # opkg prioritizes files explicitly supplied by hand, not name=version.
            _small_pins+=("packages/$_small_file") ;;
        apk)
            [[ "$_small_file" == "$_small_name-$_small_version.apk" ]] || return 1
            rm -f packages/"$_small_name"-[0-9]*.apk || return 1
            _small_pins+=("$_small_name=$_small_version") ;;
        *) return 1 ;;
    esac
    cp "$_small_dir/$_small_file" packages/ || return 1
    _small_remaining=()
    for _small_token in $PACKAGES; do
        case "$_small_token" in
            "$_small_name"|"$_small_name="*) ;;
            "-$_small_name") echo "Selected small-package conflicts with exclusion: $_small_name" >&2; return 1 ;;
            *) _small_remaining+=("$_small_token") ;;
        esac
    done
    PACKAGES="${_small_remaining[*]}"
done < "$_small_dir/packages.tsv"
PACKAGES="$PACKAGES ${_small_pins[*]}"
cat "$_small_dir/build-info.txt" || return 1
unset _small_dir _small_pins _small_name _small_version _small_file _small_remaining _small_token
