# Configure the logical network in UCI. The init script owns the live device.
ipsec_gateway_config() {
	local gateway="$1" type device ifname
	IPSEC_GATEWAY_CHANGED=0
	case "$gateway" in
		''|*[!0-9.]*) echo 'Invalid IPsec server gateway address' >&2; return 2 ;;
	esac
	type=$(uci -q get network.ipsec_server) || type=''
	device=$(uci -q get network.ipsec_server.device) || device=''
	ifname=$(uci -q get network.ipsec_server.device) || ifname=''
	if [ -n "$type" ]; then
		# Previous releases used either ipsec0 or a static @loopback alias.
		if [ "$type" != interface ] || [ "$(uci -q get network.ipsec_server.proto)" != static ]; then
			echo 'Existing network.ipsec_server is used by another configuration' >&2
			return 2
		fi
		case "${device:-$ifname}" in
			ipsec0) ;;
			@loopback)
				if [ "$(uci -q get network.ipsec_server.auto)" != 0 ] ||
				   [ "$(uci -q get network.ipsec_server.netmask)" != 255.255.255.255 ]; then
					echo 'Existing network.ipsec_server uses a different loopback configuration' >&2
					return 2
				fi ;;
			*) echo 'Existing network.ipsec_server is bound to another device' >&2; return 2 ;;
		esac
	fi
	if [ -z "$ifname" ] && [ "$device" = ipsec0 ] &&
	   [ "$(uci -q get network.ipsec_server.auto)" = 0 ] &&
	   [ "$(uci -q get network.ipsec_server.ipaddr)" = "$gateway" ] &&
	   [ "$(uci -q get network.ipsec_server.netmask)" = 255.255.255.255 ]; then
		return 0
	fi
	if [ -n "$ifname" ]; then
		uci -q delete network.ipsec_server.device || return 1
	fi
	uci -q batch <<-EOF >/dev/null || return 1
		set network.ipsec_server=interface
		set network.ipsec_server.device='ipsec0'
		set network.ipsec_server.proto='static'
		set network.ipsec_server.auto='0'
		set network.ipsec_server.ipaddr='${gateway}'
		set network.ipsec_server.netmask='255.255.255.255'
		commit network
	EOF
	IPSEC_GATEWAY_CHANGED=1
}
