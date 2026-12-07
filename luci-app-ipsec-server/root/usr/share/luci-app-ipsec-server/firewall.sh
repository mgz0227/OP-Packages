#!/bin/sh

IPSEC_FW3_RULES=/var/run/luci-app-ipsec-server.fw3.rules
IPSEC_FW4_RULES=/var/run/luci-app-ipsec-server.fw4.nft

ipsec_fw3_tools() {
	# firewall3 writes to legacy xtables even if iptables defaults to nft.
	local tool version
	for tool in iptables-legacy iptables; do
		command -v "$tool-restore" >/dev/null || continue
		version=$("$tool" -V 2>/dev/null) || continue
		case "$version" in *nf_tables*) continue ;; esac
		IPSEC_IPTABLES=$tool
		return 0
	done
	return 1
}

ipsec_firewall_backend() {
	local fw3 fw4
	fw3=$(command -v fw3)
	fw4=$(command -v fw4)
	# firewall4 also installs /sbin/fw3 as a compatibility symlink.
	if [ -n "$fw3" ] && { [ -z "$fw4" ] || [ ! "$fw3" -ef "$fw4" ]; } && ipsec_fw3_tools; then
		echo fw3
	elif [ -n "$fw4" ]; then
		echo fw4
	else
		return 1
	fi
}

ipsec_firewall_include() {
	local section=firewall.luci_app_ipsec_server
	local path=/usr/share/luci-app-ipsec-server/fw3.include
	if [ "$1" = fw3 ]; then
		[ "$(uci -q get "$section.path")" != "$path" ] || return 0
		uci -q batch <<-EOF >/dev/null || return 1
			set $section=include
			set $section.type=script
			set $section.path=$path
			set $section.reload=1
		EOF
	else
		uci -q get "$section" >/dev/null || return 0
		uci -q delete "$section" || return 1
	fi
	uci -q commit firewall
}

