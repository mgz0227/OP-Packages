# Copyright (C) 2018-2021 Lienol <lawlienol@gmail.com>
#
# This is free software, licensed under the Apache License, Version 2.0 .
#

include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-ipsec-server
PKG_VERSION:=20261208
PKG_RELEASE:=28

PKG_MAINTAINER:=Lienol <lawlienol@gmail.com>

LUCI_TITLE:=LuCI support for IPSec VPN Server
# Older feeds pull strongswan-ipsec and stroke in through strongswan-minimal.
LUCI_DEPENDS:=+flock +luci-compat +luci-lib-jsonc \
	+iptables-zz-legacy +iptables-mod-ipsec +kmod-dummy +kmod-crypto-sha256 +kmod-crypto-gcm \
	+strongswan-charon +strongswan-swanctl \
	+strongswan-mod-kernel-netlink \
	+strongswan-mod-socket-default \
	+strongswan-mod-aes +strongswan-mod-gmp +strongswan-mod-hmac \
	+strongswan-mod-mgf1 +strongswan-mod-openssl +strongswan-mod-random \
	+strongswan-mod-sha1 +strongswan-mod-xcbc \
	+strongswan-mod-pem +strongswan-mod-pkcs1 +strongswan-mod-pkcs8 \
	+strongswan-mod-pubkey +strongswan-mod-x509 \
	+strongswan-mod-xauth-generic +strongswan-mod-eap-mschapv2 \
	+strongswan-mod-eap-identity +strongswan-mod-dhcp +strongswan-mod-farp
LUCI_PKGARCH:=all

define Package/$(PKG_NAME)/conffiles
/etc/config/luci-app-ipsec-server
endef

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
