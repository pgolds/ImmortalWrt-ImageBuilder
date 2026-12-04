#!/usr/bin/env python3
"""Replace inherited application selections with the project's 25.12 selection."""

import re
import sys
from pathlib import Path


NSS_PACKAGES = {
    "kmod-nss-wifi-drv", "ath11k-firmware-ipq8074-ddwrt",
    "nss-firmware-ipq807x", "qca-ppe-qos", "luci-app-qca-ppe-qos",
    "luci-i18n-qca-ppe-qos-zh-cn",
}
CORES = {
    "Geoview": {"geoview"},
    "SmartDNS": {"smartdns"},
    "Haproxy": {"haproxy"},
    "Hysteria": {"hysteria"},
    "NaiveProxy": {"naiveproxy"},
    "Shadowsocks_Rust_Client": {"shadowsocks-rust-sslocal"},
    "Shadowsocks_Rust_Server": {"shadowsocks-rust-ssserver"},
    "ShadowsocksR_Libev_Client": {
        "shadowsocksr-libev-ssr-local", "shadowsocksr-libev-ssr-redir",
    },
    "ShadowsocksR_Libev_Server": {"shadowsocksr-libev-ssr-server"},
    "Shadow_TLS": {"shadow-tls"},
    "Simple_Obfs": {"simple-obfs-client"},
    "SingBox": {"sing-box"},
    "V2ray_Geodata": {"v2ray-geoip", "v2ray-geosite"},
    "V2ray_Plugin": {"v2ray-plugin"},
    "Xray": {"xray-core"},
    "Xray_Plugin": {"xray-plugin"},
}
OPTION_PREFIX = "CONFIG_PACKAGE_luci-app-passwall_INCLUDE_"


def configure(mode, source, selection, recipe):
    config = source / ".config"
    text = config.read_text()
    selected = set(selection.read_text().split())
    # Translations depend on their application but do not select it in Kconfig.
    selected.update(
        "luci-app-" + name[len("luci-i18n-"):-len("-zh-cn")]
        for name in list(selected)
        if name.startswith("luci-i18n-") and name.endswith("-zh-cn")
        and name not in {"luci-i18n-base-zh-cn", "luci-i18n-vantage-theme-zh-cn"}
    )
    if "luci-i18n-vantage-theme-zh-cn" in selected:
        selected.add("luci-theme-vantage")
    packages = set(re.findall(
        r"^Package: (\S+)$", (source / "tmp/.packageinfo").read_text(), re.M,
    ))
    defaults = set(re.findall(r"^CONFIG_DEFAULT_(.+)=y$", text, re.M)) & packages
    defaults = {name for name in defaults if not name.startswith("luci-theme-")}
    allowed = selected | defaults | NSS_PACKAGES | {
        "default-settings", "default-settings-chn", "ipq-wifi-redmi_ax6",
        "luci-app-firewall",
    }
    # Include newly added recipe options too, so new defaults cannot add cores.
    options = set(re.findall(
        r"^\s*config PACKAGE_(?:\$\(PKG_NAME\)|luci-app-passwall)_INCLUDE_(\w+)",
        recipe.read_text(), re.M,
    ))
    options.update(re.findall(re.escape(OPTION_PREFIX) + r"(\w+)", text))
    options.update(CORES)
    values = {"CONFIG_PACKAGE_" + name: "y" for name in allowed}
    values.update({
        OPTION_PREFIX + option:
        "y" if CORES.get(option, set()) & selected else "n"
        for option in options
    })
    values["CONFIG_EASYTIER_INCLUDE_WEBCONSOLE"] = "n"
    values["CONFIG_LUCI_LANG_zh_Hans"] = "y"
    if mode == "apply":
        values = {
            **{"CONFIG_PACKAGE_" + name: "n" for name in packages},
            **values,
        }
        lines = [
            line for line in text.splitlines()
            if re.sub(r"^# | is not set$|=.*$", "", line) not in values
        ]
        lines.extend(
            f"{key}={value}" if value != "n" else f"# {key} is not set"
            for key, value in sorted(values.items())
        )
        config.write_text("\n".join(lines) + "\n")
        return
    active = set(re.findall(r"^CONFIG_PACKAGE_(.+)=y$", text, re.M)) & (packages | allowed)
    unexpected = {
        name for name in active - allowed
        if name.startswith(("luci-app-", "luci-theme-"))
    }
    unexpected.update(
        name for names in CORES.values() for name in names & active
        if name not in selected and name not in {"v2ray-geoip", "v2ray-geosite"}
    )
    if unexpected:
        raise ValueError("Unrequested NSS applications/cores: " + ", ".join(sorted(unexpected)))
    for key, value in values.items():
        if key.startswith(OPTION_PREFIX) or key == "CONFIG_EASYTIER_INCLUDE_WEBCONSOLE":
            actual = re.search(r"^" + re.escape(key) + r"=(.+)$", text, re.M)
            if (actual.group(1) if actual else "n") != value:
                raise ValueError("Unexpected NSS option: " + key)
    missing = (NSS_PACKAGES | selected) - active
    if missing:
        raise ValueError("Package not selected by NSS defconfig: " + ", ".join(sorted(missing)))


if __name__ == "__main__":
    mode, source, selection, recipe = sys.argv[1:]
    if mode not in {"apply", "check"}:
        raise SystemExit("Expected apply or check")
    configure(mode, Path(source), Path(selection), Path(recipe))
