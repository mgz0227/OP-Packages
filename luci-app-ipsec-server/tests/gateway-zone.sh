#!/bin/sh
# Run with OpenWrt's uci CLI; all changes go into a temporary config directory.
set -eu
. "${1:-$(dirname "$0")/../root/usr/share/luci-app-ipsec-server/gateway.sh}"

fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
mkdir "$fixture/changes"
uci() { command uci -c "$fixture" -t "$fixture/changes" "$@"; }

touch "$fixture/network" "$fixture/firewall"
ipsec_gateway_config 10.0.0.1
[ "$(uci get network.ipsec_server.auto)" = 0 ]
[ "$(uci get firewall.ipsecserver.network)" = ipsec_server ]
[ "$(uci get firewall.ipsecserver.input)" = REJECT ]
[ "$(uci get firewall.ipsecserver.forward)" = REJECT ]
[ "$(uci get firewall.ipsecserver.output)" = ACCEPT ]
cp "$fixture/firewall" "$fixture/expected"
ipsec_gateway_config 10.0.0.1
cmp "$fixture/expected" "$fixture/firewall"

# A detached zone from a previous release keeps its administrator's policy.
uci delete firewall.ipsecserver.network
uci set firewall.ipsecserver.input=DROP
uci commit firewall
ipsec_gateway_config 10.0.0.1
[ "$(uci get firewall.ipsecserver.input)" = DROP ]
[ "$(uci get firewall.ipsecserver.network)" = ipsec_server ]

# LuCI may assign the network to a different, anonymous zone.
uci delete firewall.ipsecserver.network
zone=$(uci add firewall zone)
uci set "firewall.$zone.name=vpn"
uci add_list "firewall.$zone.network=other_vpn"
uci add_list "firewall.$zone.network=ipsec_server"
uci commit firewall
cp "$fixture/firewall" "$fixture/expected"
ipsec_gateway_config 10.0.0.1
cmp "$fixture/expected" "$fixture/firewall"

# Preserve an unrelated section that occupies the traditional section ID.
printf "config rule 'ipsecserver'\n\toption name 'custom'\n" > "$fixture/firewall"
ipsec_gateway_config 10.0.0.1
[ "$(uci get firewall.ipsecserver)" = rule ]
[ "$(uci get firewall.ipsecserver.name)" = custom ]
[ "$(uci get 'firewall.@zone[0].network')" = ipsec_server ]
echo "Gateway zone checks passed"
