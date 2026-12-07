include $(TOPDIR)/rules.mk
include $(INCLUDE_DIR)/version.mk

PKG_NAME:=meowwrt-keyring
PKG_RELEASE:=3
APK_KEY_SERIES:=$(shell printf '%s\n' '$(call sed_escape,$(VERSION_NUMBER))' | sed -nE 's/^v?([0-9]+\.[0-9]+).*/\1/p')

include $(INCLUDE_DIR)/package.mk

define Package/meowwrt-keyring
  SECTION:=base
  CATEGORY:=Base system
  TITLE:=MeowWrt APK repository keyring
  DEPENDS:=@USE_APK
  PKGARCH:=all
endef

define Package/meowwrt-keyring/description
  Install the bundled MeowWrt and OpenWrt public keys for APK verification.
endef

Build/Compile=

define Package/meowwrt-keyring/install
	$(INSTALL_DIR) "$(1)/lib/apk/keys"
	sh ./install-keys.sh "$(STAGING_DIR_HOST)/bin/openssl" "$(1)/lib/apk/keys" "$(or $(APK_KEY_SERIES),SNAPSHOT)"
endef

$(eval $(call BuildPackage,meowwrt-keyring))
