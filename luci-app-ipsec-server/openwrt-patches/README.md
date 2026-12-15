# 修复安装时的 procd 实例名报错

安装 `luci-app-ipsec-server` 时，APK 会先运行依赖包 `strongswan-swanctl` 的安装脚本。它调用 `procd_open_instance` 时省略了可选的实例名。部分版本的 `/lib/functions/procd.sh` 会对空参数列表执行 `shift`，导致 `shift count out of range`。此时 LuCI 插件的安装脚本还没有执行。

## MeowWrt x86

包含 [procd 修复补丁](https://github.com/mgz0227/OpenWrt_x86/blob/master/devices/common/patches/012-procd-optional-instance-name.patch) 的固件可直接安装原版软件包。

已刷入旧固件的设备可将 [fix-procd.sh](fix-procd.sh) 上传到路由器的 `/tmp`，用 root 执行一次。脚本只替换 `_procd_open_instance` 中已知有问题的那一行，检查语法后原子替换 `/lib/functions/procd.sh`。已修复时会直接退出，遇到无法识别的实现会停止并报错。

```sh
sh /tmp/fix-procd.sh && apk add luci-app-ipsec-server
```

如果插件已经安装，只需执行 `sh /tmp/fix-procd.sh`。下一次启动服务就会读取修复后的函数。固件升级或重新安装 `procd` 会以新包中的文件为准。

## 仅重编 strongswan-swanctl 的替代方案

无法改动固件时，可用本目录的 `strongswan-swanctl-procd-instance.patch` 给启动脚本传入默认实例名 `instance1`。

### 在固件或 SDK 中构建

使用与目标固件匹配的架构、SDK 和 packages feed 提交。更新并安装 feeds 后，在 OpenWrt 构建根目录设置 `app` 为本仓库的绝对路径，再执行以下命令。

```sh
patch_file="$app/openwrt-patches/strongswan-swanctl-procd-instance.patch"
git -C feeds/packages apply --check "$patch_file"
git -C feeds/packages apply "$patch_file"
./scripts/feeds install strongswan
make menuconfig
```

在构建配置中将 `strongswan-swanctl` 选为模块（`m`）或编入固件（`y`）。已有选项的构建树可以直接执行以下步骤。

```sh
make package/feeds/packages/strongswan/clean
make package/feeds/packages/strongswan/compile V=s
find bin/packages -name 'strongswan-swanctl-*.apk'
```

如果固件流水线统一从 OpenWrt 根目录应用补丁，请将补丁内的 `a/net/strongswan/` 和 `b/net/strongswan/` 路径分别改为 `a/feeds/packages/net/strongswan/` 和 `b/feeds/packages/net/strongswan/`。重新发布到自有软件源时，请按该源的规则更新包版本并重新生成、签名索引。

### 在已有设备上安装

先用 `apk policy strongswan-swanctl` 查看设备软件源提供的版本。将匹配版本和架构的修复包与 LuCI 包一起交给 `apk add`，让依赖在首次安装时就使用修正后的脚本。以下路径需要替换为实际下载的文件名。

```sh
apk add --allow-untrusted /tmp/strongswan-swanctl-版本.apk /tmp/luci-app-ipsec-server-版本.apk
```

同版本的上游包已安装时，APK 会按本地文件的包标识替换它，保留原有配置文件。使用本地 APK 会把该包固定到文件对应的包标识。软件源发布修复版后，可用 `apk add --upgrade strongswan-swanctl` 切回按包名跟踪软件源。
