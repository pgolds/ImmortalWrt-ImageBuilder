#!/usr/bin/env python3
"""Fix version leakage in affected ImageBuilder APK package formatting."""

import sys
from pathlib import Path


OLD = b"$(if $(findstring =,$(pkg)),$(eval pkg_ver:==$(lastword $(subst =, ,$(pkg)))))"
NEW = b"$(eval pkg_ver:=$(if $(findstring =,$(pkg)),=$(lastword $(subst =, ,$(pkg)))))"


def fix(path):
    data = path.read_bytes()
    start = data.find(b"define FormatPackages\n")
    if start < 0:
        start = data.find(b"define FormatPackages\r\n")
    if start < 0:
        return False
    end = data.index(b"\nendef", start)
    block = data[start:end]
    if OLD not in block:
        return False
    if block.count(OLD) != 1:
        raise ValueError("Ambiguous ImageBuilder FormatPackages implementation")
    path.write_bytes(data[:start] + block.replace(OLD, NEW) + data[end:])
    return True


if __name__ == "__main__":
    changed = fix(Path(sys.argv[1] if len(sys.argv) > 1 else "Makefile"))
    print("[apk] Fixed ImageBuilder package version leakage" if changed
          else "[apk] ImageBuilder version workaround not needed")
