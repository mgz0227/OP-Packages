# 构建配套的 strongswan-swanctl

部分 OpenWrt 版本在安装 `strongswan-swanctl` 依赖时会立即启动服务。旧启动脚本调用 `procd_open_instance` 时省略了参数，会在这些版本的 `ash` 下触发 `shift count out of range`。这里的补丁给上游脚本传入默认实例名 `instance1`，保留服务名、UCI 配置和 procd 监管。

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
