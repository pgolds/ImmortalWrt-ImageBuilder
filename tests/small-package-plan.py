"""Focused scheduling tests; no SDK download or cross compiler required."""

import contextlib
import importlib.util
import io
import os
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
from unittest.mock import patch


sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location(
    "planner", Path(__file__).resolve().parents[1] / "shell/plan-small-package-build.py"
)
planner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(planner)


class BuildPlanTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.sdk = self.root / "sdk"
        self.feed = self.root / "feed"
        (self.sdk / "tmp").mkdir(parents=True)
        self.selection = self.root / "selection.tsv"

    def recipe(self, name, makefile):
        directory = self.feed / name
        directory.mkdir(parents=True)
        (directory / "Makefile").write_text(makefile)
        return directory

    def run_plan(self, compiler):
        with patch.object(planner.sys, "argv", ["planner", str(self.sdk), str(self.feed), str(self.selection)]):
            with patch.object(planner.subprocess, "check_output", side_effect=compiler):
                output = io.StringIO()
                with contextlib.redirect_stdout(output):
                    planner.main()
                return output.getvalue()

    def test_reviewed_recipes_drop_runtime_edges_only(self):
        self.recipe("luci-app-passwall", "include ../../luci.mk\n")
        self.recipe("luci-app-easytier/easytier", "define Build/Compile\nendef\n")
        self.recipe("native", "include ../../luci.mk\n")
        self.selection.write_text("luci-app-passwall\tluci-app-passwall\nluci-app-easytier/easytier\teasytier\nnative\tnative\n")
        metadata = (
            "Source-Makefile: package/feeds/small/luci-app-passwall/Makefile\n"
            "Build-Depends: lua/host LUCI_CSSTIDY:csstidy/host\n"
            "Package: luci-app-passwall\nDepends: +curl +xray-core\n"
            "Source-Makefile: package/feeds/small/easytier/Makefile\n"
            "Package: easytier\nDepends: +kmod-tun\n"
            "Source-Makefile: package/feeds/small/native/Makefile\n"
            "Package: native\nDepends: +libc\n"
        )
        path = self.sdk / "tmp/.packageinfo"
        path.write_text(metadata)

        def compiler(args, **kwargs):
            filtered = Path(args[-1]).read_text()
            self.assertNotIn("+curl", filtered)
            self.assertNotIn("+kmod-tun", filtered)
            self.assertIn("Depends: +libc", filtered)
            self.assertIn("Build-Depends: lua/host LUCI_CSSTIDY:csstidy/host", filtered)
            return (
                "$(curdir)/feeds/small/luci-app-passwall/compile += $(curdir)/feeds/packages/lua/host/compile\n"
                "$(curdir)/feeds/small/luci-app-passwall/compile += $(if $(CONFIG_LUCI_CSSTIDY),$(curdir)/feeds/packages/csstidy/host/compile)\n"
            )

        output = self.run_plan(compiler)
        self.assertIn("easytier\tpackaging-only\tpackage/feeds/small/easytier/compile=\n", output)
        self.assertIn("native\tfull-sdk\t-\n", output)
        self.assertIn("lua/host/compile $(if $(CONFIG_LUCI_CSSTIDY),package/feeds/packages/csstidy/host/compile)", output)
        self.assertEqual(path.read_text(), metadata)

    def test_native_or_unknown_recipes_keep_full_build(self):
        directory = self.recipe("luci-app-passwall", "include ../../luci.mk\n")
        self.assertTrue(planner.is_packaging_only("luci-app-passwall", directory))
        (directory / "src").mkdir()
        self.assertFalse(planner.is_packaging_only("luci-app-passwall", directory))
        (directory / "src").rmdir()
        (directory / "Makefile").write_text("include ../../luci.mk\ndefine Build/Compile\n\t$(MAKE)\nendef\n")
        self.assertFalse(planner.is_packaging_only("luci-app-passwall", directory))
        directory = self.recipe("lucky", "define Build/Compile\n\t$(MAKE)\nendef\n")
        self.assertFalse(planner.is_packaging_only("lucky", directory))
        self.assertFalse(planner.is_packaging_only("unknown", directory))

    def test_missing_metadata_fails(self):
        self.recipe("lucky", "define Build/Compile\nendef\n")
        self.selection.write_text("lucky\tlucky\n")
        (self.sdk / "tmp/.packageinfo").write_text("")
        with self.assertRaisesRegex(ValueError, "absent from SDK metadata"):
            self.run_plan(lambda *args, **kwargs: "")

    @unittest.skipUnless(os.environ.get("OPENWRT_METADATA_SCRIPTS"), "Optional upstream parser fixture not supplied")
    def test_real_sdk_metadata_compiler(self):
        scripts = Path(os.environ["OPENWRT_METADATA_SCRIPTS"])
        shutil.copytree(scripts, self.sdk / "scripts")
        self.recipe("luci-app-passwall", "include ../../luci.mk\n")
        self.selection.write_text("luci-app-passwall\tluci-app-passwall\n")
        metadata = (
            "Source-Makefile: package/feeds/small/luci-app-passwall/Makefile\n"
            "Build-Depends: lua/host LUCI_CSSTIDY:csstidy/host\n"
            "Package: luci-app-passwall\nDepends: +curl\n@@\n"
            "Source-Makefile: package/feeds/packages/lua/Makefile\n"
            "Build-Types: host\nPackage: lua\n@@\n"
            "Source-Makefile: package/feeds/packages/csstidy/Makefile\n"
            "Build-Types: host\nPackage: csstidy\n@@\n"
            "Source-Makefile: package/network/utils/curl/Makefile\nPackage: curl\n@@\n"
        )
        (self.sdk / "tmp/.packageinfo").write_text(metadata)
        real_compiler = planner.subprocess.check_output
        output = self.run_plan(real_compiler)
        self.assertIn("package/feeds/packages/lua/host/compile", output)
        self.assertIn("$(if $(CONFIG_LUCI_CSSTIDY),package/feeds/packages/csstidy/host/compile)", output)
        self.assertNotIn("utils/curl/compile", output)


if __name__ == "__main__":
    unittest.main()
