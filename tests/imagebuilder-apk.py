"""Regression checks for ImageBuilder's per-package APK version formatting."""

import importlib.util
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("fix_apk", ROOT / "shell/fix-imagebuilder-apk.py")
fix_apk = importlib.util.module_from_spec(spec)
spec.loader.exec_module(fix_apk)

# The affected upstream formatter; ABI lookup is empty for this focused test.
FORMAT = b"""define GetABISuffix
endef
define FormatPackages
$(strip $(foreach pkg,$(strip $(subst ",,$(1))),
  $(eval pkg_name:=$(firstword $(subst =, ,$(pkg))))
  $(if $(findstring =,$(pkg)),$(eval pkg_ver:==$(lastword $(subst =, ,$(pkg)))))
  $(pkg_name)$(call GetABISuffix,$(pkg_name))$(pkg_ver)
))
endef
"""
MAKE = os.environ.get("GNU_MAKE") or shutil.which("make")


class ImageBuilderAPKTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.path = Path(self.temp.name) / "Makefile"

    def test_targeted_idempotent_fix(self):
        for newline in (b"\n", b"\r\n"):
            original = b"# before\n" + FORMAT + b"# after\n"
            original = original.replace(b"\n", newline)
            self.path.write_bytes(original)
            self.assertTrue(fix_apk.fix(self.path))
            expected = original.replace(fix_apk.OLD, fix_apk.NEW)
            self.assertEqual(self.path.read_bytes(), expected)
            self.assertFalse(fix_apk.fix(self.path))
            self.assertEqual(self.path.read_bytes(), expected)

    def test_unaffected_makefile_unchanged(self):
        for data in (b"all:\n\t@true\n", FORMAT.replace(fix_apk.OLD, fix_apk.NEW)):
            self.path.write_bytes(data)
            self.assertFalse(fix_apk.fix(self.path))
            self.assertEqual(self.path.read_bytes(), data)

    def test_easytier_fallback_after_local_package_injection(self):
        script = (ROOT / "mediatek-filogic/build25.sh").read_text(encoding="utf-8")
        injection = script.index("source shell/include-small-packages.sh")
        fallback = script.index('bash shell/prepare-easytier-apk.sh "$PROFILE" "$PACKAGES" || exit 1')
        workaround = script.index("python3 shell/fix-imagebuilder-apk.py Makefile || exit 1")
        self.assertLess(injection, fallback)
        self.assertLess(fallback, workaround)
        self.assertLess(workaround, script.index("make image "))
        self.assertNotIn('if [[ "${INCLUDE_SMALL_PACKAGES:-false}" != true ]]', script)

    @unittest.skipUnless(MAKE, "GNU make not installed")
    def test_real_make_reproduces_and_fixes_version_leak(self):
        arguments = (
            "curl luci-app-passwall=26.12.1-r1 lucky=3.5.0-r1 "
            "luci-theme-vantage=1.3.0-r1 libgcc1 netifd nftables "
            '"base-files=1950~test" "libc=1.2.5-r5" "kernel=6.12.103-r1" '
            "libpthread"
        )
        self.path.write_bytes(
            FORMAT + f"\n$(info RESULT=$(call FormatPackages,{arguments}))\nall:;\n".encode()
        )

        def result():
            output = subprocess.check_output([MAKE, "-s", "-f", self.path.as_posix()],
                                             cwd=self.path.parent, text=True)
            return next(line.removeprefix("RESULT=") for line in output.splitlines()
                        if line.startswith("RESULT="))

        self.assertIn("libgcc1=1.3.0-r1", result())
        self.assertTrue(fix_apk.fix(self.path))
        self.assertEqual(
            result(),
            "curl luci-app-passwall=26.12.1-r1 lucky=3.5.0-r1 "
            "luci-theme-vantage=1.3.0-r1 libgcc1 netifd nftables "
            "base-files=1950~test libc=1.2.5-r5 kernel=6.12.103-r1 libpthread",
        )


if __name__ == "__main__":
    unittest.main()
