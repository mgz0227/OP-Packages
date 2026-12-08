#!/bin/sh
# Run on OpenWrt with this app's dependencies and a running VICI service.
set -eu
fragment=$(readlink -f "${1:-/etc/strongswan.d/luci-app-ipsec-server.conf}")
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
export STRONGSWAN_CONF="$fixture/strongswan.conf"
cat > "$STRONGSWAN_CONF" <<EOF
charon {
    plugins {
        aes { load = yes }
        openssl { load = yes }
        kernel-netlink { load = yes }
    }
}
include $fragment
EOF
swanctl --version --debug 2 >"$fixture/log" 2>&1
grep -Fq "plugin 'aes': loaded successfully" "$fixture/log"
grep -Fq "plugin 'openssl': loaded successfully" "$fixture/log"
if grep -Eq "failed to load|plugin 'kernel-netlink': loaded" "$fixture/log"; then exit 1; fi

# An explicitly configured client load list takes priority.
printf 'swanctl {\n load = openssl\n}\n' >> "$STRONGSWAN_CONF"
swanctl --version --debug 2 >"$fixture/log" 2>&1
grep -Fq "plugin 'openssl': loaded successfully" "$fixture/log"
if grep -Fq "plugin 'aes': loaded" "$fixture/log"; then exit 1; fi
echo 'swanctl plugin checks passed'
