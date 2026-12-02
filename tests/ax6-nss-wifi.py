#!/usr/bin/env python3
"""Regression coverage for old and deferred native Wi-Fi preparation."""

import importlib.util
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location(
    "wifi_fix", ROOT / "shell/fix-ax6-nss-wifi.py"
)
FIX = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(FIX)
BASH = shutil.which("bash")
if os.name == "nt":
    BASH = "C:/Program Files/Git/bin/bash.exe"

MODULE = """fix_default_set() {
    local wifi_defaults_path="$BUILD_DIR/legacy-defaults"
    echo before >> "$BUILD_DIR/calls"
    if is_vikingyfy_owrt_build; then
        local wifi_detect_path="$BUILD_DIR/hotplug"
        grep -Fxq '/sbin/wifi config' "$wifi_detect_path" || return 1
        grep -Fxq 'ubus call network.wireless retry' "$wifi_detect_path" || return 1
        echo legacy >> "$BUILD_DIR/calls"
    else
        echo other >> "$BUILD_DIR/calls"
    fi
    echo after >> "$BUILD_DIR/calls"
}
"""
NATIVE = '[ "${ACTION}" = "add" ] && [ -f /etc/board.json ] && /sbin/wifi config --hotplug\n'
GENERATOR = """const DEFERRED = 75;
function retry_hotplug(bus) {}
cfg.commit('wireless');
cfg.get_all('/etc/config/router-tool');
if (bus && ARGV[0] == '--hotplug')
    retry_hotplug(bus);
"""
WIFI = """ucode /lib/wifi/mac80211.uc "$1" || rc=$?
75) ucode /lib/wifi/mac80211.uc --deferred ;;
config) wifi_config "$2" ;;
"""


class WifiCompatibility(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.module = self.root / "wrt_core/modules/default_settings.sh"
        self.module.parent.mkdir(parents=True)
        self.module.write_text(MODULE, encoding="utf-8")
        self.files = self.root / "package/network/config/wifi-scripts/files"
        self.hotplug = self.files / "etc/hotplug.d/ieee80211/10-wifi-detect"
        self.generator = self.files / "lib/wifi/mac80211.uc"
        self.wifi = self.files / "sbin/wifi"
        for path, text in (
            (self.hotplug, "#!/bin/sh\n\n" + NATIVE),
            (self.generator, GENERATOR),
            (self.wifi, WIFI),
            (self.root / "hotplug", "/sbin/wifi config\nubus call network.wireless retry\n"),
            (self.root / "legacy-defaults", "obsolete defaults\n"),
        ):
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text, encoding="utf-8")

    def run_defaults(self, viking=True):
        env = dict(os.environ, BUILD_DIR=self.root.as_posix())
        return subprocess.run(
            [
                BASH, "-euc",
                'is_vikingyfy_owrt_build() { ' + ("true" if viking else "false")
                + '; }; source "$BUILD_DIR/wrt_core/modules/default_settings.sh"; fix_default_set',
            ],
            env=env, text=True, capture_output=True,
        )

    def test_reproduces_original_failure(self):
        (self.root / "hotplug").write_text(NATIVE, encoding="utf-8")
        self.assertNotEqual(self.run_defaults().returncode, 0)

    def test_native_keeps_other_defaults_and_does_not_modify_detection(self):
        FIX.patch(self.root)
        FIX.patch(self.root)
        result = self.run_defaults()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.root / "calls").read_text(), "before\nafter\n")
        self.assertFalse((self.root / "legacy-defaults").exists())
        self.assertEqual(self.hotplug.read_text(), "#!/bin/sh\n\n" + NATIVE)
        self.assertEqual(self.generator.read_text(), GENERATOR)
        self.assertEqual(self.wifi.read_text(), WIFI)

    def test_legacy_still_uses_original_hook(self):
        self.hotplug.write_text("/sbin/wifi config\n", encoding="utf-8")
        FIX.patch(self.root)
        self.assertEqual(self.run_defaults().returncode, 0)
        self.assertIn("legacy", (self.root / "calls").read_text())

    def test_unknown_generator_and_command_are_rejected(self):
        FIX.patch(self.root)
        for path in (self.generator, self.wifi):
            original = path.read_text()
            path.write_text("unknown implementation\n", encoding="utf-8")
            result = self.run_defaults()
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("unsupported native Wi-Fi", result.stderr)
            self.assertTrue((self.root / "legacy-defaults").exists())
            path.write_text(original, encoding="utf-8")

    def test_unknown_hotplug_still_fails_legacy_guard(self):
        FIX.patch(self.root)
        self.hotplug.write_text(NATIVE + "unexpected-command\n", encoding="utf-8")
        (self.root / "hotplug").write_text("unknown\n", encoding="utf-8")
        self.assertNotEqual(self.run_defaults().returncode, 0)

    def test_other_platform_unchanged(self):
        FIX.patch(self.root)
        self.assertEqual(self.run_defaults(viking=False).returncode, 0)
        self.assertIn("other", (self.root / "calls").read_text())

    def test_unknown_upstream_is_not_overwritten(self):
        self.module.write_text("unknown upstream\n", encoding="utf-8")
        with self.assertRaises(ValueError):
            FIX.patch(self.root)
        self.assertEqual(self.module.read_text(), "unknown upstream\n")


if __name__ == "__main__":
    unittest.main()
