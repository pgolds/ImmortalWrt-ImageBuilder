#!/bin/bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
version=${1:?Usage: build-small-packages.sh version target profile output}
target=${2:?Missing target}
profile=${3:?Missing profile}
output=$(realpath -m "${4:?Missing output directory}")
case "$version:$target:$profile" in
    24.10.*:armsr/armv8:generic|24.10.*:bcm27xx/bcm2711:rpi-4|24.10.*:qualcommax/ipq807x:redmi_ax6|24.10.*:qualcommax/ipq807x:redmi_ax6-stock) format=ipk ;;
    25.12.*:qualcommax/ipq807x:redmi_ax6|25.12.*:qualcommax/ipq807x:redmi_ax6-stock) format=apk ;;
    *) echo "Unsupported small-package SDK target: $version/$target/$profile" >&2; exit 1 ;;
esac
[[ "$version" =~ ^(24\.10|25\.12)\.[0-9]+$ ]] || exit 1
mkdir -p "$output"
[[ ! -e "$output/packages.tsv" ]] || { echo "Use a fresh output directory." >&2; exit 1; }
work=$(mktemp -d "${RUNNER_TEMP:-/tmp}/small-package-sdk.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
stage_started=$SECONDS
stage() {
    printf '[small-package] %s (+%ss)\n' "$1" "$((SECONDS - stage_started))"
    stage_started=$SECONDS
}
bash "$repo/shell/select-small-packages.sh" "$version" "$profile" > "$work/selection.tsv"
[[ -s "$work/selection.tsv" ]] || { echo "No small-package recipes selected." >&2; exit 1; }
echo "[small-package] Selected recipe/package pairs:"
cat "$work/selection.tsv"
stage "Selection ready; downloading matching SDK"

base="https://downloads.immortalwrt.org/releases/$version/targets/$target"
curl -fLsS --retry 3 "$base/sha256sums" -o "$work/sha256sums"
mapfile -t sdks < <(awk '$2 ~ /^\*?immortalwrt-sdk-.*Linux-x86_64\.tar\.(xz|zst)$/ { sub(/^\*/, "", $2); print $2 }' "$work/sha256sums")
[[ ${#sdks[@]} == 1 ]] || { echo "Expected exactly one matching SDK." >&2; exit 1; }
archive=${sdks[0]}
curl -fLsS --retry 3 "$base/$archive" -o "$work/$archive"
(cd "$work"; awk -v name="$archive" '$2 == name || $2 == "*" name' sha256sums | sha256sum -c -)
mkdir "$work/sdk" "$work/feed"
tar -xf "$work/$archive" -C "$work/sdk" --strip-components=1
stage "SDK ready; fetching selected recipes"
git clone --depth=1 https://github.com/kenzok8/small-package.git "$work/source"
commit=$(git -C "$work/source" rev-parse HEAD)
echo "Building small-package commit $commit for $version/$target"

# Only expose selected application recipes, never the feed's system/kernel recipes.
mapfile -t recipes < <(cut -f1 "$work/selection.tsv" | sort -u)
for recipe in "${recipes[@]}"; do
    [[ -f "$work/source/$recipe/Makefile" ]] || { echo "Missing upstream recipe: $recipe" >&2; exit 1; }
    (cd "$work/source"; cp -a --parents "$recipe" "$work/feed/")
    parent=$(dirname "$recipe")
    if [[ -f "$work/source/$parent/version.mk" ]]; then
        cp "$work/source/$parent/version.mk" "$work/feed/$parent/"
    fi
done
stage "Recipes ready; preparing feeds"
cd "$work/sdk"
cp feeds.conf.default feeds.conf
printf '\nsrc-link small %s\n' "$work/feed" >> feeds.conf
./scripts/feeds update -a
go_commit=unused
if grep -rq 'golang/host' "$work/feed"; then
    # New application sources need a newer host Go than the 24.10 SDK ships.
    mv feeds/packages/lang/golang "$work/sdk-golang"
    git clone --depth=1 --branch 26.x https://github.com/sbwml/packages_lang_golang.git feeds/packages/lang/golang
    go_commit=$(git -C feeds/packages/lang/golang rev-parse HEAD)
    ./scripts/feeds update -i packages
fi
recipe_names=()
for recipe in "${recipes[@]}"; do
    recipe_names+=("${recipe##*/}")
done
./scripts/feeds uninstall "${recipe_names[@]}"
# Install our curated feed first so dependencies cannot reserve older recipes.
./scripts/feeds install -f -a -p small
./scripts/feeds install -a
printf '\nCONFIG_ALL=n\nCONFIG_ALL_NONSHARED=n\nCONFIG_ALL_KMODS=n\nCONFIG_LUCI_LANG_zh_Hans=y\n' >> .config
while IFS=$'\t' read -r recipe package; do
    printf 'CONFIG_PACKAGE_%s=m\n' "$package" >> .config
done < "$work/selection.tsv"
stage "Feeds ready; resolving SDK configuration"
make defconfig
if [[ "$format" == apk ]] && ! grep -qx 'CONFIG_USE_APK=y' .config; then
    echo "The 25.12 SDK must produce APK packages." >&2
    exit 1
fi
while IFS=$'\t' read -r recipe package; do
    grep -Eq "^CONFIG_PACKAGE_$package=[my]$" .config || { echo "$package was not selected by SDK defconfig." >&2; exit 1; }
done < "$work/selection.tsv"
python3 "$repo/shell/plan-small-package-build.py" "$work/sdk" "$work/feed" "$work/selection.tsv" > "$work/build-plan.tsv"
stage "Configuration ready; starting selected builds"
while IFS=$'\t' read -r recipe mode dependency_override; do
    echo "[small-package] Building $recipe ($mode)"
    make_args=()
    if [[ "$mode" == packaging-only ]]; then
        # Override this target's scheduling edges only. The SDK's common hooks,
        # host build dependencies and package dependency checks remain enabled.
        make_args+=("$dependency_override")
    fi
    make -j"$(nproc)" "${make_args[@]}" "package/feeds/small/${recipe##*/}/compile" V=s
    stage "Finished $recipe"
done < "$work/build-plan.tsv"

mkdir "$work/artifacts"
while IFS=$'\t' read -r recipe package; do
    if [[ "$format" == ipk ]]; then
        pattern="${package}_*.ipk"
    else
        pattern="${package}-[0-9]*.apk"
    fi
    mapfile -t candidates < <(find bin -type f -name "$pattern")
    [[ ${#candidates[@]} == 1 ]] || { echo "Missing or ambiguous $package $format." >&2; exit 1; }
    file=${candidates[0]##*/}
    if [[ "$format" == ipk ]]; then
        package_version=${file#${package}_}
        package_version=${package_version%_*}
    else
        package_version=${file#${package}-}
        package_version=${package_version%.apk}
    fi
    cp "${candidates[0]}" "$work/artifacts/"
    printf '%s\t%s\t%s\n' "$package" "$package_version" "$file" >> "$work/artifacts/packages.tsv"
done < "$work/selection.tsv"
printf 'source=https://github.com/kenzok8/small-package\ncommit=%s\ngo_source=sbwml/packages_lang_golang@26.x\ngo_commit=%s\nsdk=%s/%s\nprofile=%s\nformat=%s\n' \
    "$commit" "$go_commit" "$version" "$target" "$profile" "$format" > "$work/artifacts/build-info.txt"
cp "$work/artifacts/"* "$output/"
cat "$output/build-info.txt" "$output/packages.tsv"
stage "Package export complete"
