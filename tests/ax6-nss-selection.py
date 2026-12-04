#!/usr/bin/env python3
import importlib.util
import tempfile
import unittest
from pathlib import Path

spec = importlib.util.spec_from_file_location(
    "nss_selection",
    Path(__file__).resolve().parents[1] / "shell/configure-ax6-nss-packages.py",
)
policy = importlib.util.module_from_spec(spec)
spec.loader.exec_module(policy)


class SelectionTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        (self.root / "tmp").mkdir()
        self.config = self.root / ".config"
        self.selected = self.root / "selected.txt"
        self.recipe = self.root / "Makefile"
        self.selected.write_text("luci-app-passwall\nxray-core\n")
        self.recipe.write_text(
            "config PACKAGE_$(PKG_NAME)_INCLUDE_FutureCore\n"
            '  bool "Future core"\n  default y\n'
        )
        (self.root / "tmp/.packageinfo").write_text("\n".join(
            "Package: " + name for name in {
                *policy.NSS_PACKAGES, "luci-app-passwall", "xray-core",
                "luci-app-oaf", "sing-box", "kmod-usb3", "unused-library",
            }
        ))
        self.config.write_text(
            "CONFIG_TARGET_qualcommax=y\nCONFIG_CCACHE=y\n"
            "CONFIG_ATH11K_NSS_WIFI=y\nCONFIG_PACKAGE_MAC80211_MESH=y\n"
            "CONFIG_DEFAULT_kmod-usb3=y\nCONFIG_DEFAULT_TARGET_qualcommax=y\n"
            "CONFIG_PACKAGE_luci-app-oaf=y\nCONFIG_PACKAGE_sing-box=y\n"
            "CONFIG_PACKAGE_unused-library=m\n"
            "CONFIG_EASYTIER_INCLUDE_WEBCONSOLE=y\n"
        )

    def run_policy(self, mode="apply"):
        policy.configure(mode, self.root, self.selected, self.recipe)

    def test_prunes_inherited_packages_and_modules(self):
        self.run_policy()
        text = self.config.read_text()
        for name in ("luci-app-oaf", "sing-box", "unused-library"):
            self.assertIn(f"# CONFIG_PACKAGE_{name} is not set\n", text)
        self.run_policy("check")

    def test_retains_platform_and_nonpackage_options(self):
        self.run_policy()
        text = self.config.read_text()
        for line in (
            "CONFIG_CCACHE=y", "CONFIG_ATH11K_NSS_WIFI=y",
            "CONFIG_PACKAGE_MAC80211_MESH=y", "CONFIG_PACKAGE_kmod-usb3=y",
        ):
            self.assertIn(line + "\n", text)
        self.assertNotIn("CONFIG_PACKAGE_TARGET_qualcommax=", text)
        for name in policy.NSS_PACKAGES:
            self.assertIn(f"CONFIG_PACKAGE_{name}=y\n", text)

    def test_disables_new_recipe_core_defaults(self):
        self.run_policy()
        self.assertIn(
            "# CONFIG_PACKAGE_luci-app-passwall_INCLUDE_FutureCore is not set\n",
            self.config.read_text(),
        )
        self.assertIn(
            "CONFIG_PACKAGE_luci-app-passwall_INCLUDE_Xray=y\n",
            self.config.read_text(),
        )

    def test_is_idempotent(self):
        self.run_policy()
        before = self.config.read_text()
        self.run_policy()
        self.assertEqual(before, self.config.read_text())

    def test_translation_selects_parent_not_base_app(self):
        self.selected.write_text("luci-i18n-wol-zh-cn\nluci-i18n-base-zh-cn\n")
        self.run_policy()
        self.assertIn("CONFIG_PACKAGE_luci-app-wol=y\n", self.config.read_text())
        self.assertNotIn("CONFIG_PACKAGE_luci-app-base", self.config.read_text())
        self.run_policy("check")

    def test_rejects_reenabled_app_and_core(self):
        for package in ("luci-app-oaf", "sing-box"):
            with self.subTest(package=package):
                self.run_policy()
                with self.config.open("a") as output:
                    output.write(f"CONFIG_PACKAGE_{package}=y\n")
                with self.assertRaisesRegex(ValueError, "Unrequested NSS"):
                    self.run_policy("check")

    def test_rejects_reenabled_option(self):
        self.run_policy()
        with self.config.open("a") as output:
            output.write("CONFIG_PACKAGE_luci-app-passwall_INCLUDE_FutureCore=y\n")
        with self.assertRaisesRegex(ValueError, "Unexpected NSS option"):
            self.run_policy("check")

    def test_explicitly_selected_core_is_allowed(self):
        with self.selected.open("a") as output:
            output.write("sing-box\n")
        self.run_policy()
        self.assertIn(
            "CONFIG_PACKAGE_luci-app-passwall_INCLUDE_SingBox=y\n",
            self.config.read_text(),
        )
        self.run_policy("check")

    def test_missing_nss_package_is_rejected(self):
        self.run_policy()
        self.config.write_text(self.config.read_text().replace(
            "CONFIG_PACKAGE_nss-firmware-ipq807x=y\n", "",
        ))
        with self.assertRaisesRegex(ValueError, "nss-firmware-ipq807x"):
            self.run_policy("check")

    def test_vantage_translation_selects_theme_not_application(self):
        self.selected.write_text("luci-i18n-vantage-theme-zh-cn\n")
        self.run_policy()
        text = self.config.read_text()
        self.assertIn("CONFIG_PACKAGE_luci-theme-vantage=y\n", text)
        self.assertNotIn("CONFIG_PACKAGE_luci-app-vantage-theme", text)
        self.run_policy("check")

    def test_only_selected_theme_survives_platform_defaults(self):
        with (self.root / "tmp/.packageinfo").open("a") as output:
            output.write("\nPackage: luci-theme-argon\nPackage: luci-theme-bootstrap\n")
        with self.config.open("a") as output:
            output.write(
                "CONFIG_DEFAULT_luci-theme-argon=y\n"
                "CONFIG_PACKAGE_luci-theme-argon=y\n"
                "CONFIG_PACKAGE_luci-theme-bootstrap=y\n"
            )
        self.selected.write_text("luci-theme-vantage\n")
        self.run_policy()
        text = self.config.read_text()
        for theme in ("argon", "bootstrap"):
            self.assertIn(f"# CONFIG_PACKAGE_luci-theme-{theme} is not set\n", text)
        self.run_policy("check")
        with self.config.open("a") as output:
            output.write("CONFIG_PACKAGE_luci-theme-argon=y\n")
        with self.assertRaisesRegex(ValueError, "luci-theme-argon"):
            self.run_policy("check")


if __name__ == "__main__":
    unittest.main()
