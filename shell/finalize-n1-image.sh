#!/bin/bash
set -euo pipefail

output=${1:?Missing packaged output directory}
version=${PREBUILT_LUCI_VERSION:-${2:?Missing LuCI version}}
[[ -d "$output" ]] || { echo "::error::N1 output directory does not exist: $output" >&2; exit 1; }
echo "N1 packaging output:"
ls -lah "$output"
df -h "$output"

shopt -s nullglob
images=("$output"/*.img.gz)
if [[ ${#images[@]} -ne 1 ]]; then
    echo "::error::Expected exactly one N1 .img.gz image, found ${#images[@]}. PACKAGED_STATUS=success alone does not confirm an image was built. Check the preceding packaging log for errors or insufficient disk space." >&2
    exit 1
fi
image=${images[0]}
gzip -t "$image"
filename=$(basename "$image")
if [[ ! "$filename" =~ k([0-9]+\.[0-9]+\.[0-9]+) ]]; then
    echo "::error::Cannot identify the kernel version in $filename" >&2
    exit 1
fi
filename="immortalwrt-$version-phicomm-n1-btrfs-k${BASH_REMATCH[1]}.img.gz"
destination="$output/$filename"
if [[ "$image" != "$destination" ]]; then
    [[ ! -e "$destination" ]] || { echo "::error::Destination already exists: $destination" >&2; exit 1; }
    mv -- "$image" "$destination"
fi
echo "Image file is: $destination"
echo "FILENAME=$filename" >> "${GITHUB_ENV:?Missing GITHUB_ENV}"
echo "image=$destination" >> "${GITHUB_OUTPUT:?Missing GITHUB_OUTPUT}"
