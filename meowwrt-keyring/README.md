# meowwrt-keyring

为 OpenWrt 的 APK 软件源提供验签公钥。把仓库放在 OpenWrt 源码的 `package/meowwrt-keyring`，在固件配置中启用 `CONFIG_PACKAGE_meowwrt-keyring=y`。单独编译此包可在 OpenWrt 源码根目录运行 `make package/meowwrt-keyring/compile V=s`。

软件包会把 `files/` 中的每个 `.pem` 公钥安装到 APK 默认读取的 `/lib/apk/keys/`。这样可以保留官方 PEM 的原文件名，并与固件在 `/etc/apk/keys/` 下安装的同名文件共存。

只枚举 `/etc/apk/keys/` 的公钥管理页仅显示该目录中的公钥。OpenWrt 25.12 的 ImageBuilder 也从该目录导出公钥；单独使用 ImageBuilder 验证自定义软件源时，可把对应公钥复制到解压后的 `keys/`。

`MeowWrt-Public-key.pem` 的安装名取自 OpenWrt 编译时的发行系列。例如 `25.12.3` 和 `25.12-SNAPSHOT` 都生成 `MeowWrt-25.12.pem`。没有数字发行系列的开发版使用 `MeowWrt-SNAPSHOT.pem`。软件包内的 `openwrt-25.12.pem` 始终保留原名。

添加公钥时，将单个 PEM 公钥放入 `files/` 并递增 `PKG_RELEASE`。签名私钥保存在编译环境中。
