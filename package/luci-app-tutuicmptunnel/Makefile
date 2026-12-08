include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-tutuicmptunnel
PKG_VERSION:=1.0.0
PKG_RELEASE:=3
PKG_LICENSE:=GPL-2.0-only
PKG_BUILD_DEPENDS:=luci-base/host

include $(INCLUDE_DIR)/package.mk

define Package/luci-app-tutuicmptunnel
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=LuCI support for tutuicmptunnel (eBPF and kmod)
  DEPENDS:=+luci-base +rpcd-mod-file +jshn +flock
  PKGARCH:=all
endef

define Package/luci-app-tutuicmptunnel/conffiles
/etc/config/tutuicmptunnel
endef

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
endef

define Build/Configure
endef

define Build/Compile
	po2lmo $(CURDIR)/po/zh_Hans/tutuicmptunnel.po $(PKG_BUILD_DIR)/tutuicmptunnel.zh-cn.lmo
endef

define Package/luci-app-tutuicmptunnel/install
	$(INSTALL_DIR) $(1)/www $(1)/usr/lib/lua/luci/i18n
	$(CP) ./htdocs/* $(1)/www/
	$(CP) ./root/* $(1)/
	$(INSTALL_BIN) ./root/etc/init.d/tutuicmptunnel $(1)/etc/init.d/tutuicmptunnel
	$(INSTALL_BIN) ./root/usr/libexec/tutuicmptunnel-service $(1)/usr/libexec/tutuicmptunnel-service
	$(INSTALL_BIN) ./root/usr/libexec/tutuicmptunnel-status $(1)/usr/libexec/tutuicmptunnel-status
	chmod 600 $(1)/etc/config/tutuicmptunnel
	$(INSTALL_DATA) $(PKG_BUILD_DIR)/tutuicmptunnel.zh-cn.lmo $(1)/usr/lib/lua/luci/i18n/
endef

define Package/luci-app-tutuicmptunnel/postinst
#!/bin/sh
if [ -z "$${IPKG_INSTROOT}" ]; then
	rm -f /tmp/luci-indexcache.*
	/etc/init.d/rpcd reload
	/etc/init.d/tutuicmptunnel enable
	/etc/init.d/tutuicmptunnel start
fi
exit 0
endef

define Package/luci-app-tutuicmptunnel/prerm
#!/bin/sh
if [ -z "$${IPKG_INSTROOT}" ]; then
	/etc/init.d/tutuicmptunnel stop || exit 1
	/etc/init.d/tutuicmptunnel disable
fi
exit 0
endef

$(eval $(call BuildPackage,luci-app-tutuicmptunnel))