ipsec_firewall_network() {
	local cidr="$1"
	case "$cidr" in
		''|*[!0-9./]*) return 1 ;;
		*/*) ;;
		*) cidr="$cidr/32" ;;
	esac
	ipcalc.sh "$cidr" | awk -F= '
		$1 == "NETWORK" { network = $2 }
		$1 == "PREFIX"  { prefix = $2 }
		END {
			if (network == "" || prefix == "") exit 1
			print network "/" prefix
		}'
}

ipsec_fw3_rules() {
	local server_pool client_pool l2tp_pool pool
	server_pool=$(ipsec_firewall_network "$1") || return 1
	client_pool=$(ipsec_firewall_network "$2") || return 1
	[ "$server_pool" != "$client_pool" ] || client_pool=''
	if [ "$3" = 1 ]; then
		l2tp_pool=$(ipsec_firewall_network "$4/24") || return 1
	fi

	cat <<-EOF
		*filter
		:LIPSEC_INPUT - [0:0]
		:LIPSEC_FORWARD - [0:0]
		-A LIPSEC_INPUT -p udp -m multiport --dports 500,4500 -j ACCEPT
		-A LIPSEC_INPUT -p esp -j ACCEPT
	EOF
	if [ -n "$l2tp_pool" ]; then
		echo '-A LIPSEC_INPUT -p udp --dport 1701 -m policy --dir in --pol ipsec -j ACCEPT'
		echo '-A LIPSEC_INPUT -p udp --dport 1701 -j DROP'
		echo "-A LIPSEC_FORWARD -i ppp+ -s $l2tp_pool -j ACCEPT"
	fi
	for pool in $server_pool $client_pool; do
		echo "-A LIPSEC_INPUT -s $pool -m policy --dir in --pol ipsec -j ACCEPT"
		echo "-A LIPSEC_FORWARD -s $pool -m policy --dir in --pol ipsec -j ACCEPT"
		echo "-A LIPSEC_FORWARD -d $pool -m policy --dir out --pol ipsec -j ACCEPT"
		if [ "$5" = 1 ]; then
			echo "-A LIPSEC_INPUT -s $pool -i ipsec0 -j ACCEPT"
			echo "-A LIPSEC_FORWARD -s $pool -i ipsec0 -j ACCEPT"
			echo "-A LIPSEC_FORWARD -d $pool -o ipsec0 -j ACCEPT"
		fi
	done
	cat <<-EOF
		COMMIT
		*nat
		:LIPSEC_SRCNAT - [0:0]
	EOF
	for pool in $server_pool $client_pool; do
		echo "-A LIPSEC_SRCNAT -d $pool -m policy --dir out --pol ipsec -j ACCEPT"
		echo "-A LIPSEC_SRCNAT -s $pool ! -o ipsec0 -m policy --dir out --pol none -j MASQUERADE"
	done
	[ -z "$l2tp_pool" ] || echo "-A LIPSEC_SRCNAT -s $l2tp_pool ! -o ppp+ -j MASQUERADE"
	cat <<-EOF
		COMMIT
		*mangle
		:LIPSEC_OUTPUT - [0:0]
		-A LIPSEC_OUTPUT -p udp -m multiport --sports 500,4500 -j ACCEPT
	EOF
	[ -z "$l2tp_pool" ] || echo '-A LIPSEC_OUTPUT -p udp --sport 1701 -j ACCEPT'
	echo COMMIT
}

ipsec_fw3_chains() {
	"$1" filter INPUT LIPSEC_INPUT &&
	"$1" filter FORWARD LIPSEC_FORWARD &&
	"$1" nat POSTROUTING LIPSEC_SRCNAT &&
	"$1" mangle OUTPUT LIPSEC_OUTPUT
}

ipsec_fw3_attach() {
	"$IPSEC_IPTABLES" -w -t "$1" -C "$2" -j "$3" 2>/dev/null ||
		"$IPSEC_IPTABLES" -w -t "$1" -I "$2" -j "$3"
}

ipsec_fw3_detach() {
	"$IPSEC_IPTABLES" -w -t "$1" -S "$3" >/dev/null 2>&1 || return 0
	while "$IPSEC_IPTABLES" -w -t "$1" -C "$2" -j "$3" 2>/dev/null; do
		"$IPSEC_IPTABLES" -w -t "$1" -D "$2" -j "$3" || return 1
	done
	"$IPSEC_IPTABLES" -w -t "$1" -F "$3" && "$IPSEC_IPTABLES" -w -t "$1" -X "$3"
}

ipsec_fw3_apply() {
	[ -f "$IPSEC_FW3_RULES" ] || return 0
	ipsec_fw3_tools || return 1
	# --noflush replaces only the user chains declared in this file.
	"$IPSEC_IPTABLES-restore" -w --noflush < "$IPSEC_FW3_RULES" &&
		ipsec_fw3_chains ipsec_fw3_attach
}

ipsec_fw3_start() {
	local tmp
	tmp=$(mktemp "${IPSEC_FW3_RULES}.XXXXXX") || return 1
	if ipsec_fw3_rules "$@" > "$tmp" && mv -f "$tmp" "$IPSEC_FW3_RULES"; then
		ipsec_fw3_apply
	else
		rm -f "$tmp"
		return 1
	fi
}

ipsec_fw3_stop() {
	[ -f "$IPSEC_FW3_RULES" ] || return 0
	ipsec_fw3_tools && ipsec_fw3_chains ipsec_fw3_detach && rm -f "$IPSEC_FW3_RULES"
}

ipsec_fw3_locked() (
	flock -x 8 || return 1
	"$@"
) 8>/var/lock/luci-app-ipsec-server-fw3.lock

ipsec_fw4_rules() {
	local server_pool client_pool l2tp_pool pool tun_index
	server_pool=$(ipsec_firewall_network "$1") || return 1
	client_pool=$(ipsec_firewall_network "$2") || return 1
	if [ "$5" = 1 ]; then
		read -r tun_index < /sys/class/net/ipsec0/ifindex || return 1
	fi

	echo 'insert rule inet fw4 input meta nfproto ipv4 udp dport { 500, 4500 } accept'
	echo 'insert rule inet fw4 input ip protocol esp accept'

	[ "$server_pool" != "$client_pool" ] || client_pool=''
	for pool in $server_pool $client_pool; do
		echo "insert rule inet fw4 input meta ipsec exists ip saddr $pool accept"
		echo "insert rule inet fw4 forward meta ipsec exists ip saddr $pool accept"
		echo "insert rule inet fw4 forward rt ipsec exists ip daddr $pool accept"
		if [ "$5" = 1 ]; then
			# Match the verified TUN instance, even if its name is later reused.
			echo "insert rule inet fw4 input meta iif $tun_index ip saddr $pool accept"
			echo "insert rule inet fw4 forward meta iif $tun_index ip saddr $pool accept"
			echo "insert rule inet fw4 forward meta oif $tun_index ip daddr $pool accept"
		fi
		echo "insert rule inet fw4 srcnat ip saddr $pool oifname != \"ipsec0\" rt ipsec missing masquerade"
		echo "insert rule inet fw4 srcnat rt ipsec exists ip daddr $pool accept"
	done

	if [ "$3" = 1 ]; then
		l2tp_pool=$(ipsec_firewall_network "$4/24") || return 1
		echo 'insert rule inet fw4 input meta nfproto ipv4 meta ipsec missing udp dport 1701 drop'
		echo 'insert rule inet fw4 input meta ipsec exists udp dport 1701 accept'
		echo "insert rule inet fw4 forward iifname \"ppp*\" ip saddr $l2tp_pool accept"
		echo "insert rule inet fw4 srcnat iifname \"ppp*\" ip saddr $l2tp_pool masquerade"
	fi
	return 0
}

ipsec_fw4_reload() {
	[ -f /var/run/fw4.state ] || return 0
	fw4 -q check && fw4 reload
}

ipsec_fw4_start() {
	local tmp
	tmp=$(mktemp "${IPSEC_FW4_RULES}.XXXXXX") || return 1
	if ipsec_fw4_rules "$@" > "$tmp" && mv -f "$tmp" "$IPSEC_FW4_RULES"; then
		ipsec_fw4_reload
	else
		rm -f "$tmp"
		return 1
	fi
}

ipsec_fw4_stop() {
	[ -f "$IPSEC_FW4_RULES" ] || return 0
	mv -f "$IPSEC_FW4_RULES" "${IPSEC_FW4_RULES}.disabled" || return 1
	if ipsec_fw4_reload; then
		rm -f "${IPSEC_FW4_RULES}.disabled"
	else
		mv -f "${IPSEC_FW4_RULES}.disabled" "$IPSEC_FW4_RULES"
		return 1
	fi
}

ipsec_firewall_start() {
	local backend
	backend=$(ipsec_firewall_backend) || {
		echo 'IPsec requires firewall3 with legacy iptables, or firewall4' >&2
		return 1
	}
	ipsec_firewall_include "$backend" || return 1
	case "$backend" in
		fw3)
			ipsec_fw4_stop && ipsec_fw3_locked ipsec_fw3_start "$@" ;;
		fw4)
			ipsec_fw3_locked ipsec_fw3_stop && ipsec_fw4_start "$@" ;;
	esac
}

ipsec_firewall_stop() {
	local rc=0
	ipsec_fw3_locked ipsec_fw3_stop || rc=1
	ipsec_fw4_stop || rc=1
	ipsec_firewall_include off || rc=1
	return "$rc"
}
