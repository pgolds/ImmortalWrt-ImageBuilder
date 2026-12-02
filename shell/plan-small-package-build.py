#!/usr/bin/env python3
"""Keep build dependencies, but leave runtime packages to ImageBuilder."""

import re
import subprocess
import sys
import tempfile
from pathlib import Path


def is_packaging_only(recipe, directory):
    makefile = (directory / "Makefile").read_text(encoding="utf-8")
    # Restrict this shortcut to reviewed recipes; new/native recipes build normally.
    luci = {
        "luci-app-passwall",
        "luci-app-lucky",
        "luci-theme-vantage",
        "luci-app-adguardhome",
    }
    binaries = {
        "lucky",
        "luci-app-easytier/easytier",
        "luci-app-easytier/easytier-noweb",
    }
    if recipe in luci:
        return (
            "luci.mk" in makefile
            and not (directory / "src").exists()
            and not re.search(r"^define Build/(Compile|Configure)", makefile, re.M)
        )
    return recipe in binaries and bool(
        re.search(r"^define Build/Compile[ \t]*\r?\n\s*endef", makefile, re.M)
    )


def main():
    sdk, feed, selection = map(Path, sys.argv[1:])
    recipes = sorted(
        {line.split("\t")[0] for line in selection.read_text().splitlines() if line}
    )
    fast = {
        f"package/feeds/small/{Path(recipe).name}/Makefile": recipe
        for recipe in recipes
        if is_packaging_only(recipe, feed / recipe)
    }
    metadata = (sdk / "tmp/.packageinfo").read_text(encoding="utf-8")
    filtered = []
    source = None
    seen = set()
    for line in metadata.splitlines(keepends=True):
        if line.startswith("Source-Makefile:"):
            source = line.partition(":")[2].strip()
            seen.add(source)
        # Only the temporary scheduling input changes. Package manifests keep
        # their real Depends fields and ImageBuilder still checks them.
        if source in fast and line.startswith("Depends:"):
            continue
        filtered.append(line)
    missing = fast.keys() - seen
    if missing:
        raise ValueError(f"Selected recipes absent from SDK metadata: {sorted(missing)}")
    with tempfile.TemporaryDirectory(prefix="small-package-plan-") as work:
        path = Path(work) / "packageinfo"
        path.write_text("".join(filtered), encoding="utf-8")
        graph = subprocess.check_output(
            ["perl", (sdk / "scripts/package-metadata.pl").as_posix(), "mk", path.as_posix()],
            cwd=sdk,
            text=True,
        )
    dependencies = {}
    for line in graph.splitlines():
        match = re.fullmatch(r"\$\(curdir\)/(\S+)/compile \+= (.*)", line)
        if match:
            dependencies.setdefault(match[1], []).append(
                match[2].replace("$(curdir)", "package")
            )
    for recipe in recipes:
        source = f"package/feeds/small/{Path(recipe).name}/Makefile"
        target = f"package/feeds/small/{Path(recipe).name}/compile"
        if source in fast:
            key = f"feeds/small/{Path(recipe).name}"
            print(f"{recipe}\tpackaging-only\t{target}={' '.join(dependencies.get(key, []))}")
        else:
            print(f"{recipe}\tfull-sdk\t-")


if __name__ == "__main__":
    main()
